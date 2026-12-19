# One NIC per VM. The public IP is ONLY an input (public IPs live in the public-ip module). The NIC
# follows the VM's edge zone, which Azure requires of a VM's NICs.
resource "azurerm_network_interface" "this" {
  for_each = var.linux_virtual_machines

  resource_group_name = local.rg_name
  location            = var.location
  tags                = merge(var.tags, coalesce(each.value.tags, {}))
  name                = coalesce(each.value.nic_name, "nic-${each.key}")
  edge_zone           = each.value.edge_zone

  accelerated_networking_enabled = each.value.accelerated_networking_enabled
  ip_forwarding_enabled          = each.value.ip_forwarding_enabled
  dns_servers                    = each.value.dns_servers
  internal_dns_name_label        = each.value.internal_dns_name_label
  auxiliary_mode                 = each.value.auxiliary_mode
  auxiliary_sku                  = each.value.auxiliary_sku

  # The primary configuration is always IPv4 (Azure requires it); additional_ip_configurations add
  # secondary IPv4 or IPv6 addresses, in the same subnet as Azure requires of one NIC.
  ip_configuration {
    name                                               = coalesce(each.value.ipconfig_name, "ipconfig-${each.key}")
    primary                                            = true
    subnet_id                                          = each.value.subnet_id
    private_ip_address_version                         = "IPv4"
    private_ip_address_allocation                      = each.value.private_ip_address != null ? "Static" : "Dynamic"
    private_ip_address                                 = each.value.private_ip_address
    public_ip_address_id                               = each.value.public_ip_address_id
    gateway_load_balancer_frontend_ip_configuration_id = each.value.gateway_load_balancer_frontend_ip_configuration_id
  }

  dynamic "ip_configuration" {
    for_each = each.value.additional_ip_configurations
    content {
      name                                               = ip_configuration.value.name
      primary                                            = false
      subnet_id                                          = each.value.subnet_id
      private_ip_address_version                         = ip_configuration.value.private_ip_address_version
      private_ip_address_allocation                      = ip_configuration.value.private_ip_address != null ? "Static" : "Dynamic"
      private_ip_address                                 = ip_configuration.value.private_ip_address
      public_ip_address_id                               = ip_configuration.value.public_ip_address_id
      gateway_load_balancer_frontend_ip_configuration_id = ip_configuration.value.gateway_load_balancer_frontend_ip_configuration_id
    }
  }

  timeouts {
    create = each.value.nic_timeouts.create
    read   = each.value.nic_timeouts.read
    update = each.value.nic_timeouts.update
    delete = each.value.nic_timeouts.delete
  }
}

resource "azurerm_network_interface_application_security_group_association" "this" {
  for_each = local.asg_associations

  network_interface_id          = azurerm_network_interface.this[each.value.vm_key].id
  application_security_group_id = each.value.asg_id

  timeouts {
    create = var.linux_virtual_machines[each.value.vm_key].asg_association_timeouts.create
    read   = var.linux_virtual_machines[each.value.vm_key].asg_association_timeouts.read
    delete = var.linux_virtual_machines[each.value.vm_key].asg_association_timeouts.delete
  }
}

# Marketplace plan acceptance, deduplicated per plan across VMs.
resource "azurerm_marketplace_agreement" "this" {
  for_each = local.marketplace_agreements

  publisher = each.value.publisher
  offer     = each.value.offer
  plan      = each.value.plan

  timeouts {
    create = var.marketplace_agreement_timeouts.create
    read   = var.marketplace_agreement_timeouts.read
    delete = var.marketplace_agreement_timeouts.delete
  }
}

