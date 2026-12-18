terraform {
  required_version = ">= 1.6"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id # ab azurerm 4.x Pflicht
}

# =====================================================================
# Variablen
# =====================================================================

variable "subscription_id" {
  type = string
}

variable "location" {
  type        = string
  description = "Muss eine der erlaubten Regionen der Student-Subscription sein"
  default     = "italynorth"

  validation {
    condition     = contains(["italynorth", "norwayeast", "spaincentral", "austriaeast", "belgiumcentral"], var.location)
    error_message = "Azure for Students (TBZ) erlaubt nur: italynorth, norwayeast, spaincentral, austriaeast, belgiumcentral."
  }
}

variable "prefix" {
  type    = string
  default = "m157"
}

variable "admin_username" {
  type    = string
  default = "azureuser" # "admin", "administrator" usw. sind bei Windows verboten
}

variable "ssh_public_key_path" {
  type    = string
  default = "~/.ssh/id_ed25519.pub"
}

variable "allowed_source_ip" {
  type        = string
  description = "Quelle für SSH/RDP, z.B. deine öffentliche IP als x.x.x.x/32"
  default     = "*"
}

variable "shutdown_time" {
  type        = string
  description = "Tägliches Auto-Shutdown (HHMM), schont das Guthaben"
  default     = "1900"
}

# VM-Liste – steht in vms.auto.tfvars (wird ins Git committet)
variable "vms" {
  type = map(object({
    template   = string            # small | medium | large
    image      = string            # ubuntu2404 | debian12 | win2022 | win2025
    disk_gb    = optional(number)  # leer = Standard des Images (Windows: 127)
    public_ip  = optional(bool, true)
    cloud_init = optional(string)  # nur Linux; leer = cloud-init/default.yaml
  }))
  default = {}

  validation {
    condition     = alltrue([for k, _ in var.vms : length(k) <= 15 && can(regex("^[a-z0-9-]+$", k))])
    error_message = "VM-Namen: max. 15 Zeichen, nur Kleinbuchstaben, Zahlen und Bindestrich."
  }

  validation {
    condition     = alltrue([for v in values(var.vms) : contains(["small", "medium", "large"], v.template)])
    error_message = "template muss small, medium oder large sein."
  }

  validation {
    condition     = alltrue([for v in values(var.vms) : contains(["ubuntu2404", "debian12", "win2022", "win2025"], v.image)])
    error_message = "image muss ubuntu2404, debian12, win2022 oder win2025 sein."
  }

  validation {
    condition     = alltrue([for v in values(var.vms) : !(startswith(v.image, "win") && v.template == "small")])
    error_message = "Windows braucht mind. die Vorlage medium (small hat nur 1 GB RAM)."
  }
}

# =====================================================================
# Vorlagen und Images
# =====================================================================

locals {
  # Feste VM-Vorlagen gemäss Ziel Z2
  vm_templates = {
    small  = "Standard_B1s"  # 1 vCPU, 1 GB RAM
    medium = "Standard_B2s"  # 2 vCPU, 4 GB RAM
    large  = "Standard_B2ms" # 2 vCPU, 8 GB RAM
  }

  images = {
    ubuntu2404 = {
      os        = "linux"
      publisher = "Canonical"
      offer     = "ubuntu-24_04-lts"
      sku       = "server"
    }
    debian12 = {
      os        = "linux"
      publisher = "Debian"
      offer     = "debian-12"
      sku       = "12-gen2"
    }
    win2022 = {
      os        = "windows"
      publisher = "MicrosoftWindowsServer"
      offer     = "WindowsServer"
      sku       = "2022-datacenter-azure-edition"
    }
    win2025 = {
      os        = "windows"
      publisher = "MicrosoftWindowsServer"
      offer     = "WindowsServer"
      sku       = "2025-datacenter-azure-edition"
    }
  }

  linux_vms   = { for k, v in var.vms : k => v if local.images[v.image].os == "linux" }
  windows_vms = { for k, v in var.vms : k => v if local.images[v.image].os == "windows" }

  default_cloud_init = "${path.module}/cloud-init/default.yaml"
}

# Windows-Passwort wird generiert, nicht im Code gespeichert
resource "random_password" "windows" {
  length           = 20
  special          = true
  override_special = "!#%*-_=+"
  min_upper        = 2
  min_lower        = 2
  min_numeric      = 2
  min_special      = 2
}

# =====================================================================
# Netzwerk (gemeinsam für alle VMs)
# =====================================================================

resource "azurerm_resource_group" "rg" {
  name     = "rg-${var.prefix}"
  location = var.location
}

resource "azurerm_virtual_network" "vnet" {
  name                = "vnet-${var.prefix}"
  address_space       = ["10.10.0.0/16"]
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
}

