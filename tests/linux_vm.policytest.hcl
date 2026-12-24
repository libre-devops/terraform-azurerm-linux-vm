policytest {
  targets = ["linux_vm.policy.hcl"]
}

# What the module builds when only the required inputs are given.
resource "azurerm_linux_virtual_machine" "module_defaults" {
  attrs = {
    admin_username                  = "azureuser"
    disable_password_authentication = true
    secure_boot_enabled             = true
    vtpm_enabled                    = true
    patch_assessment_mode           = "AutomaticByPlatform"
  }
}

# A VM on an existing OS disk (os_managed_disk_id) has no sign-in or patch settings in Terraform.
resource "azurerm_linux_virtual_machine" "attached_os_disk" {
  attrs = {
    admin_username                  = null
    disable_password_authentication = null
    secure_boot_enabled             = true
    vtpm_enabled                    = true
    patch_assessment_mode           = null
  }
}

resource "azurerm_linux_virtual_machine" "passwords_allowed" {
  expect_failure = true
  attrs = {
    admin_username                  = "azureuser"
    disable_password_authentication = false
    secure_boot_enabled             = true
    vtpm_enabled                    = true
    patch_assessment_mode           = "AutomaticByPlatform"
  }
}

resource "azurerm_linux_virtual_machine" "secure_boot_off" {
  expect_failure = true
  attrs = {
    admin_username                  = "azureuser"
    disable_password_authentication = true
    secure_boot_enabled             = false
    vtpm_enabled                    = true
    patch_assessment_mode           = "AutomaticByPlatform"
  }
}

# azurerm does not ask Azure for secure boot when it is not set.
resource "azurerm_linux_virtual_machine" "secure_boot_not_set" {
  expect_failure = true
  attrs = {
    admin_username                  = "azureuser"
    disable_password_authentication = true
    secure_boot_enabled             = null
    vtpm_enabled                    = true
    patch_assessment_mode           = "AutomaticByPlatform"
  }
}

resource "azurerm_linux_virtual_machine" "vtpm_off" {
  expect_failure = true
  attrs = {
    admin_username                  = "azureuser"
    disable_password_authentication = true
    secure_boot_enabled             = true
    vtpm_enabled                    = false
    patch_assessment_mode           = "AutomaticByPlatform"
  }
}

# The same goes for the vTPM.
resource "azurerm_linux_virtual_machine" "vtpm_not_set" {
  expect_failure = true
  attrs = {
    admin_username                  = "azureuser"
    disable_password_authentication = true
    secure_boot_enabled             = true
    vtpm_enabled                    = null
    patch_assessment_mode           = "AutomaticByPlatform"
  }
}

resource "azurerm_linux_virtual_machine" "patches_not_assessed" {
  expect_failure = true
  attrs = {
    admin_username                  = "azureuser"
    disable_password_authentication = true
    secure_boot_enabled             = true
    vtpm_enabled                    = true
    patch_assessment_mode           = "ImageDefault"
  }
}

# What the module builds for a data disk when only its size is given.
resource "azurerm_managed_disk" "module_defaults" {
  attrs = {
    public_network_access_enabled = false
    network_access_policy         = "DenyAll"
  }
}

# Either setting is enough on its own.
resource "azurerm_managed_disk" "public_access_off" {
  attrs = {
    public_network_access_enabled = false
    network_access_policy         = "AllowAll"
  }
}

resource "azurerm_managed_disk" "export_denied" {
  attrs = {
    public_network_access_enabled = true
    network_access_policy         = "DenyAll"
  }
}

resource "azurerm_managed_disk" "private_endpoints_only" {
  attrs = {
    public_network_access_enabled = true
    network_access_policy         = "AllowPrivate"
  }
}

# What azurerm sends when both are left out.
resource "azurerm_managed_disk" "open_to_internet" {
  expect_failure = true
  attrs = {
    public_network_access_enabled = true
    network_access_policy         = "AllowAll"
  }
}

resource "azurerm_managed_disk" "neither_set" {
  expect_failure = true
  attrs = {
    public_network_access_enabled = null
    network_access_policy         = null
  }
}