# The VMs. Secure defaults: SSH-only auth, Trusted Launch (secure boot + vTPM; the catalog images are
# all Gen2 and Trusted Launch capable), a system-assigned identity, managed boot diagnostics, and
# platform patch assessment. A VM that attaches an existing OS disk (os_managed_disk_id) keeps the
# disk's own OS profile, so the module leaves the OS profile arguments unset for it, as azurerm
# requires.
resource "azurerm_linux_virtual_machine" "this" {
  for_each = var.linux_virtual_machines

  depends_on = [azurerm_marketplace_agreement.this]

  resource_group_name = local.rg_name
  location            = var.location
  tags                = merge(var.tags, coalesce(each.value.tags, {}))
  name                = each.key

  size                  = each.value.size
  network_interface_ids = [azurerm_network_interface.this[each.key].id]

  admin_username                  = each.value.admin_username
  admin_password                  = each.value.admin_password
  disable_password_authentication = local.attaches_os_disk[each.key] ? null : each.value.disable_password_authentication

  dynamic "admin_ssh_key" {
    for_each = each.value.admin_ssh_keys
    content {
      public_key = admin_ssh_key.value.public_key
      username   = coalesce(admin_ssh_key.value.username, each.value.admin_username)
    }
  }

  source_image_id    = each.value.source_image_id
  os_managed_disk_id = each.value.os_managed_disk_id

  dynamic "source_image_reference" {
    for_each = contains(keys(local.resolved_image_reference), each.key) ? [local.resolved_image_reference[each.key]] : []
    content {
      publisher = source_image_reference.value.publisher
      offer     = source_image_reference.value.offer
      sku       = source_image_reference.value.sku
      version   = source_image_reference.value.version
    }
  }

  dynamic "plan" {
    for_each = local.resolved_plan[each.key] != null ? [local.resolved_plan[each.key]] : []
    content {
      name      = plan.value.name
      product   = plan.value.product
      publisher = plan.value.publisher
    }
  }

  # An attached OS disk keeps its own name and storage type, so both are left unset for it.
  os_disk {
    name                             = local.attaches_os_disk[each.key] ? null : coalesce(each.value.os_disk.name, "osdisk-${each.key}")
    caching                          = each.value.os_disk.caching
    storage_account_type             = local.attaches_os_disk[each.key] ? null : each.value.os_disk.storage_account_type
    disk_size_gb                     = each.value.os_disk.disk_size_gb
    disk_encryption_set_id           = each.value.os_disk.disk_encryption_set_id
    secure_vm_disk_encryption_set_id = each.value.os_disk.secure_vm_disk_encryption_set_id
    security_encryption_type         = each.value.os_disk.security_encryption_type
    write_accelerator_enabled        = each.value.os_disk.write_accelerator_enabled

    dynamic "diff_disk_settings" {
      for_each = each.value.os_disk.diff_disk_settings != null ? [each.value.os_disk.diff_disk_settings] : []
      content {
        option    = diff_disk_settings.value.option
        placement = diff_disk_settings.value.placement
      }
    }
  }

  secure_boot_enabled        = each.value.secure_boot_enabled
  vtpm_enabled               = each.value.vtpm_enabled
  encryption_at_host_enabled = each.value.encryption_at_host_enabled

  # System-assigned unless identity says otherwise; identity = { type = "None" } leaves the block out.
  dynamic "identity" {
    for_each = local.identities[each.key] == null ? [] : [local.identities[each.key]]
    content {
      type         = identity.value.type
      identity_ids = identity.value.identity_ids
    }
  }

  dynamic "boot_diagnostics" {
    for_each = each.value.boot_diagnostics_enabled ? [1] : []
    content {
      storage_account_uri = each.value.boot_diagnostics_storage_account_uri
    }
  }

  patch_mode                                             = local.attaches_os_disk[each.key] ? null : each.value.patch_mode
  patch_assessment_mode                                  = local.attaches_os_disk[each.key] ? null : each.value.patch_assessment_mode
  bypass_platform_safety_checks_on_user_schedule_enabled = local.attaches_os_disk[each.key] ? null : each.value.bypass_platform_safety_checks_on_user_schedule_enabled
  reboot_setting                                         = each.value.reboot_setting
  provision_vm_agent                                     = local.attaches_os_disk[each.key] ? null : each.value.provision_vm_agent
  allow_extension_operations                             = each.value.allow_extension_operations
  extensions_time_budget                                 = each.value.extensions_time_budget

  zone                          = each.value.zone
  availability_set_id           = each.value.availability_set_id
  virtual_machine_scale_set_id  = each.value.virtual_machine_scale_set_id
  proximity_placement_group_id  = each.value.proximity_placement_group_id
  capacity_reservation_group_id = each.value.capacity_reservation_group_id
  dedicated_host_id             = each.value.dedicated_host_id
  dedicated_host_group_id       = each.value.dedicated_host_group_id
  platform_fault_domain         = each.value.platform_fault_domain
  edge_zone                     = each.value.edge_zone

  priority        = each.value.spot != null ? "Spot" : "Regular"
  max_bid_price   = each.value.spot != null ? each.value.spot.max_bid_price : null
  eviction_policy = each.value.spot != null ? each.value.spot.eviction_policy : null

  dynamic "additional_capabilities" {
    for_each = each.value.additional_capabilities != null ? [each.value.additional_capabilities] : []
    content {
      ultra_ssd_enabled   = additional_capabilities.value.ultra_ssd_enabled
      hibernation_enabled = additional_capabilities.value.hibernation_enabled
    }
  }

  license_type         = each.value.license_type
  user_data            = each.value.user_data
  custom_data          = local.effective_custom_data[each.key]
  computer_name        = each.value.computer_name
  disk_controller_type = each.value.disk_controller_type

  dynamic "gallery_application" {
    for_each = each.value.gallery_applications
    content {
      version_id                                  = gallery_application.value.version_id
      automatic_upgrade_enabled                   = gallery_application.value.automatic_upgrade_enabled
      configuration_blob_uri                      = gallery_application.value.configuration_blob_uri
      order                                       = gallery_application.value.order
      tag                                         = gallery_application.value.tag
      treat_failure_as_deployment_failure_enabled = gallery_application.value.treat_failure_as_deployment_failure_enabled
    }
  }

  dynamic "secret" {
    for_each = each.value.secrets
    content {
      key_vault_id = secret.value.key_vault_id
      dynamic "certificate" {
        for_each = secret.value.certificate_urls
        content {
          url = certificate.value
        }
      }
    }
  }

  dynamic "termination_notification" {
    for_each = each.value.termination_notification != null ? [each.value.termination_notification] : []
    content {
      enabled = termination_notification.value.enabled
      timeout = termination_notification.value.timeout
    }
  }

  dynamic "os_image_notification" {
    for_each = each.value.os_image_notification_timeout != null ? [1] : []
    content {
      timeout = each.value.os_image_notification_timeout
    }
  }

  timeouts {
    create = each.value.timeouts.create
    read   = each.value.timeouts.read
    update = each.value.timeouts.update
    delete = each.value.timeouts.delete
  }

  lifecycle {
    precondition {
      condition     = each.value.source_image_simple == null || contains(keys(local.image_catalog), coalesce(each.value.source_image_simple, "-"))
      error_message = "VM \"${each.key}\": source_image_simple must be one of the catalog keys: ${join(", ", sort(keys(local.image_catalog)))}."
    }
    precondition {
      condition     = local.vm_insights_enabled && each.value.monitor_agent_enabled ? local.identities[each.key] != null : true
      error_message = "VM \"${each.key}\": vm_insights needs a managed identity on the VM (the default SystemAssigned identity satisfies this); set monitor_agent_enabled = false to exclude an identity-less VM."
    }
  }
}

