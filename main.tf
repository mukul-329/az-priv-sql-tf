# 1. REFERENCE EXISTING RESOURCES (Assumes SQL Server is already live)
data "azurerm_resource_group" "existing_rg" {
  name = var.resource_group_name
}

data "azurerm_mssql_server" "existing_sql" {
  name                = var.sql_server_name
  resource_group_name = data.azurerm_resource_group.existing_rg.name
}

# 2. NETWORKING (VNet & Subnets)
resource "azurerm_virtual_network" "vnet" {
  name                = "vnet-${var.prefix}"
  address_space       = ["10.10.0.0/16"]
  location            = data.azurerm_resource_group.existing_rg.location
  resource_group_name = data.azurerm_resource_group.existing_rg.name
}

# Subnet for Applications (e.g., App Service VNet Integration / AKS)
resource "azurerm_subnet" "app_subnet" {
  name                 = "snet-app"
  resource_group_name  = data.azurerm_resource_group.existing_rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = ["10.10.1.0/24"]
}

# Subnet for Developer Jumpbox VM
resource "azurerm_subnet" "mgmt_subnet" {
  name                 = "snet-mgmt"
  resource_group_name  = data.azurerm_resource_group.existing_rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = ["10.10.2.0/24"]
}

# Dedicated Subnet for Private Endpoints
resource "azurerm_subnet" "pe_subnet" {
  name                 = "snet-private-endpoints"
  resource_group_name  = data.azurerm_resource_group.existing_rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = ["10.10.3.0/24"]

  private_endpoint_network_policies_enabled = false
}

# Mandatory Subnet Name for Azure Bastion (minimum /26)
resource "azurerm_subnet" "bastion_subnet" {
  name                 = "AzureBastionSubnet"
  resource_group_name  = data.azurerm_resource_group.existing_rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = ["10.10.4.0/26"]
}


# 3. AZURE BASTION (Browser-based secure access without public VM IP)
resource "azurerm_public_ip" "bastion_pip" {
  name                = "pip-bastion-${var.prefix}"
  location            = data.azurerm_resource_group.existing_rg.location
  resource_group_name = data.azurerm_resource_group.existing_rg.name
  allocation_method   = "Static"
  sku                 = "Standard"
}

resource "azurerm_bastion_host" "bastion" {
  name                = "bas-${var.prefix}"
  location            = data.azurerm_resource_group.existing_rg.location
  resource_group_name = data.azurerm_resource_group.existing_rg.name
  sku                 = "Basic"

  ip_configuration {
    name                 = "configuration"
    subnet_id            = azurerm_subnet.bastion_subnet.id
    public_ip_address_id = azurerm_public_ip.bastion_pip.id
  }
}


# 4. JUMPBOX VM (Private only - auto-installs sqlcmd & dnsutils)
resource "azurerm_network_interface" "jumpbox_nic" {
  name                = "nic-jumpbox-${var.prefix}"
  location            = data.azurerm_resource_group.existing_rg.location
  resource_group_name = data.azurerm_resource_group.existing_rg.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.mgmt_subnet.id
    private_ip_address_allocation = "Dynamic"
  }
}

resource "azurerm_linux_virtual_machine" "jumpbox" {
  name                            = "vm-jumpbox-${var.prefix}"
  resource_group_name             = data.azurerm_resource_group.existing_rg.name
  location                        = data.azurerm_resource_group.existing_rg.location
  size                            = "Standard_B1s"
  admin_username                  = var.vm_admin_username
  admin_password                  = var.vm_admin_password
  disable_password_authentication = false

  network_interface_ids = [
    azurerm_network_interface.jumpbox_nic.id
  ]

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-jammy"
    sku       = "22_04-lts-gen2"
    version   = "latest"
  }

  # Auto-install nslookup (dnsutils) and sqlcmd (mssql-tools18) on first boot
  custom_data = base64encode(<<-EOF
    #!/bin/bash
    set -e
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -y
    apt-get install -y curl apt-transport-https gnupg dnsutils
    curl -fsSL https://packages.microsoft.com/keys/microsoft.asc | gpg --dearmor -o /usr/share/keyrings/microsoft-prod.gpg
    curl -fsSL https://packages.microsoft.com/config/ubuntu/22.04/prod.list | tee /etc/apt/sources.list.d/mssql-release.list
    apt-get update -y
    ACCEPT_EULA=Y apt-get install -y mssql-tools18 unixodbc-dev
    echo 'export PATH="$PATH:/opt/mssql-tools18/bin"' >> /home/${var.vm_admin_username}/.bashrc
    echo 'export PATH="$PATH:/opt/mssql-tools18/bin"' >> /etc/profile.d/mssql.sh
  EOF
  )
}

# 5. PRIVATE DNS ZONE & VNET LINK
resource "azurerm_private_dns_zone" "sql_dns" {
  name                = "privatelink.database.windows.net"
  resource_group_name = data.azurerm_resource_group.existing_rg.name
}

resource "azurerm_private_dns_zone_virtual_network_link" "dns_link" {
  name                  = "dnslink-${var.prefix}"
  resource_group_name   = data.azurerm_resource_group.existing_rg.name
  private_dns_zone_name = azurerm_private_dns_zone.sql_dns.name
  virtual_network_name  = azurerm_virtual_network.vnet.name
  registration_enabled  = false
}

# 6. PRIVATE ENDPOINT FOR EXISTING SQL SERVER
resource "azurerm_private_endpoint" "sql_pe" {
  name                = "pe-${var.sql_server_name}"
  location            = data.azurerm_resource_group.existing_rg.location
  resource_group_name = data.azurerm_resource_group.existing_rg.name
  subnet_id           = azurerm_subnet.pe_subnet.id

  private_service_connection {
    name                           = "psc-${var.sql_server_name}"
    private_connection_resource_id = data.azurerm_mssql_server.existing_sql.id
    subresource_names              = ["sqlServer"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "sql-dns-zone-group"
    private_dns_zone_ids = [azurerm_private_dns_zone.sql_dns.id]
  }
}

# 7. LOCK DOWN EXISTING SQL SERVER (Disable Public Network Access)
# Waits for Private Endpoint to finish first!

resource "azapi_update_resource" "disable_public_access" {
  type        = "Microsoft.Sql/servers@2022-05-01-preview"
  resource_id = data.azurerm_mssql_server.existing_sql.id

  body = jsonencode({
    properties = {
      publicNetworkAccess = "Disabled"
    }
  })

  depends_on = [azurerm_private_endpoint.sql_pe]
}

# 8. OUTPUTS
output "sql_fqdn" {
  value = data.azurerm_mssql_server.existing_sql.fully_qualified_domain_name
}

output "private_endpoint_ip" {
  value = azurerm_private_endpoint.sql_pe.private_service_connection[0].private_ip_address
}

output "jumpbox_vm_name" {
  value = azurerm_linux_virtual_machine.jumpbox.name
}

output "jumpbox_private_ip" {
  value = azurerm_network_interface.jumpbox_nic.private_ip_address
}
