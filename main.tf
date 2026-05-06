hcl
terraform {
  required_version = ">= 1.10"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.70"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "azurerm" {
  features {}
}

locals {
  common_tags = {
    project = "CIS624"
    group   = "Group 3"
    owners  = "Elisha Kimutai, Ebenezer Amo, Donald Quao, Robert Nyabiti"
  }

  admin_username = "ekeadqrn"
}
# Resource Group
resource "azurerm_resource_group" "main" {
  name     = "rg-cis624-group3"
  location = "northcentralus"
  tags     = local.common_tags
}

# Virtual Network
resource "azurerm_virtual_network" "main" {
  name                = "vnet-cis624-group3"
  address_space       = ["10.0.0.0/16"]
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  tags                = local.common_tags
}

# Subnet
resource "azurerm_subnet" "main" {
  name                 = "snet-cis624-group3"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = ["10.0.1.0/24"]
}

# Public IP
resource "azurerm_public_ip" "main" {
  name                = "pip-cis624-group3"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = local.common_tags
}

# Network Interface
resource "azurerm_network_interface" "main" {
  name                = "nic-cis624-group3-vm"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.main.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.main.id
  }

  tags = local.common_tags
}

# Network Security Group
resource "azurerm_network_security_group" "main" {
  name                = "nsg-cis624-group3-vm"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name

  security_rule {
    name                       = "Allow-SSH"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "Allow-Web"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "8080"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }

  tags = local.common_tags
}

# Associate NSG with NIC
resource "azurerm_network_interface_security_group_association" "main" {
  network_interface_id      = azurerm_network_interface.main.id
  network_security_group_id = azurerm_network_security_group.main.id
}

# Random Password
resource "random_password" "vm_password" {
  length           = 16
  special          = true
  override_special = "!@#$%^&*()-_=+"
}

# Linux Virtual Machine
resource "azurerm_linux_virtual_machine" "main" {
  name                = "vm-cis624-group3"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  size                = "Standard_B2ats_v2"

  admin_username = local.admin_username
  admin_password = random_password.vm_password.result

  disable_password_authentication = false

  network_interface_ids = [azurerm_network_interface.main.id]

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-jammy"
    sku       = "22_04-lts"
    version   = "latest"
  }

  tags = local.common_tags

  custom_data = base64encode(<<-CUSTOM_DATA
              #!/bin/bash
              apt-get update -y
              apt-get install -y python3
              mkdir -p /var/www/html
              echo "<h1>CIS624 Group 3 - Web Demo</h1>" > /var/www/html/index.html
              cd /var/www/html
              nohup python3 -m http.server 8080 > server.log 2>&1 &
              CUSTOM_DATA
  )
}

# Copy CSV to VM
resource "null_resource" "copy_csv" {
  depends_on = [azurerm_linux_virtual_machine.main]

  connection {
    type     = "ssh"
    host     = azurerm_public_ip.main.ip_address
    user     = local.admin_username
    password = random_password.vm_password.result
    timeout  = "15m"
  }

  provisioner "file" {
    source      = "students.csv"
    destination = "/home/${local.admin_username}/students.csv"
  }

  provisioner "remote-exec" {
    inline = [
      "sudo mkdir -p /var/www/html",
      "sudo chown ${local.admin_username}:${local.admin_username} /var/www/html",
      "sudo mv /home/${local.admin_username}/students.csv /var/www/html/students.csv",
      "sudo chmod 644 /var/www/html/students.csv",
      "echo '✅ CSV file copied and moved to web directory successfully'",
      "ls -la /var/www/html/"
    ]
  }
}

# Outputs
output "vm_public_ip" {
  value = azurerm_public_ip.main.ip_address
}

output "web_url" {
  value = "http://${azurerm_public_ip.main.ip_address}:8080"
}

output "students_csv_url" {
  value = "http://${azurerm_public_ip.main.ip_address}:8080/students.csv"
}

output "vm_admin_username" {
  value = local.admin_username
}

output "vm_admin_password" {
  value     = random_password.vm_password.result
  sensitive = true
}
