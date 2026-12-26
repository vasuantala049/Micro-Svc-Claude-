resource "azurerm_public_ip" "jenkins" {
  name                = "pip-${local.name}-jenkins"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = local.tags
}

# SSH only, and only from the admin addresses. Everything else is denied by default.
resource "azurerm_network_security_group" "jenkins" {
  name                = "nsg-${local.name}-jenkins"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  tags                = local.tags
}

resource "azurerm_network_security_rule" "jenkins_ssh" {
  name                        = "ssh-from-admins"
  resource_group_name         = azurerm_resource_group.main.name
  network_security_group_name = azurerm_network_security_group.jenkins.name
  priority                    = 100
  direction                   = "Inbound"
  access                      = "Allow"
  protocol                    = "Tcp"
  source_address_prefixes     = var.admin_cidrs
  source_port_range           = "*"
  destination_address_prefix  = "*"
  destination_port_range      = "22"
}

# Pods must not be able to reach the build server.
resource "azurerm_network_security_rule" "jenkins_deny_vnet" {
  name                        = "deny-virtual-network"
  resource_group_name         = azurerm_resource_group.main.name
  network_security_group_name = azurerm_network_security_group.jenkins.name
  priority                    = 200
  direction                   = "Inbound"
  access                      = "Deny"
  protocol                    = "*"
  source_address_prefix       = "VirtualNetwork"
  source_port_range           = "*"
  destination_address_prefix  = "*"
  destination_port_range      = "*"
}

resource "azurerm_subnet_network_security_group_association" "jenkins" {
  subnet_id                 = azurerm_subnet.jenkins.id
  network_security_group_id = azurerm_network_security_group.jenkins.id
}

resource "azurerm_network_interface" "jenkins" {
  name                = "nic-${local.name}-jenkins"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  tags                = local.tags

  ip_configuration {
    name                          = "main"
    subnet_id                     = azurerm_subnet.jenkins.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.jenkins.id
  }
}

resource "azurerm_user_assigned_identity" "jenkins" {
  name                = "id-${local.name}-jenkins"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  tags                = local.tags
}

resource "azurerm_role_assignment" "jenkins_push" {
  scope                = azurerm_container_registry.main.id
  role_definition_name = "AcrPush"
  principal_id         = azurerm_user_assigned_identity.jenkins.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "jenkins_secret" {
  for_each = {
    github = azurerm_key_vault_secret.owner_supplied["github-credentials"].resource_versionless_id
    admin  = azurerm_key_vault_secret.generated["jenkins-admin-password"].resource_versionless_id
  }

  scope                = each.value
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.jenkins.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_linux_virtual_machine" "jenkins" {
  name                  = "vm-${local.name}-jenkins"
  resource_group_name   = azurerm_resource_group.main.name
  location              = azurerm_resource_group.main.location
  size                  = "Standard_B2as_v2"
  admin_username        = "azureuser"
  network_interface_ids = [azurerm_network_interface.jenkins.id]
  secure_boot_enabled   = true
  vtpm_enabled          = true
  tags                  = local.tags

  # Changing cloud-init replaces the VM. Jenkins is rebuilt from code; only build history is lost.
  custom_data = base64encode(templatefile("${path.module}/jenkins/cloud-init.yaml.tftpl", {
    jenkins_yaml = file("${path.module}/jenkins/jenkins.yaml")
    plugins      = file("${path.module}/jenkins/plugins.txt")
    environment = join("\n", [
      "ACR_NAME=${azurerm_container_registry.main.name}",
      "AZURE_CLIENT_ID=${azurerm_user_assigned_identity.jenkins.client_id}",
      "GITHUB_REPOSITORY=${var.github_repository}",
      "KEY_VAULT_NAME=${azurerm_key_vault.main.name}",
    ])
  }))

  admin_ssh_key {
    username   = "azureuser"
    public_key = var.jenkins_ssh_public_key
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.jenkins.id]
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
    disk_size_gb         = 128
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }

  lifecycle {
    ignore_changes = [source_image_reference[0].version]
  }

  depends_on = [
    azurerm_role_assignment.jenkins_secret,
    azurerm_subnet_network_security_group_association.jenkins,
  ]
}
