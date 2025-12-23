variable "project_name" {
  description = "Name of the project"
  type        = string
  default     = "multi-cloud-dr"
}

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "production"

  validation {
    condition     = contains(["development", "staging", "production"], var.environment)
    error_message = "Environment must be development, staging, or production."
  }
}

variable "primary_region" {
  description = "Primary AWS region"
  type        = string
  default     = "us-east-1"
}

variable "secondary_region" {
  description = "Secondary AWS region for DR"
  type        = string
  default     = "us-west-2"
}

variable "alert_email" {
  description = "Email address for DR alerts"
  type        = string
}

variable "lifecycle_rules" {
  description = "S3 lifecycle rules for backup retention"
  type = list(object({
    id                      = string
    enabled                 = bool
    transition_days         = number
    transition_storage_class = string
    expiration_days         = number
  }))

  default = [
    {
      id                      = "transition-to-ia"
      enabled                 = true
      transition_days         = 30
      transition_storage_class = "STANDARD_IA"
      expiration_days         = 0
    },
    {
      id                      = "transition-to-glacier"
      enabled                 = true
      transition_days         = 90
      transition_storage_class = "GLACIER"
      expiration_days         = 0
    },
    {
      id                      = "expire-old-backups"
      enabled                 = true
      transition_days         = 0
      transition_storage_class = ""
      expiration_days         = 365
    }
  ]
}

variable "tags" {
  description = "Additional tags for resources"
  type        = map(string)
  default = {
    Team        = "DevOps"
    CostCenter  = "Infrastructure"
    Compliance  = "HIPAA"
  }
}

variable "enable_kms_encryption" {
  description = "Enable KMS encryption for S3 buckets"
  type        = bool
  default     = true
}

variable "backup_retention_days" {
  description = "Number of days to retain backups"
  type        = number
  default     = 365
}

variable "rto_minutes" {
  description = "Recovery Time Objective in minutes"
  type        = number
  default     = 15
}

variable "rpo_minutes" {
  description = "Recovery Point Objective in minutes"
  type        = number
  default     = 5
}
