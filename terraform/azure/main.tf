terraform {
  required_version = ">= 1.5.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.0"
    }
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 2.0"
    }
  }

  backend "azurerm" {
    resource_group_name  = "dr-terraform-state-rg"
    storage_account_name = "drterraformstate"
    container_name       = "tfstate"
    key                  = "azure.terraform.tfstate"
  }
}

provider "azurerm" {
  features {
    resource_group {
      prevent_deletion_if_contains_resources = false
    }

    key_vault {
      purge_soft_delete_on_destroy    = true
      recover_soft_deleted_key_vaults = true
    }
  }
}

provider "azuread" {}

# Resource Groups
resource "azurerm_resource_group" "primary" {
  name     = "${var.project_name}-primary-rg"
  location = var.primary_region

  tags = var.tags
}

resource "azurerm_resource_group" "secondary" {
  name     = "${var.project_name}-secondary-rg"
  location = var.secondary_region

  tags = var.tags
}

# Primary Storage Account for Backups
module "primary_blob_backup" {
  source = "../modules/blob-backup"

  storage_account_name = "${replace(var.project_name, "-", "")}primary${var.environment}"
  resource_group_name  = azurerm_resource_group.primary.name
  location             = azurerm_resource_group.primary.location

  container_name              = "backups"
  enable_versioning           = true
  enable_soft_delete          = true
  soft_delete_retention_days  = 30
  enable_point_in_time_restore = true
  restore_retention_days      = 29

  lifecycle_rules = var.lifecycle_rules

  tags = var.tags
}

# Secondary Storage Account for DR
module "secondary_blob_backup" {
  source = "../modules/blob-backup"

  storage_account_name = "${replace(var.project_name, "-", "")}secondary${var.environment}"
  resource_group_name  = azurerm_resource_group.secondary.name
  location             = azurerm_resource_group.secondary.location

  container_name              = "backups"
  enable_versioning           = true
  enable_soft_delete          = true
  soft_delete_retention_days  = 30
  enable_point_in_time_restore = true
  restore_retention_days      = 29

  lifecycle_rules = var.lifecycle_rules

  tags = var.tags
}

# Object Replication Policy
resource "azurerm_storage_object_replication" "primary_to_secondary" {
  source_storage_account_id      = module.primary_blob_backup.storage_account_id
  destination_storage_account_id = module.secondary_blob_backup.storage_account_id

  rules {
    source_container_name      = module.primary_blob_backup.container_name
    destination_container_name = module.secondary_blob_backup.container_name
    copy_blobs_created_after   = "2024-01-01T00:00:00Z"

    filter_out_blobs_with_prefix = []
  }
}

# Key Vault for Secrets Management
resource "azurerm_key_vault" "dr" {
  name                = "${var.project_name}-kv-${var.environment}"
  location            = azurerm_resource_group.primary.location
  resource_group_name = azurerm_resource_group.primary.name
  tenant_id           = data.azuread_client_config.current.tenant_id

  sku_name = "standard"

  enabled_for_disk_encryption     = true
  enabled_for_deployment          = true
  enabled_for_template_deployment = true
  purge_protection_enabled        = true
  soft_delete_retention_days      = 90

  network_acls {
    default_action = "Allow"
    bypass         = "AzureServices"
  }

  tags = var.tags
}

data "azuread_client_config" "current" {}

# Store Storage Account Keys in Key Vault
resource "azurerm_key_vault_secret" "primary_storage_key" {
  name         = "primary-storage-key"
  value        = module.primary_blob_backup.primary_access_key
  key_vault_id = azurerm_key_vault.dr.id
}

resource "azurerm_key_vault_secret" "secondary_storage_key" {
  name         = "secondary-storage-key"
  value        = module.secondary_blob_backup.primary_access_key
  key_vault_id = azurerm_key_vault.dr.id
}

# Log Analytics Workspace for Monitoring
resource "azurerm_log_analytics_workspace" "dr" {
  name                = "${var.project_name}-law-${var.environment}"
  location            = azurerm_resource_group.primary.location
  resource_group_name = azurerm_resource_group.primary.name
  sku                 = "PerGB2018"
  retention_in_days   = 30

  tags = var.tags
}

# Storage Account Diagnostics
resource "azurerm_monitor_diagnostic_setting" "primary_storage" {
  name                       = "primary-storage-diagnostics"
  target_resource_id         = module.primary_blob_backup.storage_account_id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.dr.id

  enabled_log {
    category = "StorageRead"
  }

  enabled_log {
    category = "StorageWrite"
  }

  enabled_log {
    category = "StorageDelete"
  }

  metric {
    category = "Transaction"
    enabled  = true
  }

  metric {
    category = "Capacity"
    enabled  = true
  }
}

resource "azurerm_monitor_diagnostic_setting" "secondary_storage" {
  name                       = "secondary-storage-diagnostics"
  target_resource_id         = module.secondary_blob_backup.storage_account_id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.dr.id

  enabled_log {
    category = "StorageRead"
  }

  enabled_log {
    category = "StorageWrite"
  }

  enabled_log {
    category = "StorageDelete"
  }

  metric {
    category = "Transaction"
    enabled  = true
  }

  metric {
    category = "Capacity"
    enabled  = true
  }
}

