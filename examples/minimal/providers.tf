provider "azurerm" {
  features {}

  # azurerm 5 registers no resource providers by default, so name the ones this example needs: the
  # VM and its OS disk, and the virtual network and NIC.
  resource_providers_to_register = [
    "Microsoft.Compute",
    "Microsoft.Network",
  ]

  storage_use_azuread = true
  use_oidc            = true
}
