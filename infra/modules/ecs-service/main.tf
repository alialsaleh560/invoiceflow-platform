# --- Logs: where the container's stdout goes ---
resource "aws_cloudwatch_log_group" "this" {
  name              = "/ecs/${var.name}"
  retention_in_days = var.log_retention_days
}

# --- Trust policy shared by both roles: WHO can wear the hat ---
data "aws_iam_policy_document" "ecs_tasks_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

# --- Execution role: used by ECS to pull the image and write logs ---
resource "aws_iam_role" "execution" {
  name                 = "${var.name}-execution"
  assume_role_policy   = data.aws_iam_policy_document.ecs_tasks_assume.json
  permissions_boundary = var.permissions_boundary
}

resource "aws_iam_role_policy_attachment" "execution" {
  role       = aws_iam_role.execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# --- Task role: used by OUR code inside the container ---
# Empty for now: S3 and SQS permissions come in Phase 4
resource "aws_iam_role" "task" {
  name                 = "${var.name}-task"
  assume_role_policy   = data.aws_iam_policy_document.ecs_tasks_assume.json
  permissions_boundary = var.permissions_boundary
}

data "aws_region" "current" {}

locals {
  # Only the API has a port. The worker gets an empty list.
  port_mappings = var.container_port == null ? [] : [{
    containerPort = var.container_port
    protocol      = "tcp"
  }]
}

resource "aws_ecs_task_definition" "this" {
  family                   = var.name
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.cpu
  memory                   = var.memory
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.task.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "X86_64"
  }

  container_definitions = jsonencode([{
    name         = "app"
    image        = var.image
    essential    = true
    portMappings = local.port_mappings
    environment  = [for k, v in var.environment : { name = k, value = v }]

    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.this.name
        awslogs-region        = data.aws_region.current.name
        awslogs-stream-prefix = "app"
      }
    }
  }])
}

# --- Task security group: who can reach the tasks ---
resource "aws_security_group" "task" {
  name        = "${var.name}-task"
  description = "ECS tasks for ${var.name}"
  vpc_id      = var.vpc_id
}

# Only the ALB may reach the app port (API only)
resource "aws_vpc_security_group_ingress_rule" "from_alb" {
  count                        = var.load_balanced ? 1 : 0
  security_group_id            = aws_security_group.task.id
  referenced_security_group_id = var.alb_security_group_id
  from_port                    = var.container_port
  to_port                      = var.container_port
  ip_protocol                  = "tcp"
  description                  = "App port from the load balancer only"
}

# Tasks call out to ECR, CloudWatch, S3, SQS (through the NAT / S3 endpoint)
resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.task.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
  description       = "Outbound to AWS APIs and the database"
}

# --- The service: keeps N tasks running ---
resource "aws_ecs_service" "this" {
  name            = var.name
  cluster         = var.cluster_arn
  task_definition = aws_ecs_task_definition.this.arn
  desired_count   = var.desired_count
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = var.subnet_ids
    security_groups  = [aws_security_group.task.id]
    assign_public_ip = false
  }

  # Only added when load_balanced = true
  dynamic "load_balancer" {
    for_each = var.load_balanced ? [1] : []
    content {
      target_group_arn = var.target_group_arn
      container_name   = "app"
      container_port   = var.container_port
    }
  }

  health_check_grace_period_seconds = var.load_balanced ? 30 : null

  # Rolling deploys: start new tasks first, then stop the old ones
  deployment_minimum_healthy_percent = 100
  deployment_maximum_percent         = 200

  # If the new version keeps failing, roll back automatically
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  # The autoscaler owns the task count after creation
  lifecycle {
    ignore_changes = [desired_count]
  }
}

locals {
  autoscale = var.max_count != null
}

# --- Who may be scaled, and between which limits ---
resource "aws_appautoscaling_target" "this" {
  count              = local.autoscale ? 1 : 0
  service_namespace  = "ecs"
  resource_id        = "service/${split("/", var.cluster_arn)[1]}/${aws_ecs_service.this.name}"
  scalable_dimension = "ecs:service:DesiredCount"
  min_capacity       = var.min_count
  max_capacity       = var.max_count
}

# --- API: keep average CPU near the target ---
resource "aws_appautoscaling_policy" "cpu" {
  count              = local.autoscale && var.cpu_target != null ? 1 : 0
  name               = "${var.name}-cpu"
  policy_type        = "TargetTrackingScaling"
  service_namespace  = aws_appautoscaling_target.this[0].service_namespace
  resource_id        = aws_appautoscaling_target.this[0].resource_id
  scalable_dimension = aws_appautoscaling_target.this[0].scalable_dimension

  target_tracking_scaling_policy_configuration {
    target_value       = var.cpu_target
    scale_out_cooldown = 60
    scale_in_cooldown  = 300
    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageCPUUtilization"
    }
  }
}

# --- Worker: add tasks when the queue backs up ---
resource "aws_appautoscaling_policy" "queue_out" {
  count              = local.autoscale && var.scale_queue_name != null ? 1 : 0
  name               = "${var.name}-queue-out"
  policy_type        = "StepScaling"
  service_namespace  = aws_appautoscaling_target.this[0].service_namespace
  resource_id        = aws_appautoscaling_target.this[0].resource_id
  scalable_dimension = aws_appautoscaling_target.this[0].scalable_dimension

  step_scaling_policy_configuration {
    adjustment_type         = "ChangeInCapacity"
    cooldown                = 60
    metric_aggregation_type = "Maximum"

    # 10 to 100 messages waiting: add 1 task
    step_adjustment {
      metric_interval_lower_bound = 0
      metric_interval_upper_bound = 90
      scaling_adjustment          = 1
    }
    # more than 100 waiting: add 3 tasks
    step_adjustment {
      metric_interval_lower_bound = 90
      scaling_adjustment          = 3
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "queue_high" {
  count               = local.autoscale && var.scale_queue_name != null ? 1 : 0
  alarm_name          = "${var.name}-queue-high"
  alarm_description   = "Scaling: more than 10 jobs waiting. Adds worker tasks."
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateNumberOfMessagesVisible"
  dimensions          = { QueueName = var.scale_queue_name }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 1
  comparison_operator = "GreaterThanThreshold"
  threshold           = 10
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_appautoscaling_policy.queue_out[0].arn]
}

# --- Worker: remove a task when the queue has been empty for 15 minutes ---
resource "aws_appautoscaling_policy" "queue_in" {
  count              = local.autoscale && var.scale_queue_name != null ? 1 : 0
  name               = "${var.name}-queue-in"
  policy_type        = "StepScaling"
  service_namespace  = aws_appautoscaling_target.this[0].service_namespace
  resource_id        = aws_appautoscaling_target.this[0].resource_id
  scalable_dimension = aws_appautoscaling_target.this[0].scalable_dimension

  step_scaling_policy_configuration {
    adjustment_type         = "ChangeInCapacity"
    cooldown                = 300
    metric_aggregation_type = "Maximum"

    step_adjustment {
      metric_interval_upper_bound = 0
      scaling_adjustment          = -1
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "queue_empty" {
  count               = local.autoscale && var.scale_queue_name != null ? 1 : 0
  alarm_name          = "${var.name}-queue-empty"
  alarm_description   = "Scaling: no jobs waiting for 15 minutes. Removes a worker task."
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateNumberOfMessagesVisible"
  dimensions          = { QueueName = var.scale_queue_name }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 15
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  treat_missing_data  = "breaching"
  alarm_actions       = [aws_appautoscaling_policy.queue_in[0].arn]
}
