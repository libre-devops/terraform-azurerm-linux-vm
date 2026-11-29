provider "azurerm" {
  features {}

  # azurerm 5 registers no resource providers by default, so name the ones this example needs: the
  # VMs, disks, run command and SSH keys; the network, NSG, private DNS and bastion; the vault; the
  # Log Analytics workspace; and the VM Insights data collection rule and its associations.
  resource_providers_to_register = [
    "Microsoft.Compute",
    "Microsoft.Insights",
    "Microsoft.KeyVault",
    "Microsoft.Network",
    "Microsoft.OperationalInsights",
  ]

  storage_use_azuread = true
  use_oidc            = true
}
