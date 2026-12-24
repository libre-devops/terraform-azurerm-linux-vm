# The secure defaults of this module's Linux VMs and data disks. In an HCP Terraform or Terraform
# Enterprise policy set they check every azurerm_linux_virtual_machine and azurerm_managed_disk in a plan,
# whichever module or resource block it comes from.
policy {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 5.0.0, < 6.0.0"
    }
  }
}

resource_policy "azurerm_linux_virtual_machine" "ssh_keys_only" {
  enforcement_level = "advisory"

  # A VM that attaches an existing OS disk has no admin_username, and keeps the sign-in settings the
  # disk already has.
  filter = attrs.admin_username != null

  enforce {
    condition     = attrs.disable_password_authentication == true
    error_message = "Set disable_password_authentication to true and use admin_ssh_key, so that nobody can get in by guessing a password. Changing it replaces the VM."
  }
}

resource_policy "azurerm_linux_virtual_machine" "secure_boot_on" {
  enforcement_level = "advisory"

  enforce {
    condition     = attrs.secure_boot_enabled == true
    error_message = "Set secure_boot_enabled to true, so that the VM starts only signed boot loaders, kernels and drivers. Ignore this for an image, driver or VM size that does not support it; changing it replaces the VM."
  }
}

resource_policy "azurerm_linux_virtual_machine" "vtpm_on" {
  enforcement_level = "advisory"

  enforce {
    condition     = attrs.vtpm_enabled == true
    error_message = "Set vtpm_enabled to true, so that the VM's boot is measured and can be checked. Ignore this for an image or VM size that does not support it; changing it replaces the VM."
  }
}

resource_policy "azurerm_linux_virtual_machine" "patch_assessment_on" {
  enforcement_level = "advisory"

  # Terraform cannot manage the patch settings of a VM that attaches an existing OS disk.
  filter = attrs.admin_username != null

  enforce {
    condition     = attrs.patch_assessment_mode == "AutomaticByPlatform"
    error_message = "Set patch_assessment_mode to AutomaticByPlatform, so that Azure looks for missing updates every day. Ignore this for an image that Azure cannot assess."
  }
}

resource_policy "azurerm_managed_disk" "linux_vm_disk_closed_to_internet" {
  enforcement_level = "advisory"

  locals {
    public_access_off = attrs.public_network_access_enabled == false
    policy_is_closed  = attrs.network_access_policy == "DenyAll" || attrs.network_access_policy == "AllowPrivate"
  }

  enforce {
    condition     = core::anytrue([local.public_access_off, local.policy_is_closed])
    error_message = "Set public_network_access_enabled to false, or network_access_policy to DenyAll, so that nobody can export the disk's data over the internet with a SAS URL. Ignore this for a disk that you upload to or export that way."
  }
}
