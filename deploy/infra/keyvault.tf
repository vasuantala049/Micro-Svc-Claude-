resource "azurerm_key_vault" "main" {
  name                       = "kv-${local.name}-${var.name_suffix}"
  resource_group_name        = azurerm_resource_group.main.name
  location                   = azurerm_resource_group.main.location
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true
  purge_protection_enabled   = true
  soft_delete_retention_days = 30
  tags                       = local.tags

  network_acls {
    bypass                     = "None"
    default_action             = "Deny"
    ip_rules                   = var.admin_cidrs
    virtual_network_subnet_ids = [azurerm_subnet.aks.id, azurerm_subnet.jenkins.id]
  }
}

resource "azurerm_role_assignment" "secrets_admin" {
  for_each = var.admin_object_ids

  scope                = azurerm_key_vault.main.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = each.value
}

resource "azurerm_key_vault_secret" "redis_addr" {
  name         = "redis-addr-prod"
  key_vault_id = azurerm_key_vault.main.id
  content_type = "StackExchange.Redis connection string"
  value = join(",", [
    "${azurerm_managed_redis.main.hostname}:${azurerm_managed_redis.main.default_database[0].port}",
    "password=${azurerm_managed_redis.main.default_database[0].primary_access_key}",
    "ssl=True",
    "abortConnect=False",
  ])

  depends_on = [azurerm_role_assignment.secrets_admin]
}

resource "random_password" "generated" {
  for_each = toset(["grafana-admin-password", "jenkins-admin-password"])

  length  = 32
  special = false
}

resource "azurerm_key_vault_secret" "generated" {
  for_each = random_password.generated

  name         = each.key
  key_vault_id = azurerm_key_vault.main.id
  value        = each.value.result

  depends_on = [azurerm_role_assignment.secrets_admin]
}

# You set the real values with "az keyvault secret set"; Terraform never sees them.
resource "azurerm_key_vault_secret" "owner_supplied" {
  for_each = {
    github-credentials = "GitHub token that lets Jenkins push image versions and open pull requests"
    smtp-credentials   = "Complete alertmanager.yaml, including the SMTP login and recipients"
  }

  name         = each.key
  key_vault_id = azurerm_key_vault.main.id
  content_type = each.value
  value        = "REPLACE_ME"

  lifecycle {
    ignore_changes = [value]
  }

  depends_on = [azurerm_role_assignment.secrets_admin]
}
