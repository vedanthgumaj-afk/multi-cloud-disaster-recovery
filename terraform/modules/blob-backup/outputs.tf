output "storage_account_id" {
  description = "Storage account ID"
  value       = azurerm_storage_account.backup.id
}

output "storage_account_name" {
  description = "Storage account name"
  value       = azurerm_storage_account.backup.name
}

output "primary_blob_endpoint" {
  description = "Primary blob endpoint"
  value       = azurerm_storage_account.backup.primary_blob_endpoint
}

output "primary_access_key" {
  description = "Primary access key"
  value       = azurerm_storage_account.backup.primary_access_key
  sensitive   = true
}

output "secondary_access_key" {
  description = "Secondary access key"
  value       = azurerm_storage_account.backup.secondary_access_key
  sensitive   = true
}

output "container_name" {
  description = "Container name"
  value       = azurerm_storage_container.backup.name
}

output "container_id" {
  description = "Container ID"
  value       = azurerm_storage_container.backup.id
}

output "identity_principal_id" {
  description = "Managed identity principal ID"
  value       = azurerm_storage_account.backup.identity[0].principal_id
}
