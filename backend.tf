# State liegt gemeinsam in einem Azure Storage Account,
# damit beide Gruppenmitglieder denselben Stand sehen.
# Die Werte stehen in backend.hcl (wird von bootstrap/ erzeugt):
#
#   terraform init -backend-config=backend.hcl
#
terraform {
  backend "azurerm" {}
}
