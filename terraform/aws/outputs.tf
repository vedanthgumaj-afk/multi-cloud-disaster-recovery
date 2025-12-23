output "primary_bucket_id" {
  description = "Primary S3 bucket ID"
  value       = module.primary_s3_backup.bucket_id
}

output "primary_bucket_arn" {
  description = "Primary S3 bucket ARN"
  value       = module.primary_s3_backup.bucket_arn
}

output "secondary_bucket_id" {
  description = "Secondary S3 bucket ID"
  value       = module.secondary_s3_backup.bucket_id
}

output "secondary_bucket_arn" {
  description = "Secondary S3 bucket ARN"
  value       = module.secondary_s3_backup.bucket_arn
}

output "replication_role_arn" {
  description = "IAM role ARN for replication"
  value       = aws_iam_role.replication.arn
}

output "dr_state_table_name" {
  description = "DynamoDB table name for DR state tracking"
  value       = aws_dynamodb_table.dr_state.name
}

output "sns_topic_arn" {
  description = "SNS topic ARN for alerts"
  value       = aws_sns_topic.dr_alerts.arn
}

output "health_check_lambda_arn" {
  description = "Health check Lambda function ARN"
  value       = aws_lambda_function.health_check.arn
}

output "cloudwatch_alarm_arn" {
  description = "CloudWatch alarm ARN for replication monitoring"
  value       = aws_cloudwatch_metric_alarm.replication_failure.arn
}
