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
  description = "Primary Azure region"
  type        = string
  default     = "eastus"
}

variable "secondary_region" {
  description = "Secondary Azure region for DR"
  type        = string
  default     = "westus2"
}

variable "alert_email" {
  description = "Email address for DR alerts"
  type        = string
}

variable "lifecycle_rules" {
  description = "Blob lifecycle management rules"
  type = list(object({
    name                       = string
    enabled                    = bool
    prefix_match               = list(string)
    tier_to_cool_after_days    = number
    tier_to_archive_after_days = number
    delete_after_days          = number
  }))

  default = [
    {
      name                       = "tier-to-cool"
      enabled                    = true
      prefix_match               = ["backups/"]
      tier_to_cool_after_days    = 30
      tier_to_archive_after_days = 0
      delete_after_days          = 0
    },
    {
      name                       = "tier-to-archive"
      enabled                    = true
      prefix_match               = ["backups/"]
      tier_to_cool_after_days    = 0
      tier_to_archive_after_days = 90
      delete_after_days          = 0
    },
    {
      name                       = "delete-old-backups"
      enabled                    = true
      prefix_match               = ["backups/"]
      tier_to_cool_after_days    = 0
      tier_to_archive_after_days = 0
      delete_after_days          = 365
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

variable "backup_retention_days" {
  description = "Number of days to retain backups"
  type        = number
  default     = 365
}

variable "soft_delete_retention_days" {
  description = "Number of days to retain soft-deleted blobs"
  type        = number
  default     = 30
}
