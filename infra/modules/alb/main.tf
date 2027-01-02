# --- Security group: who can talk to the ALB ---
resource "aws_security_group" "alb" {
  name        = "${var.name}-alb"
  description = "Public HTTPS into the load balancer"
  vpc_id      = var.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "https" {
  security_group_id = aws_security_group.alb.id
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
  description       = "HTTPS from the internet"
}

# Port 80 is only open to redirect people to HTTPS
resource "aws_vpc_security_group_ingress_rule" "http" {
  security_group_id = aws_security_group.alb.id
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 80
  to_port           = 80
  ip_protocol       = "tcp"
  description       = "HTTP from the internet, only redirected to HTTPS"
}

# The ALB only needs to reach targets inside our VPC
resource "aws_vpc_security_group_egress_rule" "to_vpc" {
  security_group_id = aws_security_group.alb.id
  cidr_ipv4         = var.vpc_cidr
  ip_protocol       = "-1"
  description       = "To targets inside the VPC"
}

# --- The load balancer ---
resource "aws_lb" "this" {
  name                       = var.name
  load_balancer_type         = "application"
  internal                   = false
  security_groups            = [aws_security_group.alb.id]
  subnets                    = var.public_subnet_ids
  drop_invalid_header_fields = true
  enable_deletion_protection = var.deletion_protection
}

# --- Target group: the list of task IPs + health check ---
# --- One target group per public service ---
resource "aws_lb_target_group" "service" {
  for_each = var.services

  name                 = "${var.name}-${each.key}"
  port                 = each.value.port
  protocol             = "HTTP"
  vpc_id               = var.vpc_id
  target_type          = "ip"
  deregistration_delay = 30

  health_check {
    path                = each.value.health_check_path
    matcher             = "200"
    interval            = 15
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
}

# The API's target group used to be the only one. Same resource, new address.
moved {
  from = aws_lb_target_group.app
  to   = aws_lb_target_group.service["api"]
}

# --- Certificate: the bare domain plus a wildcard for every service ---
resource "aws_acm_certificate" "this" {
  domain_name               = var.domain_name
  subject_alternative_names = ["*.${var.domain_name}"]
  validation_method         = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

# ACM asks for the same CNAME for a domain and its wildcard, so the two
# requests are grouped under the bare name and the record is created once.
resource "aws_route53_record" "cert_validation" {
  for_each = {
    for o in aws_acm_certificate.this.domain_validation_options : trimprefix(o.domain_name, "*.") => {
      name   = o.resource_record_name
      type   = o.resource_record_type
      record = o.resource_record_value
    }...
  }

  zone_id         = var.zone_id
  name            = each.value[0].name
  type            = each.value[0].type
  records         = [each.value[0].record]
  ttl             = 60
  allow_overwrite = true
}

# Waits until ACM says "issued"
resource "aws_acm_certificate_validation" "this" {
  certificate_arn         = aws_acm_certificate.this.arn
  validation_record_fqdns = [for r in aws_route53_record.cert_validation : r.fqdn]
}

# --- Listeners ---
# Port 80: send everyone to HTTPS
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}

# Port 443: decrypt HTTPS, then the rules below pick the service by hostname.
# A hostname no service owns gets a 404, so typos are noticed instead of
# silently reaching some service.
resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.this.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = aws_acm_certificate_validation.this.certificate_arn

  default_action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      message_body = "Not found"
      status_code  = "404"
    }
  }
}

# One rule per public service: <service>.<domain> goes to that service.
# The default service also answers on the bare domain.
resource "aws_lb_listener_rule" "service" {
  for_each     = var.services
  listener_arn = aws_lb_listener.https.arn

  # Priorities must be unique. Deriving one from the service name keeps it
  # stable when other services are added or removed.
  priority = parseint(substr(sha1(each.key), 0, 4), 16) % 40000 + 1

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.service[each.key].arn
  }

  condition {
    host_header {
      values = concat(
        ["${each.key}.${var.domain_name}"],
        each.key == var.default_service ? [var.domain_name] : [],
      )
    }
  }
}

# --- DNS ---
# The bare domain, kept for old clients
resource "aws_route53_record" "app" {
  zone_id = var.zone_id
  name    = var.domain_name
  type    = "A"

  alias {
    name                   = aws_lb.this.dns_name
    zone_id                = aws_lb.this.zone_id
    evaluate_target_health = true
  }
}

# One name per public service: api.dev.invoiceflow..., notifier.dev.invoiceflow...
resource "aws_route53_record" "service" {
  for_each = var.services

  zone_id = var.zone_id
  name    = "${each.key}.${var.domain_name}"
  type    = "A"

  alias {
    name                   = aws_lb.this.dns_name
    zone_id                = aws_lb.this.zone_id
    evaluate_target_health = true
  }
}
