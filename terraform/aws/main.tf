terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  backend "s3" {
    bucket         = "dr-terraform-state"
    key            = "aws/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true
    dynamodb_table = "terraform-state-lock"
  }
}

provider "aws" {
  region = var.primary_region

  default_tags {
    tags = {
      Environment = var.environment
      Project     = "multi-cloud-dr"
      ManagedBy   = "terraform"
    }
  }
}

provider "aws" {
  alias  = "secondary"
  region = var.secondary_region

  default_tags {
    tags = {
      Environment = var.environment
      Project     = "multi-cloud-dr"
      ManagedBy   = "terraform"
    }
  }
}

# Primary Region S3 Backup
module "primary_s3_backup" {
  source = "../modules/s3-backup"

  bucket_name           = "${var.project_name}-primary-backup-${var.environment}"
  region                = var.primary_region
  enable_versioning     = true
  enable_replication    = true
  replication_role_arn  = aws_iam_role.replication.arn
  destination_bucket    = module.secondary_s3_backup.bucket_id
  lifecycle_rules       = var.lifecycle_rules

  tags = var.tags
}

# Secondary Region S3 Backup
module "secondary_s3_backup" {
  source = "../modules/s3-backup"

  providers = {
    aws = aws.secondary
  }

  bucket_name       = "${var.project_name}-secondary-backup-${var.environment}"
  region            = var.secondary_region
  enable_versioning = true
  enable_replication = false
  lifecycle_rules   = var.lifecycle_rules

  tags = var.tags
}

# IAM Role for Cross-Region Replication
resource "aws_iam_role" "replication" {
  name = "${var.project_name}-s3-replication-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "s3.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_policy" "replication" {
  name = "${var.project_name}-s3-replication-policy"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = [
          "s3:GetReplicationConfiguration",
          "s3:ListBucket"
        ]
        Effect = "Allow"
        Resource = [
          module.primary_s3_backup.bucket_arn
        ]
      },
      {
        Action = [
          "s3:GetObjectVersionForReplication",
          "s3:GetObjectVersionAcl",
          "s3:GetObjectVersionTagging"
        ]
        Effect = "Allow"
        Resource = [
          "${module.primary_s3_backup.bucket_arn}/*"
        ]
      },
      {
        Action = [
          "s3:ReplicateObject",
          "s3:ReplicateDelete",
          "s3:ReplicateTags"
        ]
        Effect = "Allow"
        Resource = [
          "${module.secondary_s3_backup.bucket_arn}/*"
        ]
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "replication" {
  role       = aws_iam_role.replication.name
  policy_arn = aws_iam_policy.replication.arn
}

# CloudWatch Alarms for Monitoring
resource "aws_cloudwatch_metric_alarm" "replication_failure" {
  alarm_name          = "${var.project_name}-replication-failure"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "ReplicationLatency"
  namespace           = "AWS/S3"
  period              = "300"
  statistic           = "Average"
  threshold           = "900" # 15 minutes
  alarm_description   = "This metric monitors S3 replication latency"
  alarm_actions       = [aws_sns_topic.dr_alerts.arn]

  dimensions = {
    SourceBucket      = module.primary_s3_backup.bucket_id
    DestinationBucket = module.secondary_s3_backup.bucket_id
  }
}

# SNS Topic for Alerts
resource "aws_sns_topic" "dr_alerts" {
  name = "${var.project_name}-dr-alerts"

  tags = var.tags
}

resource "aws_sns_topic_subscription" "dr_alerts_email" {
  topic_arn = aws_sns_topic.dr_alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# DynamoDB for State Tracking
resource "aws_dynamodb_table" "dr_state" {
  name           = "${var.project_name}-dr-state"
  billing_mode   = "PAY_PER_REQUEST"
  hash_key       = "resource_id"
  range_key      = "timestamp"

  attribute {
    name = "resource_id"
    type = "S"
  }

  attribute {
    name = "timestamp"
    type = "N"
  }

  attribute {
    name = "status"
    type = "S"
  }

  global_secondary_index {
    name            = "StatusIndex"
    hash_key        = "status"
    range_key       = "timestamp"
    projection_type = "ALL"
  }

  point_in_time_recovery {
    enabled = true
  }

  server_side_encryption {
    enabled = true
  }

  tags = var.tags
}

# Lambda for Health Checks
resource "aws_lambda_function" "health_check" {
  filename      = "health_check.zip"
  function_name = "${var.project_name}-health-check"
  role          = aws_iam_role.lambda_health_check.arn
  handler       = "health_check.lambda_handler"
  runtime       = "python3.11"
  timeout       = 60

  environment {
    variables = {
      PRIMARY_BUCKET   = module.primary_s3_backup.bucket_id
      SECONDARY_BUCKET = module.secondary_s3_backup.bucket_id
      DR_STATE_TABLE   = aws_dynamodb_table.dr_state.name
      SNS_TOPIC_ARN    = aws_sns_topic.dr_alerts.arn
    }
  }

  tags = var.tags
}

resource "aws_iam_role" "lambda_health_check" {
  name = "${var.project_name}-lambda-health-check"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "lambda_health_check_basic" {
  role       = aws_iam_role.lambda_health_check.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_policy" "lambda_health_check" {
  name = "${var.project_name}-lambda-health-check-policy"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = [
          "s3:GetBucketVersioning",
          "s3:GetBucketReplication",
          "s3:ListBucket"
        ]
        Effect = "Allow"
        Resource = [
          module.primary_s3_backup.bucket_arn,
          module.secondary_s3_backup.bucket_arn
        ]
      },
      {
        Action = [
          "dynamodb:PutItem",
          "dynamodb:GetItem",
          "dynamodb:Query"
        ]
        Effect   = "Allow"
        Resource = aws_dynamodb_table.dr_state.arn
      },
      {
        Action = [
          "sns:Publish"
        ]
        Effect   = "Allow"
        Resource = aws_sns_topic.dr_alerts.arn
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "lambda_health_check_custom" {
  role       = aws_iam_role.lambda_health_check.name
  policy_arn = aws_iam_policy.lambda_health_check.arn
}

# EventBridge Rule for Periodic Health Checks
resource "aws_cloudwatch_event_rule" "health_check_schedule" {
  name                = "${var.project_name}-health-check-schedule"
  description         = "Trigger health check every 2 minutes"
  schedule_expression = "rate(2 minutes)"
}

resource "aws_cloudwatch_event_target" "health_check_lambda" {
  rule      = aws_cloudwatch_event_rule.health_check_schedule.name
  target_id = "HealthCheckLambda"
  arn       = aws_lambda_function.health_check.arn
}

resource "aws_lambda_permission" "allow_eventbridge" {
  statement_id  = "AllowExecutionFromEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.health_check.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.health_check_schedule.arn
}
