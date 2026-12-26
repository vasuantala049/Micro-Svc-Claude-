locals {
  name = "boutique"
  tags = {
    application = "online-boutique"
    managed-by  = "terraform"
  }

  environments = toset(["dev", "prod"])
  hostnames = {
    for env in local.environments : env => (
      var.domain == "" ? azurerm_public_ip.ingress[env].fqdn :
      env == "prod" ? var.domain : "${env}.${var.domain}"
    )
  }
}