resource "azurerm_subnet" "subnet" {
  name                 = "snet-vms"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = ["10.10.1.0/24"]
}

resource "azurerm_network_security_group" "nsg" {
  name                = "nsg-${var.prefix}"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  security_rule {
    name                       = "Allow-SSH"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = var.allowed_source_ip
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "Allow-RDP"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "3389"
    source_address_prefix      = var.allowed_source_ip
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "assoc" {
  subnet_id                 = azurerm_subnet.subnet.id
  network_security_group_id = azurerm_network_security_group.nsg.id
}

# =====================================================================
# NIC + Public IP (pro VM)
# =====================================================================

resource "azurerm_public_ip" "pip" {
  for_each            = { for k, v in var.vms : k => v if v.public_ip }
  name                = "pip-${each.key}"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  allocation_method   = "Static"
  sku                 = "Standard"
}

resource "azurerm_network_interface" "nic" {
  for_each            = var.vms
  name                = "nic-${each.key}"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.subnet.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = each.value.public_ip ? azurerm_public_ip.pip[each.key].id : null
  }
}

# =====================================================================
# Linux-VMs (Grundkonfiguration über Cloud-Init)
# =====================================================================

resource "azurerm_linux_virtual_machine" "vm" {
  for_each              = local.linux_vms
  name                  = each.key
  location              = azurerm_resource_group.rg.location
  resource_group_name   = azurerm_resource_group.rg.name
  size                  = local.vm_templates[each.value.template]
  admin_username        = var.admin_username
  network_interface_ids = [azurerm_network_interface.nic[each.key].id]

  admin_ssh_key {
    username   = var.admin_username
    public_key = file(pathexpand(var.ssh_public_key_path))
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
    disk_size_gb         = each.value.disk_gb
  }

  source_image_reference {
    publisher = local.images[each.value.image].publisher
    offer     = local.images[each.value.image].offer
    sku       = local.images[each.value.image].sku
    version   = "latest"
  }

  custom_data = base64encode(file(coalesce(each.value.cloud_init, local.default_cloud_init)))

  tags = {
    template = each.value.template
  }
}

# =====================================================================
# Windows-VMs
# =====================================================================

resource "azurerm_windows_virtual_machine" "vm" {
  for_each              = local.windows_vms
  name                  = each.key
  computer_name         = each.key
  location              = azurerm_resource_group.rg.location
  resource_group_name   = azurerm_resource_group.rg.name
  size                  = local.vm_templates[each.value.template]
  admin_username        = var.admin_username
  admin_password        = random_password.windows.result
  network_interface_ids = [azurerm_network_interface.nic[each.key].id]
  timezone              = "W. Europe Standard Time"

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
    disk_size_gb         = each.value.disk_gb
  }

  source_image_reference {
    publisher = local.images[each.value.image].publisher
    offer     = local.images[each.value.image].offer
    sku       = local.images[each.value.image].sku
    version   = "latest"
  }

  tags = {
    template = each.value.template
  }
}

# =====================================================================
# Auto-Shutdown (alle VMs)
# =====================================================================

locals {
  all_vm_ids = merge(
    { for k, vm in azurerm_linux_virtual_machine.vm : k => vm.id },
    { for k, vm in azurerm_windows_virtual_machine.vm : k => vm.id },
  )
}

resource "azurerm_dev_test_global_vm_shutdown_schedule" "shutdown" {
  for_each              = var.vms
  virtual_machine_id    = local.all_vm_ids[each.key]
  location              = azurerm_resource_group.rg.location
  enabled               = true
  daily_recurrence_time = var.shutdown_time
  timezone              = "W. Europe Standard Time"

  notification_settings {
    enabled = false
  }
}

# =====================================================================
# Ausgaben (Zugangsdaten für den Kunden)
# =====================================================================

output "linux_vms" {
  value = {
    for k, vm in azurerm_linux_virtual_machine.vm : k => {
      vorlage  = var.vms[k].template
      groesse  = vm.size
      benutzer = var.admin_username
      private  = vm.private_ip_address
      public   = vm.public_ip_address
      ssh      = vm.public_ip_address != "" ? "ssh ${var.admin_username}@${vm.public_ip_address}" : null
    }
  }
}

output "windows_vms" {
  value = {
    for k, vm in azurerm_windows_virtual_machine.vm : k => {
      vorlage  = var.vms[k].template
      groesse  = vm.size
      benutzer = var.admin_username
      private  = vm.private_ip_address
      public   = vm.public_ip_address
      rdp      = vm.public_ip_address != "" ? "mstsc /v:${vm.public_ip_address}" : null
    }
  }
}

output "windows_admin_password" {
  value     = random_password.windows.result
  sensitive = true # anzeigen mit: terraform output -raw windows_admin_password
}
