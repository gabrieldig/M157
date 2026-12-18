# =====================================================================
# Einmalig: Storage Account für den gemeinsamen Terraform-State anlegen
#
#   cd bootstrap
#   terraform init
#   terraform apply -var-file=../terraform.tfvars
#
# Schreibt danach ../backend.hcl. Der State dieses Bootstrap-Schritts
# bleibt lokal (bootstrap/terraform.tfstate, von Git ignoriert).
# Nicht zerstören, solange das Projekt läuft!
# =====================================================================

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
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
  }
}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

variable "subscription_id" {
  type = string
}

variable "location" {
  type    = string
  default = "italynorth"
}

# Werden aus ../terraform.tfvars mitgelesen, hier nicht gebraucht
variable "allowed_source_ip" {
  type    = string
  default = null
}

resource "random_string" "suffix" {
  length  = 6
  upper   = false
  special = false
}

resource "azurerm_resource_group" "tfstate" {
  name     = "rg-m157-tfstate"
  location = var.location
}

resource "azurerm_storage_account" "tfstate" {
  name                            = "stm157tf${random_string.suffix.result}"
  resource_group_name             = azurerm_resource_group.tfstate.name
  location                        = azurerm_resource_group.tfstate.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false

  blob_properties {
    versioning_enabled = true # alte State-Versionen bleiben erhalten
  }
}

resource "azurerm_storage_container" "tfstate" {
  name                  = "tfstate"
  storage_account_id    = azurerm_storage_account.tfstate.id
  container_access_type = "private"
}

resource "local_file" "backend_hcl" {
  filename = "${path.module}/../backend.hcl"
  content  = <<-EOT
    # Automatisch erzeugt von bootstrap/ – wird ins Git committet
    subscription_id      = "${var.subscription_id}"
    resource_group_name  = "${azurerm_resource_group.tfstate.name}"
    storage_account_name = "${azurerm_storage_account.tfstate.name}"
    container_name       = "${azurerm_storage_container.tfstate.name}"
    key                  = "m157-vms.tfstate"
  EOT
}

output "storage_account" {
  value = azurerm_storage_account.tfstate.name
}