# Data disks, one managed disk plus attachment per (vm, disk). LUNs auto-assign by declaration order
# unless set explicitly. Each disk follows its VM's zone and edge zone. Secure defaults: no public
# network access and a DenyAll network access policy, so nobody can export or import the disk over the
# network unless the caller opts in (Azure's own default is AllowAll, from anywhere).
resource "azurerm_managed_disk" "data" {
  for_each = local.data_disks

  resource_group_name = local.rg_name
  location            = var.location
  tags                = merge(var.tags, coalesce(var.linux_virtual_machines[each.value.vm_key].tags, {}))
  name                = each.value.name
  zone                = var.linux_virtual_machines[each.value.vm_key].zone
  edge_zone           = var.linux_virtual_machines[each.value.vm_key].edge_zone

  storage_account_type              = each.value.disk.storage_account_type
  create_option                     = each.value.disk.create_option
  disk_size_gb                      = each.value.disk.disk_size_gb
  source_resource_id                = each.value.disk.source_resource_id
  source_uri                        = each.value.disk.source_uri
  storage_account_id                = each.value.disk.storage_account_id
  image_reference_id                = each.value.disk.image_reference_id
  gallery_image_reference_id        = each.value.disk.gallery_image_reference_id
  upload_size_bytes                 = each.value.disk.upload_size_bytes
  os_type                           = each.value.disk.os_type
  hyper_v_generation                = each.value.disk.hyper_v_generation
  tier                              = each.value.disk.tier
  logical_sector_size               = each.value.disk.logical_sector_size
  max_shares                        = each.value.disk.max_shares
  disk_iops_read_write              = each.value.disk.disk_iops_read_write
  disk_mbps_read_write              = each.value.disk.disk_mbps_read_write
  disk_iops_read_only               = each.value.disk.disk_iops_read_only
  disk_mbps_read_only               = each.value.disk.disk_mbps_read_only
  on_demand_bursting_enabled        = each.value.disk.on_demand_bursting_enabled
  optimized_frequent_attach_enabled = each.value.disk.optimized_frequent_attach_enabled
  performance_plus_enabled          = each.value.disk.performance_plus_enabled
  trusted_launch_enabled            = each.value.disk.trusted_launch_enabled
  security_type                     = each.value.disk.security_type
  disk_encryption_set_id            = each.value.disk.disk_encryption_set_id
  secure_vm_disk_encryption_set_id  = each.value.disk.secure_vm_disk_encryption_set_id

  public_network_access_enabled = each.value.disk.public_network_access_enabled
  network_access_policy         = each.value.disk.network_access_policy
  disk_access_id                = each.value.disk.disk_access_id

  dynamic "encryption_settings" {
    for_each = each.value.disk.encryption_settings != null ? [each.value.disk.encryption_settings] : []
    content {
      disk_encryption_key {
        secret_url      = encryption_settings.value.disk_encryption_key.secret_url
        source_vault_id = encryption_settings.value.disk_encryption_key.source_vault_id
      }

      dynamic "key_encryption_key" {
        for_each = encryption_settings.value.key_encryption_key != null ? [encryption_settings.value.key_encryption_key] : []
        content {
          key_url         = key_encryption_key.value.key_url
          source_vault_id = key_encryption_key.value.source_vault_id
        }
      }
    }
  }

  timeouts {
    create = each.value.disk.timeouts.create
    read   = each.value.disk.timeouts.read
    update = each.value.disk.timeouts.update
    delete = each.value.disk.timeouts.delete
  }
}

