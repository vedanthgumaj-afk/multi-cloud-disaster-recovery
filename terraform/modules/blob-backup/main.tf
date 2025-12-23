resource "azurerm_storage_account" "backup" {
  name                     = var.storage_account_name
  resource_group_name      = var.resource_group_name
  location                 = var.location
  account_tier             = var.account_tier
  account_replication_type = var.replication_type
  account_kind             = "StorageV2"

  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false
  enable_https_traffic_only       = true

  blob_properties {
    versioning_enabled = var.enable_versioning

    delete_retention_policy {
      days = var.soft_delete_retention_days
    }

    container_delete_retention_policy {
      days = var.soft_delete_retention_days
    }

    dynamic "restore_policy" {
      for_each = var.enable_point_in_time_restore ? [1] : []

      content {
        days = var.restore_retention_days
      }
    }

    change_feed_enabled           = var.enable_change_feed
    change_feed_retention_in_days = var.enable_change_feed ? 7 : null
    last_access_time_enabled      = true
  }

  network_rules {
    default_action = var.network_default_action
    bypass         = ["AzureServices"]
    ip_rules       = var.allowed_ip_ranges
  }

  identity {
    type = "SystemAssigned"
  }

  tags = var.tags
}

# Backup Container
resource "azurerm_storage_container" "backup" {
  name                  = var.container_name
  storage_account_name  = azurerm_storage_account.backup.name
  container_access_type = "private"
}

# Lifecycle Management
resource "azurerm_storage_management_policy" "backup" {
  count = length(var.lifecycle_rules) > 0 ? 1 : 0

  storage_account_id = azurerm_storage_account.backup.id

  dynamic "rule" {
    for_each = var.lifecycle_rules

    content {
      name    = rule.value.name
      enabled = rule.value.enabled

      filters {
        prefix_match = rule.value.prefix_match
        blob_types   = ["blockBlob"]
      }

      actions {
        dynamic "base_blob" {
          for_each = rule.value.tier_to_cool_after_days > 0 || rule.value.tier_to_archive_after_days > 0 || rule.value.delete_after_days > 0 ? [1] : []

          content {
            tier_to_cool_after_days_since_modification_greater_than    = rule.value.tier_to_cool_after_days > 0 ? rule.value.tier_to_cool_after_days : null
            tier_to_archive_after_days_since_modification_greater_than = rule.value.tier_to_archive_after_days > 0 ? rule.value.tier_to_archive_after_days : null
            delete_after_days_since_modification_greater_than          = rule.value.delete_after_days > 0 ? rule.value.delete_after_days : null
          }
        }

        dynamic "snapshot" {
          for_each = rule.value.delete_after_days > 0 ? [1] : []

          content {
            delete_after_days_since_creation_greater_than = rule.value.delete_after_days
          }
        }

        dynamic "version" {
          for_each = rule.value.delete_after_days > 0 ? [1] : []

          content {
            delete_after_days_since_creation = rule.value.delete_after_days
          }
        }
      }
    }
  }
}

# Advanced Threat Protection
resource "azurerm_advanced_threat_protection" "backup" {
  target_resource_id = azurerm_storage_account.backup.id
  enabled            = var.enable_threat_protection
}

# Private Endpoint (optional)
resource "azurerm_private_endpoint" "backup" {
  count = var.enable_private_endpoint ? 1 : 0

  name                = "${var.storage_account_name}-pe"
  location            = var.location
  resource_group_name = var.resource_group_name
  subnet_id           = var.private_endpoint_subnet_id

  private_service_connection {
    name                           = "${var.storage_account_name}-psc"
    private_connection_resource_id = azurerm_storage_account.backup.id
    subresource_names              = ["blob"]
    is_manual_connection           = false
  }

  tags = var.tags
}

# Diagnostic Settings
resource "azurerm_monitor_diagnostic_setting" "backup" {
  count = var.enable_diagnostics ? 1 : 0

  name                       = "${var.storage_account_name}-diagnostics"
  target_resource_id         = "${azurerm_storage_account.backup.id}/blobServices/default"
  log_analytics_workspace_id = var.log_analytics_workspace_id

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
