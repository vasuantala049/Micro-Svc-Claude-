# Pods use these identities through workload identity. Each can read only its own secrets.
locals {
  workloads = {
    cartservice = {
      subjects = ["system:serviceaccount:prod:cartservice"]
      secrets  = { redis-addr-prod = azurerm_key_vault_secret.redis_addr.resource_versionless_id }
    }
    monitoring = {
      subjects = ["system:serviceaccount:monitoring:alertmanager", "system:serviceaccount:monitoring:grafana"]
      secrets = {
        smtp-credentials       = azurerm_key_vault_secret.owner_supplied["smtp-credentials"].resource_versionless_id
        grafana-admin-password = azurerm_key_vault_secret.generated["grafana-admin-password"].resource_versionless_id
      }
    }
  }

  workload_subjects = merge([
    for name, w in local.workloads : { for s in w.subjects : "${name}-${element(split(":", s), 3)}" => { workload = name, subject = s } }
  ]...)
  workload_secrets = merge([
    for name, w in local.workloads : { for secret, id in w.secrets : "${name}-${secret}" => { workload = name, scope = id } }
  ]...)
}

resource "azurerm_user_assigned_identity" "workload" {
  for_each = local.workloads

  name                = "id-${local.name}-${each.key}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  tags                = local.tags
}

resource "azurerm_federated_identity_credential" "workload" {
  for_each = local.workload_subjects

  name                      = each.key
  user_assigned_identity_id = azurerm_user_assigned_identity.workload[each.value.workload].id
  issuer                    = azurerm_kubernetes_cluster.main.oidc_issuer_url
  audience                  = ["api://AzureADTokenExchange"]
  subject                   = each.value.subject
}

resource "azurerm_role_assignment" "workload_secret" {
  for_each = local.workload_secrets

  scope                = each.value.scope
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.workload[each.value.workload].principal_id
  principal_type       = "ServicePrincipal"
}
