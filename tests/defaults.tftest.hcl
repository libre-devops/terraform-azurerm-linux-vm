# Plan-time tests for the module. The azurerm provider is mocked, so no credentials, no features
# block, and no cloud calls are needed:
#   terraform init -backend=false && terraform test

mock_provider "azurerm" {
  # Downstream resources parse these ids, so the mocks must be real-shaped.
  mock_resource "azurerm_network_interface" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/networkInterfaces/nic-mock"
    }
  }
  mock_resource "azurerm_linux_virtual_machine" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Compute/virtualMachines/vm-mock"
    }
  }
  mock_resource "azurerm_managed_disk" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Compute/disks/disk-mock"
    }
  }
  mock_resource "azurerm_monitor_data_collection_rule" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Insights/dataCollectionRules/dcr-mock"
    }
  }
}

variables {
  resource_group_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001"
  location          = "uksouth"
  tags              = { Environment = "tst" }
}

# The secure defaults: SSH-only, Trusted Launch, system identity, managed boot diagnostics, and the
# friendly catalog resolving to a verified Gen2 reference.
run "secure_defaults_with_catalog" {
  command = apply

  variables {
    linux_virtual_machines = {
      "vm-app" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet-app"
        admin_ssh_keys = [{
          public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example"
        }]
      }
    }
  }

  assert {
    condition     = azurerm_linux_virtual_machine.this["vm-app"].disable_password_authentication == true
    error_message = "SSH-only should be the default."
  }

  assert {
    condition     = azurerm_linux_virtual_machine.this["vm-app"].secure_boot_enabled == true && azurerm_linux_virtual_machine.this["vm-app"].vtpm_enabled == true
    error_message = "Trusted Launch should be the default."
  }

  assert {
    condition     = azurerm_linux_virtual_machine.this["vm-app"].identity[0].type == "SystemAssigned"
    error_message = "A system-assigned identity should be the default."
  }

  assert {
    condition     = length(azurerm_linux_virtual_machine.this["vm-app"].boot_diagnostics) == 1
    error_message = "Managed boot diagnostics should be on by default."
  }

  assert {
    condition     = azurerm_linux_virtual_machine.this["vm-app"].source_image_reference[0].publisher == "Canonical" && azurerm_linux_virtual_machine.this["vm-app"].source_image_reference[0].offer == "ubuntu-24_04-lts"
    error_message = "Ubuntu2404 should resolve to the verified Canonical reference."
  }

  assert {
    condition     = azurerm_network_interface.this["vm-app"].name == "nic-vm-app"
    error_message = "The NIC name should derive from the VM name."
  }

  assert {
    condition     = azurerm_linux_virtual_machine.this["vm-app"].patch_assessment_mode == "AutomaticByPlatform"
    error_message = "Platform patch assessment should be the default."
  }
}

# An unknown catalog key fails the plan with the key list.
run "rejects_unknown_catalog_key" {
  command = plan

  variables {
    linux_virtual_machines = {
      "vm-bad" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "ArchLinuxBtw"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  expect_failures = [azurerm_linux_virtual_machine.this]
}

# SSH-only without keys is rejected by variable validation.
run "rejects_sshonly_without_keys" {
  command = plan

  variables {
    linux_virtual_machines = {
      "vm-bad" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
      }
    }
  }

  expect_failures = [var.linux_virtual_machines]
}

# Password auth works but the posture checks make it visible.
run "password_auth_is_flagged" {
  command = plan

  variables {
    linux_virtual_machines = {
      "vm-legacy" = {
        size                            = "Standard_B2s"
        admin_username                  = "azureuser"
        admin_password                  = "CorrectHorseBatteryStaple1!"
        disable_password_authentication = false
        source_image_simple             = "Ubuntu2204"
        subnet_id                       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
      }
    }
  }

  expect_failures = [check.password_auth_optins_are_visible]
}

# Data disks: auto-assigned LUNs follow sorted declaration order; explicit LUNs win.
run "data_disks" {
  command = apply

  variables {
    linux_virtual_machines = {
      "vm-data" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Debian12"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
        data_disks = {
          "disk-b" = { disk_size_gb = 64 }
          "disk-a" = { disk_size_gb = 32 }
          "disk-z" = { disk_size_gb = 16, lun = 9 }
        }
      }
    }
  }

  assert {
    condition     = azurerm_virtual_machine_data_disk_attachment.data["vm-data|disk-a"].lun == 0 && azurerm_virtual_machine_data_disk_attachment.data["vm-data|disk-b"].lun == 1
    error_message = "Auto LUNs should follow sorted disk-name order."
  }

  assert {
    condition     = azurerm_virtual_machine_data_disk_attachment.data["vm-data|disk-z"].lun == 9
    error_message = "An explicit LUN should win."
  }

  assert {
    condition     = azurerm_managed_disk.data["vm-data|disk-b"].disk_size_gb == 64
    error_message = "Disk sizes should pass through."
  }
}

