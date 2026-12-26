resource "azurerm_monitor_action_group" "email" {
  name                = "ag-${local.name}"
  resource_group_name = azurerm_resource_group.main.name
  short_name          = local.name
  tags                = local.tags

  email_receiver {
    name          = "owner"
    email_address = var.alert_email
  }
}

resource "azurerm_monitor_metric_alert" "redis_memory" {
  name                = "redis-memory-high"
  resource_group_name = azurerm_resource_group.main.name
  scopes              = [azurerm_managed_redis.main.id]
  description         = "Prod Redis is using more than 80% of its memory"
  severity            = 2
  frequency           = "PT5M"
  window_size         = "PT15M"
  tags                = local.tags

  criteria {
    metric_namespace = "Microsoft.Cache/redisEnterprise"
    metric_name      = "usedmemorypercentage"
    aggregation      = "Maximum"
    operator         = "GreaterThan"
    threshold        = 80
  }

  action {
    action_group_id = azurerm_monitor_action_group.email.id
  }
}

resource "azurerm_consumption_budget_subscription" "main" {
  name            = "budget-${local.name}"
  subscription_id = "/subscriptions/${var.subscription_id}"
  amount          = var.monthly_budget
  time_grain      = "Monthly"

  filter {
    dimension {
      name = "ResourceGroupName"
      values = [
        azurerm_resource_group.main.name,
        azurerm_kubernetes_cluster.main.node_resource_group,
      ]
    }
  }

  notification {
    operator       = "GreaterThan"
    threshold      = 80
    threshold_type = "Actual"
    contact_groups = [azurerm_monitor_action_group.email.id]
  }

  notification {
    operator       = "GreaterThan"
    threshold      = 100
    threshold_type = "Forecasted"
    contact_groups = [azurerm_monitor_action_group.email.id]
  }

  time_period {
    start_date = formatdate("YYYY-MM-01'T'00:00:00Z", timestamp())
  }

  lifecycle {
    ignore_changes = [time_period]
  }
}

# External uptime check: still works when the cluster, and the monitoring inside it, is down.
resource "azurerm_log_analytics_workspace" "uptime" {
  count = var.prod_is_live ? 1 : 0

  name                = "log-${local.name}-uptime"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  sku                 = "PerGB2018"
  retention_in_days   = 30
  daily_quota_gb      = 1
  tags                = local.tags
}

resource "azurerm_application_insights" "uptime" {
  count = var.prod_is_live ? 1 : 0

  name                = "appi-${local.name}-uptime"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  workspace_id        = azurerm_log_analytics_workspace.uptime[0].id
  application_type    = "web"
  tags                = local.tags
}

resource "azurerm_application_insights_standard_web_test" "prod" {
  count = var.prod_is_live ? 1 : 0

  name                    = "prod-site"
  resource_group_name     = azurerm_resource_group.main.name
  location                = azurerm_resource_group.main.location
  application_insights_id = azurerm_application_insights.uptime[0].id
  geo_locations           = ["apac-sg-sin-azr", "apac-hk-hkn-azr", "emea-nl-ams-azr"]
  frequency               = 900
  timeout                 = 30
  enabled                 = true
  retry_enabled           = true
  tags                    = local.tags

  request {
    url = "https://${local.hostnames["prod"]}/_healthz"
  }

  validation_rules {
    expected_status_code        = 200
    ssl_check_enabled           = true
    ssl_cert_remaining_lifetime = 7
  }
}

resource "azurerm_monitor_metric_alert" "prod_down" {
  count = var.prod_is_live ? 1 : 0

  name                = "prod-site-down"
  resource_group_name = azurerm_resource_group.main.name
  scopes              = [azurerm_application_insights.uptime[0].id, azurerm_application_insights_standard_web_test.prod[0].id]
  description         = "The prod site fails from at least two locations"
  severity            = 0
  frequency           = "PT5M"
  window_size         = "PT15M"
  tags                = local.tags

  application_insights_web_test_location_availability_criteria {
    web_test_id           = azurerm_application_insights_standard_web_test.prod[0].id
    component_id          = azurerm_application_insights.uptime[0].id
    failed_location_count = 2
  }

  action {
    action_group_id = azurerm_monitor_action_group.email.id
  }
}
