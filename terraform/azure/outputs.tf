output "primary_storage_account_name" {
  description = "Primary storage account name"
  value       = module.primary_blob_backup.storage_account_name
}

output "primary_storage_account_id" {
  description = "Primary storage account ID"
  value       = module.primary_blob_backup.storage_account_id
}

output "secondary_storage_account_name" {
  description = "Secondary storage account name"
  value       = module.secondary_blob_backup.storage_account_name
}

output "secondary_storage_account_id" {
  description = "Secondary storage account ID"
  value       = module.secondary_blob_backup.storage_account_id
}

output "primary_container_name" {
  description = "Primary container name"
  value       = module.primary_blob_backup.container_name
}

output "secondary_container_name" {
  description = "Secondary container name"
  value       = module.secondary_blob_backup.container_name
}

output "key_vault_uri" {
  description = "Key Vault URI"
  value       = azurerm_key_vault.dr.vault_uri
}

output "key_vault_id" {
  description = "Key Vault ID"
  value       = azurerm_key_vault.dr.id
}

output "log_analytics_workspace_id" {
  description = "Log Analytics Workspace ID"
  value       = azurerm_log_analytics_workspace.dr.id
}

output "cosmos_db_endpoint" {
  description = "Cosmos DB endpoint"
  value       = azurerm_cosmosdb_account.dr_state.endpoint
}

output "cosmos_db_database_name" {
  description = "Cosmos DB database name"
  value       = azurerm_cosmosdb_sql_database.dr_state.name
}

output "function_app_name" {
  description = "Function App name"
  value       = azurerm_linux_function_app.health_check.name
}

output "application_insights_connection_string" {
  description = "Application Insights connection string"
  value       = azurerm_application_insights.dr.connection_string
  sensitive   = true
}