# VM Insights: the DCR is created, the agent lands on every VM, and the association points at the DCR.
run "vm_insights_created" {
  command = apply

  variables {
    vm_insights = {
      log_analytics_workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.OperationalInsights/workspaces/log-t"
    }
    linux_virtual_machines = {
      "vm-mon" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
      "vm-optout" = {
        size                  = "Standard_B2s"
        admin_username        = "azureuser"
        source_image_simple   = "Ubuntu2404"
        subnet_id             = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        monitor_agent_enabled = false
        admin_ssh_keys        = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  assert {
    condition     = length(azurerm_monitor_data_collection_rule.vm_insights) == 1
    error_message = "The VM Insights DCR should be created."
  }

  assert {
    condition     = length(azurerm_virtual_machine_extension.monitor_agent) == 1 && can(azurerm_virtual_machine_extension.monitor_agent["vm-mon"])
    error_message = "The monitor agent should land on vm-mon only (vm-optout opted out)."
  }

  assert {
    condition     = length(azurerm_monitor_data_collection_rule_association.vm_insights) == 1
    error_message = "The DCR association should follow the agent."
  }

  assert {
    condition     = azurerm_monitor_data_collection_rule.vm_insights[0].name == "dcr-vminsights-linux-${provider::azurerm::parse_resource_id(var.resource_group_id).resource_group_name}"
    error_message = "The created DCR's name should carry the OS, so windows-vm and linux-vm calls in one resource group do not collide."
  }
}

# An existing DCR id is associated without creating a new rule.
run "vm_insights_existing_dcr" {
  command = apply

  variables {
    vm_insights = {
      data_collection_rule_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Insights/dataCollectionRules/dcr-existing"
    }
    linux_virtual_machines = {
      "vm-mon" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  assert {
    condition     = length(azurerm_monitor_data_collection_rule.vm_insights) == 0
    error_message = "No DCR should be created when an existing one is passed."
  }

  assert {
    condition     = azurerm_monitor_data_collection_rule_association.vm_insights["vm-mon"].data_collection_rule_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Insights/dataCollectionRules/dcr-existing"
    error_message = "The association should point at the existing DCR."
  }
}

# A public IP on the NIC works (input only) but the posture check makes it visible.
run "public_ip_is_flagged" {
  command = plan

  variables {
    linux_virtual_machines = {
      "vm-exposed" = {
        size                 = "Standard_B2s"
        admin_username       = "azureuser"
        source_image_simple  = "Ubuntu2404"
        subnet_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        public_ip_address_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/publicIPAddresses/pip-t"
        admin_ssh_keys       = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  expect_failures = [check.public_ps_are_visible]
}

# Spot pricing passes through.
run "spot_instance" {
  command = apply

  variables {
    linux_virtual_machines = {
      "vm-spot" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        spot                = { max_bid_price = 0.05, eviction_policy = "Delete" }
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  assert {
    condition     = azurerm_linux_virtual_machine.this["vm-spot"].priority == "Spot" && azurerm_linux_virtual_machine.this["vm-spot"].eviction_policy == "Delete"
    error_message = "Spot configuration should pass through."
  }
}

# Identity flexibility: None omits the block entirely; both types carry user identity ids.
run "identity_flexibility" {
  command = apply

  variables {
    linux_virtual_machines = {
      "vm-noid" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        identity            = { type = "None" }
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
      "vm-both" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        identity = {
          type         = "SystemAssigned, UserAssigned"
          identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-t"]
        }
        admin_ssh_keys = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  assert {
    condition     = length(azurerm_linux_virtual_machine.this["vm-noid"].identity) == 0
    error_message = "identity None should omit the identity block entirely."
  }

  assert {
    condition     = azurerm_linux_virtual_machine.this["vm-both"].identity[0].type == "SystemAssigned, UserAssigned"
    error_message = "Combined identities should pass through."
  }
}

# A UserAssigned identity without identity_ids is refused at plan time.
run "rejects_user_assigned_identity_without_ids" {
  command = plan

  variables {
    linux_virtual_machines = {
      "vm-ua" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        identity            = { type = "UserAssigned" }
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  expect_failures = [var.linux_virtual_machines]
}

# identity_ids with a SystemAssigned identity is refused too.
run "rejects_identity_ids_with_system_assigned" {
  command = plan

  variables {
    linux_virtual_machines = {
      "vm-sa" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        identity = {
          type         = "SystemAssigned"
          identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-t"]
        }
        admin_ssh_keys = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  expect_failures = [var.linux_virtual_machines]
}

# cloud_init is base64-encoded for you.
run "cloud_init_encoded" {
  command = apply

  variables {
    linux_virtual_machines = {
      "vm-ci" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        cloud_init          = "#cloud-config\npackages:\n  - nginx\n"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  assert {
    condition     = azurerm_linux_virtual_machine.this["vm-ci"].custom_data == base64encode("#cloud-config\npackages:\n  - nginx\n")
    error_message = "cloud_init should land base64-encoded in custom_data."
  }
}

# cloud_init and custom_data together are rejected.
run "rejects_cloud_init_with_custom_data" {
  command = plan

  variables {
    linux_virtual_machines = {
      "vm-bad" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        cloud_init          = "#cloud-config\n"
        custom_data         = "I2Nsb3VkLWNvbmZpZwo="
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  expect_failures = [var.linux_virtual_machines]
}

# Rocky's catalog entry carries its marketplace plan, and acceptance creates the (deduplicated)
# agreement.
run "rocky_plan_flows" {
  command = apply

  variables {
    linux_virtual_machines = {
      "vm-rocky" = {
        size                         = "Standard_B2s"
        admin_username               = "azureuser"
        source_image_simple          = "Rocky9"
        accept_marketplace_agreement = true
        subnet_id                    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys               = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  assert {
    condition     = azurerm_linux_virtual_machine.this["vm-rocky"].plan[0].name == "9-base" && azurerm_linux_virtual_machine.this["vm-rocky"].plan[0].publisher == "resf"
    error_message = "The catalog-carried Rocky plan should flow into the VM's plan block."
  }

  assert {
    condition     = length(azurerm_marketplace_agreement.this) == 1
    error_message = "Accepting the agreement should create exactly one (deduplicated) marketplace agreement."
  }
}

# Feature registrations: the string form splits into provider/feature, and the encryption-at-host
# reminder fires when the flag is set without the registration.
run "feature_registration" {
  command = apply

  variables {
    resource_provider_feature_registrations = ["Microsoft.Compute/EncryptionAtHost"]
    linux_virtual_machines = {
      "vm-eah" = {
        size                       = "Standard_B2s"
        admin_username             = "azureuser"
        source_image_simple        = "Ubuntu2404"
        subnet_id                  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        encryption_at_host_enabled = true
        admin_ssh_keys             = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  assert {
    condition     = azurerm_resource_provider_feature_registration.this["Microsoft.Compute/EncryptionAtHost"].provider_name == "Microsoft.Compute" && azurerm_resource_provider_feature_registration.this["Microsoft.Compute/EncryptionAtHost"].name == "EncryptionAtHost"
    error_message = "The feature string should split into provider and feature names."
  }
}

run "flags_encryption_at_host_without_feature" {
  command = plan

  variables {
    linux_virtual_machines = {
      "vm-eah" = {
        size                       = "Standard_B2s"
        admin_username             = "azureuser"
        source_image_simple        = "Ubuntu2404"
        subnet_id                  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        encryption_at_host_enabled = true
        admin_ssh_keys             = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  expect_failures = [check.encryption_at_host_feature_reminder]
}

# data_collection_rule_name overrides the created DCR's name (two linux calls in one resource group).
run "vm_insights_dcr_name_override" {
  command = apply

  variables {
    vm_insights = {
      log_analytics_workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.OperationalInsights/workspaces/log-t"
      data_collection_rule_name  = "dcr-vminsights-linux-app"
    }
    linux_virtual_machines = {
      "vm-mon" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  assert {
    condition     = azurerm_monitor_data_collection_rule.vm_insights[0].name == "dcr-vminsights-linux-app"
    error_message = "data_collection_rule_name should name the created DCR."
  }
}

# A DCR name alongside an existing DCR id does nothing, so it is rejected rather than ignored.
run "rejects_dcr_name_with_existing_dcr" {
  command = plan

  variables {
    vm_insights = {
      data_collection_rule_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Insights/dataCollectionRules/dcr-existing"
      data_collection_rule_name = "dcr-unused"
    }
    linux_virtual_machines = {
      "vm-mon" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  expect_failures = [var.vm_insights]
}

# Data disks default to no public network access and a DenyAll network access policy (Azure's own
# default is AllowAll from anywhere), and follow the VM's zone.
run "data_disks_deny_network_access_by_default" {
  command = plan

  variables {
    linux_virtual_machines = {
      "vm-data" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        zone                = "2"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
        data_disks          = { "disk-a" = { disk_size_gb = 32 } }
      }
    }
  }

  assert {
    condition     = azurerm_managed_disk.data["vm-data|disk-a"].public_network_access_enabled == false
    error_message = "Data disks should have public network access off by default."
  }

  assert {
    condition     = azurerm_managed_disk.data["vm-data|disk-a"].network_access_policy == "DenyAll"
    error_message = "Data disks should default to the DenyAll network access policy."
  }

  assert {
    condition     = azurerm_managed_disk.data["vm-data|disk-a"].zone == "2"
    error_message = "A data disk should follow its VM's zone."
  }
}

# Opening a data disk to the network works, but the posture check makes it visible.
run "data_disk_network_access_optin_is_flagged" {
  command = plan

  variables {
    linux_virtual_machines = {
      "vm-data" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
        data_disks = {
          "disk-open" = { disk_size_gb = 32, public_network_access_enabled = true, network_access_policy = "AllowAll" }
        }
      }
    }
  }

  expect_failures = [check.data_disk_network_access_optins_are_visible]
}

# Private endpoints through a disk access resource: AllowPrivate with disk_access_id, and every new
# disk and attachment argument passes through.
run "data_disk_inputs_reach_resources" {
  command = plan

  variables {
    linux_virtual_machines = {
      "vm-data" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
        data_disks = {
          "disk-a" = {
            disk_size_gb              = 1024
            storage_account_type      = "Premium_LRS"
            caching                   = "None"
            tier                      = "P40"
            max_shares                = 2
            write_accelerator_enabled = true
            attachment_create_option  = "Attach"
            network_access_policy     = "AllowPrivate"
            disk_access_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Compute/diskAccesses/da-t"
          }
        }
      }
    }
  }

  assert {
    condition     = azurerm_managed_disk.data["vm-data|disk-a"].network_access_policy == "AllowPrivate" && azurerm_managed_disk.data["vm-data|disk-a"].disk_access_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Compute/diskAccesses/da-t"
    error_message = "AllowPrivate and the disk access id should reach the disk."
  }

  assert {
    condition     = azurerm_managed_disk.data["vm-data|disk-a"].tier == "P40" && azurerm_managed_disk.data["vm-data|disk-a"].max_shares == 2
    error_message = "tier and max_shares should reach the disk."
  }

  assert {
    condition     = azurerm_virtual_machine_data_disk_attachment.data["vm-data|disk-a"].write_accelerator_enabled == true && azurerm_virtual_machine_data_disk_attachment.data["vm-data|disk-a"].create_option == "Attach"
    error_message = "write_accelerator_enabled and attachment_create_option should reach the attachment."
  }
}

# A disk access id only works with AllowPrivate, so any other policy with one is rejected.
run "rejects_disk_access_without_allow_private" {
  command = plan

  variables {
    linux_virtual_machines = {
      "vm-data" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
        data_disks = {
          "disk-a" = {
            disk_size_gb   = 32
            disk_access_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Compute/diskAccesses/da-t"
          }
        }
      }
    }
  }

  expect_failures = [var.linux_virtual_machines]
}

# An empty data disk (the default create option) still needs a size.
run "rejects_empty_data_disk_without_size" {
  command = plan

  variables {
    linux_virtual_machines = {
      "vm-data" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
        data_disks          = { "disk-a" = {} }
      }
    }
  }

  expect_failures = [var.linux_virtual_machines]
}

# os_managed_disk_id attaches an existing OS disk: no image, no admin account, no SSH keys, and the OS
# disk keeps its own name and storage type.
run "attaches_existing_os_disk" {
  command = plan

  variables {
    linux_virtual_machines = {
      "vm-attach" = {
        size               = "Standard_B2s"
        os_managed_disk_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Compute/disks/osdisk-restored"
        subnet_id          = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
      }
    }
  }

  assert {
    condition     = azurerm_linux_virtual_machine.this["vm-attach"].os_managed_disk_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Compute/disks/osdisk-restored"
    error_message = "os_managed_disk_id should reach the VM."
  }

  assert {
    condition     = length(azurerm_linux_virtual_machine.this["vm-attach"].source_image_reference) == 0 && azurerm_linux_virtual_machine.this["vm-attach"].source_image_id == null
    error_message = "A VM attaching an OS disk should carry no image."
  }

  assert {
    condition     = azurerm_linux_virtual_machine.this["vm-attach"].admin_username == null && length(azurerm_linux_virtual_machine.this["vm-attach"].admin_ssh_key) == 0
    error_message = "A VM attaching an OS disk should set no OS profile."
  }
}

# The OS profile cannot be set on a VM that attaches an existing OS disk.
run "rejects_os_profile_with_attached_os_disk" {
  command = plan

  variables {
    linux_virtual_machines = {
      "vm-attach" = {
        size               = "Standard_B2s"
        os_managed_disk_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Compute/disks/osdisk-restored"
        subnet_id          = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        computer_name      = "attached"
      }
    }
  }

  expect_failures = [var.linux_virtual_machines]
}

run "rejects_admin_username_with_attached_os_disk" {
  command = plan

  variables {
    linux_virtual_machines = {
      "vm-attach" = {
        size               = "Standard_B2s"
        admin_username     = "azureuser"
        os_managed_disk_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Compute/disks/osdisk-restored"
        subnet_id          = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
      }
    }
  }

  expect_failures = [var.linux_virtual_machines]
}

# Ephemeral OS disks take a placement.
run "diff_disk_placement" {
  command = plan

  variables {
    linux_virtual_machines = {
      "vm-eph" = {
        size                = "Standard_D2ds_v5"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
        os_disk = {
          caching            = "ReadOnly"
          diff_disk_settings = { option = "Local", placement = "ResourceDisk" }
        }
      }
    }
  }

  assert {
    condition     = azurerm_linux_virtual_machine.this["vm-eph"].os_disk[0].diff_disk_settings[0].placement == "ResourceDisk"
    error_message = "diff_disk_settings.placement should reach the OS disk."
  }
}

run "rejects_unknown_diff_disk_placement" {
  command = plan

  variables {
    linux_virtual_machines = {
      "vm-eph" = {
        size                = "Standard_D2ds_v5"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
        os_disk = {
          caching            = "ReadOnly"
          diff_disk_settings = { option = "Local", placement = "TempDisk" }
        }
      }
    }
  }

  expect_failures = [var.linux_virtual_machines]
}

# The NIC's new inputs: an internal DNS label, NVA auxiliary mode and SKU, a gateway load balancer
# on the primary configuration, and a secondary IPv6 configuration in the same subnet.
run "nic_inputs_reach_nic" {
  command = plan

  variables {
    linux_virtual_machines = {
      "vm-nva" = {
        size                                               = "Standard_D4s_v5"
        admin_username                                     = "azureuser"
        source_image_simple                                = "Ubuntu2404"
        subnet_id                                          = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        internal_dns_name_label                            = "nva01"
        auxiliary_mode                                     = "AcceleratedConnections"
        auxiliary_sku                                      = "A2"
        gateway_load_balancer_frontend_ip_configuration_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/loadBalancers/lb-gw/frontendIPConfigurations/fe-gw"
        additional_ip_configurations = [
          { name = "ipconfig-v6", private_ip_address_version = "IPv6" },
        ]
        admin_ssh_keys = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  assert {
    condition     = azurerm_network_interface.this["vm-nva"].internal_dns_name_label == "nva01"
    error_message = "internal_dns_name_label should reach the NIC."
  }

  assert {
    condition     = azurerm_network_interface.this["vm-nva"].auxiliary_mode == "AcceleratedConnections" && azurerm_network_interface.this["vm-nva"].auxiliary_sku == "A2"
    error_message = "auxiliary_mode and auxiliary_sku should reach the NIC."
  }

  assert {
    condition     = length(azurerm_network_interface.this["vm-nva"].ip_configuration) == 2
    error_message = "additional_ip_configurations should add an ip_configuration block each."
  }

  assert {
    condition     = azurerm_network_interface.this["vm-nva"].ip_configuration[0].primary == true && azurerm_network_interface.this["vm-nva"].ip_configuration[0].private_ip_address_version == "IPv4"
    error_message = "The first ip_configuration should be the primary IPv4 one."
  }

  assert {
    condition     = azurerm_network_interface.this["vm-nva"].ip_configuration[1].private_ip_address_version == "IPv6" && azurerm_network_interface.this["vm-nva"].ip_configuration[1].subnet_id == azurerm_network_interface.this["vm-nva"].ip_configuration[0].subnet_id
    error_message = "A secondary configuration should take its IP version and the VM's subnet."
  }

  assert {
    condition     = azurerm_network_interface.this["vm-nva"].ip_configuration[0].gateway_load_balancer_frontend_ip_configuration_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/loadBalancers/lb-gw/frontendIPConfigurations/fe-gw"
    error_message = "The gateway load balancer frontend should reach the primary configuration."
  }
}

run "rejects_auxiliary_mode_without_sku" {
  command = plan

  variables {
    linux_virtual_machines = {
      "vm-nva" = {
        size                = "Standard_D4s_v5"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        auxiliary_mode      = "MaxConnections"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  expect_failures = [var.linux_virtual_machines]
}

# VM Insights over private link: the endpoint reaches the created rule and every monitored VM gets a
# configurationAccessEndpoint association; the rule's other new settings reach it too.
run "vm_insights_endpoint_and_rule_settings" {
  command = apply

  variables {
    vm_insights = {
      log_analytics_workspace_id       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.OperationalInsights/workspaces/log-t"
      data_collection_endpoint_id      = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Insights/dataCollectionEndpoints/dce-t"
      data_collection_rule_description = "VM Insights for the app tier."
      data_collection_rule_kind        = "Linux"
      sampling_frequency_in_seconds    = 300
      transform_kql                    = "source | where Namespace != 'LogicalDisk'"
    }
    linux_virtual_machines = {
      "vm-mon" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  assert {
    condition     = azurerm_monitor_data_collection_rule.vm_insights[0].data_collection_endpoint_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Insights/dataCollectionEndpoints/dce-t"
    error_message = "data_collection_endpoint_id should reach the created rule."
  }

  assert {
    condition     = azurerm_monitor_data_collection_rule_association.vm_insights_endpoint["vm-mon"].name == "configurationAccessEndpoint" && azurerm_monitor_data_collection_rule_association.vm_insights_endpoint["vm-mon"].data_collection_endpoint_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Insights/dataCollectionEndpoints/dce-t"
    error_message = "Each monitored VM should be associated with the endpoint."
  }

  assert {
    condition     = azurerm_monitor_data_collection_rule.vm_insights[0].kind == "Linux" && azurerm_monitor_data_collection_rule.vm_insights[0].description == "VM Insights for the app tier."
    error_message = "data_collection_rule_kind and data_collection_rule_description should reach the rule."
  }

  assert {
    condition     = azurerm_monitor_data_collection_rule.vm_insights[0].data_sources[0].performance_counter[0].sampling_frequency_in_seconds == 300
    error_message = "sampling_frequency_in_seconds should reach the performance counters."
  }

  assert {
    condition     = azurerm_monitor_data_collection_rule.vm_insights[0].data_flow[0].transform_kql == "source | where Namespace != 'LogicalDisk'"
    error_message = "transform_kql should reach the data flow."
  }
}

# Without an endpoint there is no endpoint association, and the rule keeps its defaults.
run "vm_insights_rule_defaults" {
  command = plan

  variables {
    vm_insights = {
      log_analytics_workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.OperationalInsights/workspaces/log-t"
    }
    linux_virtual_machines = {
      "vm-mon" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  assert {
    condition     = length(azurerm_monitor_data_collection_rule_association.vm_insights_endpoint) == 0
    error_message = "No endpoint association should be made without data_collection_endpoint_id."
  }

  assert {
    condition     = azurerm_monitor_data_collection_rule.vm_insights[0].kind == null && azurerm_monitor_data_collection_rule.vm_insights[0].data_sources[0].performance_counter[0].sampling_frequency_in_seconds == 60
    error_message = "The rule should stay OS-agnostic and sample every 60 seconds by default."
  }

  assert {
    condition     = azurerm_monitor_data_collection_rule.vm_insights[0].identity[0].type == "SystemAssigned"
    error_message = "The created rule should get a system-assigned identity when data_collection_rule_identity is unset."
  }
}

# data_collection_rule_identity = { type = "None" } leaves the rule without an identity block.
run "vm_insights_rule_identity_none" {
  command = plan

  variables {
    vm_insights = {
      log_analytics_workspace_id    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.OperationalInsights/workspaces/log-t"
      data_collection_rule_identity = { type = "None" }
    }
    linux_virtual_machines = {
      "vm-mon" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  assert {
    condition     = length(azurerm_monitor_data_collection_rule.vm_insights[0].identity) == 0
    error_message = "data_collection_rule_identity None should omit the rule's identity block."
  }
}

# A UserAssigned rule identity without identity_ids is refused at plan time.
run "rejects_rule_user_assigned_identity_without_ids" {
  command = plan

  variables {
    vm_insights = {
      log_analytics_workspace_id    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.OperationalInsights/workspaces/log-t"
      data_collection_rule_identity = { type = "UserAssigned" }
    }
    linux_virtual_machines = {
      "vm-mon" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  expect_failures = [var.vm_insights]
}

# azurerm takes one identity type on a data collection rule, so the combined type is refused at plan
# time rather than by the provider.
run "rejects_rule_combined_identity_type" {
  command = plan

  variables {
    vm_insights = {
      log_analytics_workspace_id    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.OperationalInsights/workspaces/log-t"
      data_collection_rule_identity = { type = "SystemAssigned, UserAssigned", identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-t"] }
    }
    linux_virtual_machines = {
      "vm-mon" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  expect_failures = [var.vm_insights]
}

# The rule identity shapes the rule the module creates, so it is refused with an existing rule.
run "rejects_rule_identity_with_existing_dcr" {
  command = plan

  variables {
    vm_insights = {
      data_collection_rule_id       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Insights/dataCollectionRules/dcr-existing"
      data_collection_rule_identity = { type = "None" }
    }
    linux_virtual_machines = {
      "vm-mon" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  expect_failures = [var.vm_insights]
}

run "rejects_rule_settings_with_existing_dcr" {
  command = plan

  variables {
    vm_insights = {
      data_collection_rule_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Insights/dataCollectionRules/dcr-existing"
      transform_kql           = "source"
    }
    linux_virtual_machines = {
      "vm-mon" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  expect_failures = [var.vm_insights]
}

run "rejects_unknown_dcr_kind" {
  command = plan

  variables {
    vm_insights = {
      log_analytics_workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.OperationalInsights/workspaces/log-t"
      data_collection_rule_kind  = "Direct"
    }
    linux_virtual_machines = {
      "vm-mon" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  expect_failures = [var.vm_insights]
}

# The monitor agent extension's settings (for example a user-assigned identity for the agent) and
# its key vault protected settings reach the extension.
run "monitor_agent_settings_reach_extension" {
  command = plan

  variables {
    vm_insights = {
      log_analytics_workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.OperationalInsights/workspaces/log-t"
    }
    linux_virtual_machines = {
      "vm-mon" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
        monitor_agent = {
          settings                    = "{\"authentication\":{\"managedIdentity\":{\"identifier-name\":\"mi_res_id\",\"identifier-value\":\"/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ama\"}}}"
          failure_suppression_enabled = true
          provision_after_extensions  = ["CustomScript"]
          protected_settings_from_key_vault = {
            secret_url      = "https://kv-t.vault.azure.net/secrets/ama-proxy/00000000000000000000000000000000"
            source_vault_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.KeyVault/vaults/kv-t"
          }
        }
      }
    }
  }

  assert {
    condition     = jsondecode(azurerm_virtual_machine_extension.monitor_agent["vm-mon"].settings).authentication.managedIdentity["identifier-name"] == "mi_res_id"
    error_message = "monitor_agent.settings should reach the extension."
  }

  assert {
    condition     = azurerm_virtual_machine_extension.monitor_agent["vm-mon"].failure_suppression_enabled == true && azurerm_virtual_machine_extension.monitor_agent["vm-mon"].provision_after_extensions == tolist(["CustomScript"])
    error_message = "failure_suppression_enabled and provision_after_extensions should reach the extension."
  }

  assert {
    condition     = azurerm_virtual_machine_extension.monitor_agent["vm-mon"].protected_settings_from_key_vault[0].source_vault_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.KeyVault/vaults/kv-t"
    error_message = "protected_settings_from_key_vault should reach the extension."
  }
}

# The run command's parameters, output blob and managed identities reach the resource.
run "run_command_inputs_reach_resource" {
  command = plan

  variables {
    linux_virtual_machines = {
      "vm-run" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
        run_command = {
          script_uri                   = "https://stscripts.blob.core.windows.net/scripts/bootstrap.sh"
          script_uri_managed_identity  = {}
          output_blob_uri              = "https://stlogs.blob.core.windows.net/runs/vm-run.out"
          output_blob_managed_identity = { client_id = "00000000-0000-0000-0000-000000000001" }
          parameters                   = [{ name = "ENVIRONMENT", value = "tst" }]
          protected_parameters         = [{ name = "TOKEN", value = "not-a-real-token" }]
        }
      }
    }
  }

  assert {
    condition     = azurerm_virtual_machine_run_command.this["vm-run"].parameter[0].name == "ENVIRONMENT" && length(azurerm_virtual_machine_run_command.this["vm-run"].protected_parameter) == 1
    error_message = "parameters and protected_parameters should become their blocks."
  }

  assert {
    condition     = azurerm_virtual_machine_run_command.this["vm-run"].output_blob_uri == "https://stlogs.blob.core.windows.net/runs/vm-run.out" && length(azurerm_virtual_machine_run_command.this["vm-run"].output_blob_managed_identity) == 1
    error_message = "output_blob_uri and its managed identity should reach the run command."
  }

  assert {
    condition     = length(azurerm_virtual_machine_run_command.this["vm-run"].source[0].script_uri_managed_identity) == 1 && length(azurerm_virtual_machine_run_command.this["vm-run"].error_blob_managed_identity) == 0
    error_message = "An empty script_uri_managed_identity should add the block (the VM's system identity), and unset identities none."
  }
}

# Every timeout the caller sets reaches its resource; the keys left out stay unset.
run "timeouts_reach_resources" {
  command = plan

  variables {
    marketplace_agreement_timeouts                  = { create = "11m" }
    resource_provider_registrations                 = ["Microsoft.Monitor"]
    resource_provider_registration_timeouts         = { create = "90m" }
    resource_provider_feature_registrations         = ["Microsoft.Compute/EncryptionAtHost"]
    resource_provider_feature_registration_timeouts = { delete = "12m" }
    vm_insights = {
      log_analytics_workspace_id    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.OperationalInsights/workspaces/log-t"
      data_collection_endpoint_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Insights/dataCollectionEndpoints/dce-t"
      data_collection_rule_timeouts = { update = "13m" }
    }
    linux_virtual_machines = {
      "vm-t" = {
        size                           = "Standard_B2s"
        admin_username                 = "azureuser"
        source_image_simple            = "Rocky9"
        accept_marketplace_agreement   = true
        subnet_id                      = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        application_security_group_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/applicationSecurityGroups/asg-t"]
        admin_ssh_keys                 = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
        encryption_at_host_enabled     = true
        timeouts                       = { create = "50m", delete = "40m" }
        nic_timeouts                   = { create = "14m" }
        asg_association_timeouts       = { create = "15m" }
        dcr_association_timeouts       = { create = "16m" }
        dce_association_timeouts       = { create = "17m" }
        monitor_agent                  = { timeouts = { create = "18m" } }
        run_command                    = { script = "true", timeouts = { create = "19m" } }
        data_disks = {
          "disk-a" = { disk_size_gb = 32, timeouts = { create = "20m" }, attachment_timeouts = { create = "21m" } }
        }
      }
    }
  }

  assert {
    condition     = azurerm_linux_virtual_machine.this["vm-t"].timeouts.create == "50m" && azurerm_linux_virtual_machine.this["vm-t"].timeouts.delete == "40m"
    error_message = "The VM's timeouts should reach the VM."
  }

  assert {
    condition     = azurerm_linux_virtual_machine.this["vm-t"].timeouts.read == null && azurerm_linux_virtual_machine.this["vm-t"].timeouts.update == null
    error_message = "Timeouts the caller leaves out should stay unset, so the provider's defaults apply."
  }

  assert {
    condition     = azurerm_network_interface.this["vm-t"].timeouts.create == "14m" && azurerm_network_interface_application_security_group_association.this["vm-t|asg0"].timeouts.create == "15m"
    error_message = "nic_timeouts and asg_association_timeouts should reach the NIC and its ASG association."
  }

  assert {
    condition     = azurerm_monitor_data_collection_rule_association.vm_insights["vm-t"].timeouts.create == "16m" && azurerm_monitor_data_collection_rule_association.vm_insights_endpoint["vm-t"].timeouts.create == "17m"
    error_message = "dcr_association_timeouts and dce_association_timeouts should reach their associations."
  }

  assert {
    condition     = azurerm_virtual_machine_extension.monitor_agent["vm-t"].timeouts.create == "18m" && azurerm_virtual_machine_run_command.this["vm-t"].timeouts.create == "19m"
    error_message = "monitor_agent.timeouts and run_command.timeouts should reach the extension and the run command."
  }

  assert {
    condition     = azurerm_managed_disk.data["vm-t|disk-a"].timeouts.create == "20m" && azurerm_virtual_machine_data_disk_attachment.data["vm-t|disk-a"].timeouts.create == "21m"
    error_message = "A data disk's timeouts and attachment_timeouts should reach the disk and its attachment."
  }

  assert {
    condition     = azurerm_monitor_data_collection_rule.vm_insights[0].timeouts.update == "13m"
    error_message = "vm_insights.data_collection_rule_timeouts should reach the rule."
  }

  assert {
    condition     = azurerm_marketplace_agreement.this["resf|rockylinux-x86_64|9-base"].timeouts.create == "11m"
    error_message = "marketplace_agreement_timeouts should reach the agreement."
  }

  assert {
    condition     = azurerm_resource_provider_registration.this["Microsoft.Monitor"].timeouts.create == "90m" && azurerm_resource_provider_feature_registration.this["Microsoft.Compute/EncryptionAtHost"].timeouts.delete == "12m"
    error_message = "The registration timeouts should reach the registrations."
  }
}

run "timeouts_unset_by_default" {
  command = plan

  variables {
    linux_virtual_machines = {
      "vm-t" = {
        size                = "Standard_B2s"
        admin_username      = "azureuser"
        source_image_simple = "Ubuntu2404"
        subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-t/providers/Microsoft.Network/virtualNetworks/vnet-t/subnets/snet"
        admin_ssh_keys      = [{ public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCtbmPhzCR+ZpI/Y4H1IvPEI+tvGT4R5ReLtj5QZVcRXJiRdIbYsb6sjaYu8JcR6vzSHAlJcx0zmcSP4SR7HqtuXbODv+OvVpBCoil9LWbCfOgOQ6XZ3oSFYe8lFllbFLiM7I+ok+s7Cygnu58fil7pDdBFrS7DZRjvT87RrOX0dp2LDNNN7LYFy5nwHvkBv9z36q9RFGcP4e0XDNtU0+LGnolz4oDWkJt/0POaHIxnJJX7ge0r0bReZq/t1XRr/RrhPYk6gkWsSkfbwwxGPA2UdxFRDVn2aMx6Hz8gQfcHRS2kEvKRMIgQfBOmB6OInLCLaUZRWm5YdEBZXwtdREor example" }]
      }
    }
  }

  assert {
    condition     = azurerm_linux_virtual_machine.this["vm-t"].timeouts.create == null && azurerm_network_interface.this["vm-t"].timeouts.create == null
    error_message = "No timeout should be set unless the caller sets one."
  }
}
