# 0016 Store jobs in PostgreSQL on RDS, not DynamoDB

Status: accepted, January 2027

## Context

Right now the database does very little. The API creates a job, the worker moves it through PENDING, PROCESSING and DONE or FAILED, and the API looks a job up by its ID. There is one table and no joins.

For that access pattern alone, DynamoDB would work well. It is serverless, it is paid per request, it has no connection limits, and there is no database running and costing money between sessions.

But this project simulates a product for companies, not just a status lookup. In a larger company, invoices belong to different departments, vendors and cost centers, and people ask questions across them: all failed jobs this week, anomalies per vendor, spending per department this quarter.

## Decision

Use PostgreSQL on RDS.

## Why

- The data is going to be relational. Departments, vendors, invoices and line items are separate tables that point at each other, and questions about them need joins.
- Reporting questions are one SQL query. In DynamoDB, every question has to be designed into the table's keys up front, and a new kind of question often means a new index or copying the data somewhere else.
- Transactions keep related changes together, for example an invoice and its line items are saved completely or not at all.
- JSONB keeps the flexible part flexible. The job's report is stored as JSON, so its shape can change without changing the table.
- RDS handles backups, patching and Multi-AZ failover, and PostgreSQL has no license cost.

## Trade-offs

- A database instance runs all the time, even with no traffic. DynamoDB would cost almost nothing at this traffic.
- Connections are limited. This is one of the reasons the API runs in containers instead of Lambda (see 0001).
- The schema has to be managed. Today the API creates the table at startup with CREATE TABLE IF NOT EXISTS, which cannot change an existing table. Before the schema grows, this moves to versioned migrations that run as their own pipeline step.
- If the product stayed a simple status lookup, DynamoDB would be the better choice, and I would switch.