# Action Group for Alerts
resource "azurerm_monitor_action_group" "dr_alerts" {
  name                = "${var.project_name}-alerts"
  resource_group_name = azurerm_resource_group.primary.name
  short_name          = "dr-alerts"

  email_receiver {
    name                    = "sendtoadmin"
    email_address           = var.alert_email
    use_common_alert_schema = true
  }

  tags = var.tags
}

# Metric Alerts for Replication Lag
resource "azurerm_monitor_metric_alert" "replication_lag" {
  name                = "${var.project_name}-replication-lag"
  resource_group_name = azurerm_resource_group.primary.name
  scopes              = [module.primary_blob_backup.storage_account_id]
  description         = "Alert when replication lag exceeds threshold"
  severity            = 2
  frequency           = "PT5M"
  window_size         = "PT15M"

  criteria {
    metric_namespace = "Microsoft.Storage/storageAccounts"
    metric_name      = "Availability"
    aggregation      = "Average"
    operator         = "LessThan"
    threshold        = 99.0
  }

  action {
    action_group_id = azurerm_monitor_action_group.dr_alerts.id
  }

  tags = var.tags
}

# Azure Function for Health Checks
resource "azurerm_storage_account" "function" {
  name                     = "${replace(var.project_name, "-", "")}func${var.environment}"
  resource_group_name      = azurerm_resource_group.primary.name
  location                 = azurerm_resource_group.primary.location
  account_tier             = "Standard"
  account_replication_type = "LRS"

  tags = var.tags
}

resource "azurerm_service_plan" "function" {
  name                = "${var.project_name}-func-plan"
  location            = azurerm_resource_group.primary.location
  resource_group_name = azurerm_resource_group.primary.name
  os_type             = "Linux"
  sku_name            = "Y1"

  tags = var.tags
}

resource "azurerm_linux_function_app" "health_check" {
  name                = "${var.project_name}-health-check"
  location            = azurerm_resource_group.primary.location
  resource_group_name = azurerm_resource_group.primary.name
  service_plan_id     = azurerm_service_plan.function.id

  storage_account_name       = azurerm_storage_account.function.name
  storage_account_access_key = azurerm_storage_account.function.primary_access_key

  site_config {
    application_stack {
      python_version = "3.11"
    }

    application_insights_connection_string = azurerm_application_insights.dr.connection_string
    application_insights_key               = azurerm_application_insights.dr.instrumentation_key
  }

  app_settings = {
    "PRIMARY_STORAGE_ACCOUNT"   = module.primary_blob_backup.storage_account_name
    "SECONDARY_STORAGE_ACCOUNT" = module.secondary_blob_backup.storage_account_name
    "KEY_VAULT_URI"             = azurerm_key_vault.dr.vault_uri
    "ALERT_ACTION_GROUP_ID"     = azurerm_monitor_action_group.dr_alerts.id
  }

  identity {
    type = "SystemAssigned"
  }

  tags = var.tags
}

# Application Insights
resource "azurerm_application_insights" "dr" {
  name                = "${var.project_name}-appinsights"
  location            = azurerm_resource_group.primary.location
  resource_group_name = azurerm_resource_group.primary.name
  workspace_id        = azurerm_log_analytics_workspace.dr.id
  application_type    = "other"

  tags = var.tags
}

# Grant Function App access to Key Vault
resource "azurerm_key_vault_access_policy" "function" {
  key_vault_id = azurerm_key_vault.dr.id
  tenant_id    = data.azuread_client_config.current.tenant_id
  object_id    = azurerm_linux_function_app.health_check.identity[0].principal_id

  secret_permissions = [
    "Get",
    "List"
  ]
}

# Cosmos DB for State Tracking
resource "azurerm_cosmosdb_account" "dr_state" {
  name                = "${var.project_name}-cosmos-${var.environment}"
  location            = azurerm_resource_group.primary.location
  resource_group_name = azurerm_resource_group.primary.name
  offer_type          = "Standard"
  kind                = "GlobalDocumentDB"

  consistency_policy {
    consistency_level = "Session"
  }

  geo_location {
    location          = azurerm_resource_group.primary.location
    failover_priority = 0
  }

  geo_location {
    location          = azurerm_resource_group.secondary.location
    failover_priority = 1
  }

  backup {
    type                = "Continuous"
    interval_in_minutes = 240
    retention_in_hours  = 720
  }

  tags = var.tags
}

resource "azurerm_cosmosdb_sql_database" "dr_state" {
  name                = "dr-state"
  resource_group_name = azurerm_cosmosdb_account.dr_state.resource_group_name
  account_name        = azurerm_cosmosdb_account.dr_state.name
  throughput          = 400
}

resource "azurerm_cosmosdb_sql_container" "backups" {
  name                = "backups"
  resource_group_name = azurerm_cosmosdb_account.dr_state.resource_group_name
  account_name        = azurerm_cosmosdb_account.dr_state.account_name
  database_name       = azurerm_cosmosdb_sql_database.dr_state.name
  partition_key_path  = "/resource_id"
  throughput          = 400
}