resource "azurerm_virtual_machine_data_disk_attachment" "data" {
  for_each = local.data_disks

  managed_disk_id           = azurerm_managed_disk.data[each.key].id
  virtual_machine_id        = azurerm_linux_virtual_machine.this[each.value.vm_key].id
  lun                       = coalesce(each.value.disk.lun, each.value.auto_lun)
  caching                   = each.value.disk.caching
  create_option             = each.value.disk.attachment_create_option
  write_accelerator_enabled = each.value.disk.write_accelerator_enabled

  timeouts {
    create = each.value.disk.attachment_timeouts.create
    read   = each.value.disk.attachment_timeouts.read
    update = each.value.disk.attachment_timeouts.update
    delete = each.value.disk.attachment_timeouts.delete
  }
}

# Modern run commands (one optional command per VM), executed once the VM exists. Serialized after
# the monitor agent: concurrent VM operations preempt each other (OperationPreempted), so the run
# command must not race the extension install.
resource "azurerm_virtual_machine_run_command" "this" {
  for_each = local.run_commands

  depends_on = [azurerm_virtual_machine_extension.monitor_agent]

  location           = var.location
  tags               = var.tags
  name               = coalesce(each.value.name, "run-cmd-${each.key}")
  virtual_machine_id = azurerm_linux_virtual_machine.this[each.key].id

  run_as_user     = each.value.run_as_user
  run_as_password = each.value.run_as_password
  output_blob_uri = each.value.output_blob_uri
  error_blob_uri  = each.value.error_blob_uri

  source {
    script     = each.value.script
    script_uri = each.value.script_uri
    command_id = each.value.command_id

    dynamic "script_uri_managed_identity" {
      for_each = each.value.script_uri_managed_identity != null ? [each.value.script_uri_managed_identity] : []
      content {
        client_id = script_uri_managed_identity.value.client_id
        object_id = script_uri_managed_identity.value.object_id
      }
    }
  }

  dynamic "output_blob_managed_identity" {
    for_each = each.value.output_blob_managed_identity != null ? [each.value.output_blob_managed_identity] : []
    content {
      client_id = output_blob_managed_identity.value.client_id
      object_id = output_blob_managed_identity.value.object_id
    }
  }

  dynamic "error_blob_managed_identity" {
    for_each = each.value.error_blob_managed_identity != null ? [each.value.error_blob_managed_identity] : []
    content {
      client_id = error_blob_managed_identity.value.client_id
      object_id = error_blob_managed_identity.value.object_id
    }
  }

  dynamic "parameter" {
    for_each = each.value.parameters
    content {
      name  = parameter.value.name
      value = parameter.value.value
    }
  }

  dynamic "protected_parameter" {
    for_each = each.value.protected_parameters
    content {
      name  = protected_parameter.value.name
      value = protected_parameter.value.value
    }
  }

  timeouts {
    create = each.value.timeouts.create
    read   = each.value.timeouts.read
    update = each.value.timeouts.update
    delete = each.value.timeouts.delete
  }
}
