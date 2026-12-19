# ------------------------------------------------------------------
# 1. REFERENCE EXISTING RESOURCES (Assumes SQL Server is already live)
# ------------------------------------------------------------------
data "azurerm_resource_group" "existing_rg" {
  name = var.resource_group_name
}

data "azurerm_mssql_server" "existing_sql" {
  name                = var.sql_server_name
  resource_group_name = data.azurerm_resource_group.existing_rg.name
}

# ------------------------------------------------------------------
# 2. CREATE NETWORKING FOR PRIVATE ACCESS (Azure Backbone)
# ------------------------------------------------------------------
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

# Subnet for Developer Jumpbox / Admin VM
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

# ------------------------------------------------------------------
# 3. CREATE PRIVATE DNS ZONE & LINK TO VNET
# ------------------------------------------------------------------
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

# ------------------------------------------------------------------
# 4. CREATE PRIVATE ENDPOINT POINTING TO EXISTING SQL SERVER
# ------------------------------------------------------------------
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

# ------------------------------------------------------------------
# 5. LOCK DOWN EXISTING SQL SERVER (Disable Public Network Access)
#    Depends on the Private Endpoint being created first!
# ------------------------------------------------------------------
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

# ------------------------------------------------------------------
# 6. OUTPUTS (Helpful for your demo video!)
# ------------------------------------------------------------------
output "sql_fqdn" {
  value = data.azurerm_mssql_server.existing_sql.fully_qualified_domain_name
}

output "private_endpoint_ip" {
  value = azurerm_private_endpoint.sql_pe.private_service_connection[0].private_ip_address
}
