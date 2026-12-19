variable "resource_group_name" {
  description = "Name of the Resource Group where your EXISTING SQL Server lives"
  type        = string
}

variable "sql_server_name" {
  description = "Name of your EXISTING public Azure SQL Server (without .database.windows.net)"
  type        = string
}

variable "location" {
  description = "Azure region matching your existing Resource Group"
  type        = string
  default     = "Central India"
}

variable "prefix" {
  description = "Prefix for newly deployed networking, Bastion, and Jumpbox resources"
  type        = string
  default     = "sql-private-demo"
}

variable "vm_admin_username" {
  description = "Username for the Linux Jumpbox VM"
  type        = string
  default     = "azureuser"
}

variable "vm_admin_password" {
  description = "Password for the Linux Jumpbox VM (min 12 chars, upper/lower/number/special)"
  type        = string
  sensitive   = true
}
