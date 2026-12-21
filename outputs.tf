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