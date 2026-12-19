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
  description = "Prefix for the new networking & private link resources"
  type        = string
  default     = "sql-private-demo"
}
