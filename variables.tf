variable "linux_virtual_machines" {
  description = <<DESC
The Linux VMs to create, keyed by VM name. Each VM gets its own NIC (subnet_id is where it lives;
public_ip_address_id is ONLY an input, public IPs live in the public-ip module).

SECURE DEFAULTS: SSH-only authentication (disable_password_authentication = true, so admin_ssh_keys
is required unless you explicitly enable passwords), Trusted Launch (secure_boot_enabled and
vtpm_enabled true; the image catalog entries are all Gen2 and Trusted Launch capable), a
system-assigned managed identity, managed boot diagnostics, platform patch assessment, and data
disks with no public network access and a DenyAll network access policy.

IMAGE SELECTION, exactly one of:
- source_image_simple: a friendly catalog key (Ubuntu2204, Ubuntu2404, Debian12, RHEL9, Sles15,
  AlmaLinux9, Rocky9; see the image_catalog_keys output), verified Gen2/Trusted Launch marketplace references.
  Rocky carries its marketplace plan automatically (accept with accept_marketplace_agreement).
- source_image_reference: { publisher, offer, sku, version (default latest) } for anything else.
- source_image_id: a custom or gallery image id.
- os_managed_disk_id: an existing managed disk to attach as the OS disk. The VM then keeps the
  disk's own OS profile, which azurerm cannot manage: admin_username, admin_password,
  admin_ssh_keys, computer_name, custom_data / cloud_init, secrets, gallery_applications,
  reboot_setting, os_disk.name and os_disk.diff_disk_settings must be left unset, and the module
  leaves patch_mode, patch_assessment_mode, provision_vm_agent, disable_password_authentication,
  the bypass flag and os_disk.storage_account_type unset for it.
Marketplace plan images: set plan { name, product, publisher } and optionally
accept_marketplace_agreement = true to create the azurerm_marketplace_agreement.

NETWORKING per VM: subnet_id (required), private_ip_address (static when set), public_ip_address_id,
gateway_load_balancer_frontend_ip_configuration_id, accelerated_networking_enabled (default false;
not every size supports it), ip_forwarding_enabled, dns_servers, internal_dns_name_label,
auxiliary_mode and auxiliary_sku (set both, for network virtual appliances),
additional_ip_configurations (secondary IPv4 or IPv6 addresses in the same subnet: name, optional
private_ip_address, private_ip_address_version, public_ip_address_id,
gateway_load_balancer_frontend_ip_configuration_id), application_security_group_ids (associations
only; ASGs live with the network modules), nic_name / ipconfig_name overrides. The NIC follows the
VM's edge_zone.

DISKS: os_disk (caching ReadWrite, StandardSSD_LRS by default, plus size, encryption set, security
encryption, write accelerator, diff_disk_settings { option, placement }) and data_disks keyed by
name (disk_size_gb required unless the source sets it; lun auto-assigned by declaration order unless
set; storage_account_type, caching, create_option and its sources, performance settings, sharing,
bursting, encryption set and Azure Disk Encryption settings, write_accelerator_enabled and
attachment_create_option for the attachment; zone and edge zone follow the VM). Each data disk
defaults to public_network_access_enabled = false and network_access_policy = "DenyAll" (Azure's
own default is AllowAll from anywhere), which also stops SAS export and upload: set AllowPrivate
with disk_access_id for private endpoints, or AllowAll with public access for an Upload disk.

EVERYTHING ELSE: zone, availability_set_id, virtual_machine_scale_set_id, proximity_placement_group_id,
capacity_reservation_group_id, dedicated_host_id / dedicated_host_group_id, platform_fault_domain,
edge_zone; spot { max_bid_price, eviction_policy }; additional_capabilities (ultra SSD, hibernation);
encryption_at_host_enabled (subscription feature-gated; see resource_provider_feature_registrations
for the often-forgotten registration); identity (unset means SystemAssigned; { type = "None" } means
no identity; UserAssigned or "SystemAssigned, UserAssigned" take identity_ids); patching
(patch_mode default ImageDefault, patch_assessment_mode default AutomaticByPlatform, reboot_setting,
bypass flag); license_type; user_data / custom_data; computer_name (defaults from the VM name);
disk_controller_type; extensions_time_budget; gallery_applications; secrets (key vault certificates);
termination_notification; os_image_notification; boot_diagnostics_storage_account_uri (unset =
managed storage); run_command { script | script_uri | command_id, script_uri_managed_identity,
parameters, protected_parameters, run_as_user, run_as_password, output_blob_uri, error_blob_uri and
their managed identities }; cloud_init (plain cloud-init YAML, base64-encoded for you; mutually
exclusive with custom_data, which passes through pre-encoded); monitor_agent_enabled (default true,
only relevant when vm_insights is set); monitor_agent { settings, protected_settings or
protected_settings_from_key_vault, failure_suppression_enabled, provision_after_extensions } for the
Azure Monitor agent extension (a VM whose agent should use a user-assigned identity names it in
settings: {"authentication":{"managedIdentity":{"identifier-name":"mi_res_id","identifier-value":"<identity id>"}}});
and per-VM tags.

TIMEOUTS, each an object of optional create, read, update and delete (the associations and
attachments take the keys their resource supports), unset by default so the provider's defaults
apply: timeouts (the VM), nic_timeouts, asg_association_timeouts, dcr_association_timeouts,
dce_association_timeouts, monitor_agent.timeouts, run_command.timeouts, and per data disk timeouts
(the disk) and attachment_timeouts.

PROVIDER DISCLAIMERS worth knowing: the OS disk is deleted with the VM by default (configurable via
the provider features block); all arguments including admin credentials are stored in the raw state
as plain text (protect the state); unmanaged disks are not supported by
azurerm_linux_virtual_machine; and public_ip_address outputs may be unpopulated for Dynamic public
IPs.
DESC

  type = map(object({
    size           = string
    admin_username = optional(string)

    admin_ssh_keys = optional(list(object({
      public_key = string
      username   = optional(string)
    })), [])
    admin_password                  = optional(string)
    disable_password_authentication = optional(bool, true)

    source_image_simple = optional(string)
    source_image_reference = optional(object({
      publisher = string
      offer     = string
      sku       = string
      version   = optional(string, "latest")
    }))
    source_image_id    = optional(string)
    os_managed_disk_id = optional(string)
    plan = optional(object({
      name      = string
      product   = string
      publisher = string
    }))
    accept_marketplace_agreement = optional(bool, false)

    subnet_id                                          = string
    private_ip_address                                 = optional(string)
    public_ip_address_id                               = optional(string)
    gateway_load_balancer_frontend_ip_configuration_id = optional(string)
    accelerated_networking_enabled                     = optional(bool, false)
    ip_forwarding_enabled                              = optional(bool, false)
    dns_servers                                        = optional(list(string))
    internal_dns_name_label                            = optional(string)
    auxiliary_mode                                     = optional(string)
    auxiliary_sku                                      = optional(string)
    additional_ip_configurations = optional(list(object({
      name                                               = string
      private_ip_address                                 = optional(string)
      private_ip_address_version                         = optional(string, "IPv4")
      public_ip_address_id                               = optional(string)
      gateway_load_balancer_frontend_ip_configuration_id = optional(string)
    })), [])
    application_security_group_ids = optional(list(string), [])
    nic_name                       = optional(string)
    ipconfig_name                  = optional(string)

    os_disk = optional(object({
      name                             = optional(string)
      caching                          = optional(string, "ReadWrite")
      storage_account_type             = optional(string, "StandardSSD_LRS")
      disk_size_gb                     = optional(number)
      disk_encryption_set_id           = optional(string)
      secure_vm_disk_encryption_set_id = optional(string)
      security_encryption_type         = optional(string)
      write_accelerator_enabled        = optional(bool, false)
      diff_disk_settings = optional(object({
        option    = string
        placement = optional(string)
      }))
    }), {})

    data_disks = optional(map(object({
      disk_size_gb                      = optional(number)
      lun                               = optional(number)
      storage_account_type              = optional(string, "StandardSSD_LRS")
      caching                           = optional(string, "ReadWrite")
      create_option                     = optional(string, "Empty")
      source_resource_id                = optional(string)
      source_uri                        = optional(string)
      storage_account_id                = optional(string)
      image_reference_id                = optional(string)
      gallery_image_reference_id        = optional(string)
      upload_size_bytes                 = optional(number)
      os_type                           = optional(string)
      hyper_v_generation                = optional(string)
      tier                              = optional(string)
      logical_sector_size               = optional(number)
      max_shares                        = optional(number)
      disk_iops_read_write              = optional(number)
      disk_mbps_read_write              = optional(number)
      disk_iops_read_only               = optional(number)
      disk_mbps_read_only               = optional(number)
      on_demand_bursting_enabled        = optional(bool)
      optimized_frequent_attach_enabled = optional(bool)
      performance_plus_enabled          = optional(bool)
      trusted_launch_enabled            = optional(bool)
      security_type                     = optional(string)
      disk_encryption_set_id            = optional(string)
      secure_vm_disk_encryption_set_id  = optional(string)
      public_network_access_enabled     = optional(bool, false)
      network_access_policy             = optional(string, "DenyAll")
      disk_access_id                    = optional(string)
      encryption_settings = optional(object({
        disk_encryption_key = object({
          secret_url      = string
          source_vault_id = string
        })
        key_encryption_key = optional(object({
          key_url         = string
          source_vault_id = string
        }))
      }))
      write_accelerator_enabled = optional(bool, false)
      attachment_create_option  = optional(string)
      timeouts = optional(object({
        create = optional(string)
        read   = optional(string)
        update = optional(string)
        delete = optional(string)
      }), {})
      attachment_timeouts = optional(object({
        create = optional(string)
        read   = optional(string)
        update = optional(string)
        delete = optional(string)
      }), {})
    })), {})

    secure_boot_enabled        = optional(bool, true)
    vtpm_enabled               = optional(bool, true)
    encryption_at_host_enabled = optional(bool)

    # Identity. Unset means SystemAssigned; type "None" means no identity.
    identity = optional(object({
      type         = string
      identity_ids = optional(list(string))
    }))

    boot_diagnostics_enabled             = optional(bool, true)
    boot_diagnostics_storage_account_uri = optional(string)

    patch_mode                                             = optional(string, "ImageDefault")
    patch_assessment_mode                                  = optional(string, "AutomaticByPlatform")
    bypass_platform_safety_checks_on_user_schedule_enabled = optional(bool, false)
    reboot_setting                                         = optional(string)
    provision_vm_agent                                     = optional(bool, true)
    allow_extension_operations                             = optional(bool, true)
    extensions_time_budget                                 = optional(string)

    zone                          = optional(string)
    availability_set_id           = optional(string)
    virtual_machine_scale_set_id  = optional(string)
    proximity_placement_group_id  = optional(string)
    capacity_reservation_group_id = optional(string)
    dedicated_host_id             = optional(string)
    dedicated_host_group_id       = optional(string)
    platform_fault_domain         = optional(number)
    edge_zone                     = optional(string)

    spot = optional(object({
      max_bid_price   = optional(number, -1)
      eviction_policy = optional(string, "Deallocate")
    }))

    additional_capabilities = optional(object({
      ultra_ssd_enabled   = optional(bool, false)
      hibernation_enabled = optional(bool, false)
    }))

    license_type         = optional(string)
    user_data            = optional(string)
    custom_data          = optional(string)
    cloud_init           = optional(string)
    computer_name        = optional(string)
    disk_controller_type = optional(string)

    gallery_applications = optional(list(object({
      version_id                                  = string
      automatic_upgrade_enabled                   = optional(bool)
      configuration_blob_uri                      = optional(string)
      order                                       = optional(number)
      tag                                         = optional(string)
      treat_failure_as_deployment_failure_enabled = optional(bool)
    })), [])

    secrets = optional(list(object({
      key_vault_id     = string
      certificate_urls = list(string)
    })), [])

    termination_notification = optional(object({
      enabled = bool
      timeout = optional(string)
    }))
    os_image_notification_timeout = optional(string)

    run_command = optional(object({
      name            = optional(string)
      script          = optional(string)
      script_uri      = optional(string)
      command_id      = optional(string)
      run_as_user     = optional(string)
      run_as_password = optional(string)
      output_blob_uri = optional(string)
      error_blob_uri  = optional(string)
      script_uri_managed_identity = optional(object({
        client_id = optional(string)
        object_id = optional(string)
      }))
      output_blob_managed_identity = optional(object({
        client_id = optional(string)
        object_id = optional(string)
      }))
      error_blob_managed_identity = optional(object({
        client_id = optional(string)
        object_id = optional(string)
      }))
      parameters = optional(list(object({
        name  = string
        value = string
      })), [])
      protected_parameters = optional(list(object({
        name  = string
        value = string
      })), [])
      timeouts = optional(object({
        create = optional(string)
        read   = optional(string)
        update = optional(string)
        delete = optional(string)
      }), {})
    }))

    monitor_agent_enabled = optional(bool, true)
    monitor_agent = optional(object({
      settings           = optional(string)
      protected_settings = optional(string)
      protected_settings_from_key_vault = optional(object({
        secret_url      = string
        source_vault_id = string
      }))
      failure_suppression_enabled = optional(bool)
      provision_after_extensions  = optional(list(string))
      timeouts = optional(object({
        create = optional(string)
        read   = optional(string)
        update = optional(string)
        delete = optional(string)
      }), {})
    }), {})

    timeouts = optional(object({
      create = optional(string)
      read   = optional(string)
      update = optional(string)
      delete = optional(string)
    }), {})
    nic_timeouts = optional(object({
      create = optional(string)
      read   = optional(string)
      update = optional(string)
      delete = optional(string)
    }), {})
    asg_association_timeouts = optional(object({
      create = optional(string)
      read   = optional(string)
      delete = optional(string)
    }), {})
    dcr_association_timeouts = optional(object({
      create = optional(string)
      read   = optional(string)
      update = optional(string)
      delete = optional(string)
    }), {})
    dce_association_timeouts = optional(object({
      create = optional(string)
      read   = optional(string)
      update = optional(string)
      delete = optional(string)
    }), {})

    tags = optional(map(string))
  }))
  default = {}

  validation {
    condition = alltrue([
      for v in values(var.linux_virtual_machines) :
      length([for s in [v.source_image_simple, v.source_image_reference, v.source_image_id, v.os_managed_disk_id] : s if s != null]) == 1
    ])
    error_message = "Each VM must set exactly one of source_image_simple, source_image_reference, source_image_id, or os_managed_disk_id."
  }

  validation {
    condition     = alltrue([for v in values(var.linux_virtual_machines) : (v.admin_username != null) != (v.os_managed_disk_id != null)])
    error_message = "Each VM must set admin_username, unless it attaches an existing OS disk with os_managed_disk_id, which keeps the disk's own accounts and takes no admin_username."
  }

  validation {
    condition = alltrue([
      for v in values(var.linux_virtual_machines) : v.os_managed_disk_id == null || (
        v.admin_password == null && length(v.admin_ssh_keys) == 0 && v.computer_name == null &&
        v.custom_data == null && v.cloud_init == null && v.reboot_setting == null && length(v.secrets) == 0 &&
        length(v.gallery_applications) == 0 && v.os_disk.name == null && v.os_disk.diff_disk_settings == null &&
        !v.bypass_platform_safety_checks_on_user_schedule_enabled
      )
    ])
    error_message = "A VM that attaches an existing OS disk (os_managed_disk_id) keeps the disk's OS profile, which azurerm cannot manage: leave admin_password, admin_ssh_keys, computer_name, custom_data, cloud_init, reboot_setting, secrets, gallery_applications, os_disk.name, os_disk.diff_disk_settings and bypass_platform_safety_checks_on_user_schedule_enabled unset."
  }

  validation {
    condition     = alltrue([for v in values(var.linux_virtual_machines) : v.os_managed_disk_id != null || !v.disable_password_authentication || length(v.admin_ssh_keys) > 0])
    error_message = "SSH-only VMs (the default) need at least one admin_ssh_keys entry; alternatively set disable_password_authentication = false with an admin_password."
  }

  validation {
    condition     = alltrue([for v in values(var.linux_virtual_machines) : v.os_managed_disk_id != null || v.disable_password_authentication || v.admin_password != null])
    error_message = "VMs with password authentication enabled must set admin_password."
  }

  validation {
    condition     = alltrue([for v in values(var.linux_virtual_machines) : contains(["None", "ReadOnly", "ReadWrite"], v.os_disk.caching)])
    error_message = "os_disk.caching must be None, ReadOnly, or ReadWrite."
  }

  validation {
    condition = alltrue([
      for v in values(var.linux_virtual_machines) : v.os_disk.diff_disk_settings == null || (
        try(v.os_disk.diff_disk_settings.option, null) == "Local" &&
        contains(["CacheDisk", "NvmeDisk", "ResourceDisk", "-"], coalesce(try(v.os_disk.diff_disk_settings.placement, null), "-"))
      )
    ])
    error_message = "os_disk.diff_disk_settings.option must be Local, and placement CacheDisk, NvmeDisk or ResourceDisk (or unset, which azurerm treats as CacheDisk)."
  }

  validation {
    condition     = alltrue(flatten([for v in values(var.linux_virtual_machines) : [for d in values(v.data_disks) : d.create_option != "Empty" || d.disk_size_gb != null]]))
    error_message = "data_disks[*].disk_size_gb is required for an empty disk (create_option Empty, the default); a disk copied, imported, uploaded, restored or created from an image may leave it unset."
  }

  validation {
    condition     = alltrue(flatten([for v in values(var.linux_virtual_machines) : [for d in values(v.data_disks) : contains(["None", "ReadOnly", "ReadWrite"], d.caching)]]))
    error_message = "data_disks[*].caching must be None, ReadOnly, or ReadWrite."
  }

  validation {
    condition     = alltrue(flatten([for v in values(var.linux_virtual_machines) : [for d in values(v.data_disks) : d.attachment_create_option == null || contains(["Attach", "Empty"], coalesce(d.attachment_create_option, "-"))]]))
    error_message = "data_disks[*].attachment_create_option must be Attach or Empty (or unset, which azurerm treats as Attach)."
  }

  validation {
    condition     = alltrue(flatten([for v in values(var.linux_virtual_machines) : [for d in values(v.data_disks) : contains(["AllowAll", "AllowPrivate", "DenyAll"], d.network_access_policy)]]))
    error_message = "data_disks[*].network_access_policy must be AllowAll, AllowPrivate, or DenyAll."
  }

  validation {
    condition     = alltrue(flatten([for v in values(var.linux_virtual_machines) : [for d in values(v.data_disks) : (d.network_access_policy == "AllowPrivate") == (d.disk_access_id != null)]]))
    error_message = "data_disks[*].disk_access_id is used exactly when network_access_policy is AllowPrivate: set both (private endpoints through a disk access resource), or neither."
  }

  validation {
    condition = alltrue([
      for v in values(var.linux_virtual_machines) : (v.auxiliary_mode == null) == (v.auxiliary_sku == null) && (
        v.auxiliary_mode == null || (
          contains(["AcceleratedConnections", "Floating", "MaxConnections"], coalesce(v.auxiliary_mode, "-")) &&
          contains(["A1", "A2", "A4", "A8"], coalesce(v.auxiliary_sku, "-"))
        )
      )
    ])
    error_message = "auxiliary_mode and auxiliary_sku go together: auxiliary_mode AcceleratedConnections, Floating or MaxConnections, with auxiliary_sku A1, A2, A4 or A8."
  }

  validation {
    condition     = alltrue(flatten([for v in values(var.linux_virtual_machines) : [for c in v.additional_ip_configurations : contains(["IPv4", "IPv6"], c.private_ip_address_version)]]))
    error_message = "additional_ip_configurations[*].private_ip_address_version must be IPv4 or IPv6."
  }

  validation {
    condition = alltrue([
      for v in values(var.linux_virtual_machines) :
      v.identity == null || contains(["None", "SystemAssigned", "UserAssigned", "SystemAssigned, UserAssigned"], try(v.identity.type, ""))
    ])
    error_message = "identity.type must be None, SystemAssigned, UserAssigned or \"SystemAssigned, UserAssigned\" (leave identity unset for SystemAssigned)."
  }

  validation {
    condition = alltrue([
      for v in values(var.linux_virtual_machines) : v.identity == null ? true : (
        strcontains(try(v.identity.type, ""), "UserAssigned") ? length(coalesce(try(v.identity.identity_ids, null), [])) > 0 : length(coalesce(try(v.identity.identity_ids, null), [])) == 0
      )
    ])
    error_message = "identity_ids is required for a UserAssigned identity type and not allowed for None or SystemAssigned."
  }

  validation {
    condition     = alltrue([for v in values(var.linux_virtual_machines) : !(v.cloud_init != null && v.custom_data != null)])
    error_message = "cloud_init and custom_data are mutually exclusive (cloud_init is base64-encoded for you; custom_data passes through)."
  }

  validation {
    condition = alltrue(flatten([
      for v in values(var.linux_virtual_machines) : [
        for r in [v.run_command] : length([for s in [r.script, r.script_uri, r.command_id] : s if s != null]) == 1 if r != null
      ]
    ]))
    error_message = "run_command must set exactly one of script, script_uri, or command_id."
  }

  validation {
    condition     = alltrue([for v in values(var.linux_virtual_machines) : !(v.monitor_agent.protected_settings != null && v.monitor_agent.protected_settings_from_key_vault != null)])
    error_message = "monitor_agent.protected_settings and protected_settings_from_key_vault are mutually exclusive."
  }
}

variable "location" {
  description = "Azure region for the VMs."
  type        = string
}

variable "marketplace_agreement_timeouts" {
  description = "Timeouts for the marketplace agreements the module accepts (create, read, delete; for example \"30m\"). Each key left unset uses the provider's default."
  type = object({
    create = optional(string)
    read   = optional(string)
    delete = optional(string)
  })
  default  = {}
  nullable = false
}

variable "resource_group_id" {
  description = "Resource id of the resource group to create the VMs in. The name is parsed from it (pass the rg module's ids output)."
  type        = string

  validation {
    condition     = try(provider::azurerm::parse_resource_id(var.resource_group_id).resource_type, "") == "resourceGroups"
    error_message = "resource_group_id must be a resource group id of the form /subscriptions/<sub>/resourceGroups/<name>."
  }
}

variable "tags" {
  description = "Tags applied to every resource this module creates (merged with any per-VM tags)."
  type        = map(string)
  default     = {}
}

variable "vm_insights" {
  description = <<DESC
Opt-in VM Insights for every VM in this call: the module installs the Azure Monitor agent (each VM's
system-assigned identity is what the agent authenticates with, which the module enables by default),
creates the VM Insights data collection rule pointed at log_analytics_workspace_id (or associates an
existing one passed as data_collection_rule_id), and associates every VM with it. null (the default)
creates nothing.

The created rule is named dcr-vminsights-linux-<resource group> unless data_collection_rule_name
says otherwise, so a windows-vm and a linux-vm call in one resource group each get their own. Two
calls of the same OS in one resource group need distinct names, or better, one shared rule: the VM
Insights rule is OS-agnostic, so pass one call's data_collection_rule_id output to the others.

data_collection_endpoint_id (Azure Monitor private link) sets the created rule's endpoint and also
associates every monitored VM with the endpoint (Azure's configurationAccessEndpoint association),
whether the rule is created or passed in.

These shape the rule the module creates, so they need log_analytics_workspace_id:
data_collection_rule_name, data_collection_rule_description (default "VM Insights performance
counters, shipped to Log Analytics."), data_collection_rule_kind (Linux or Windows; unset by default,
which keeps the rule OS-agnostic and shareable), sampling_frequency_in_seconds (1 to 1800, default
60), and the data flow's transform_kql, output_stream and built_in_transform (an ingestion-time
transformation, for example to drop counters you do not need). data_collection_rule_timeouts sets
the rule's timeouts; each key left unset uses the provider's default. data_collection_rule_identity
is the rule's managed identity: unset means SystemAssigned, { type = "None" } means no identity, and
UserAssigned takes identity_ids. azurerm takes one identity type on a data collection rule, so
"SystemAssigned, UserAssigned" is refused.

The rule is the fixed VM Insights rule: for other data sources or destinations (syslog, event logs,
custom logs, storage, event hubs, Azure Monitor workspaces), use the data-collection module.
DESC

  type = object({
    log_analytics_workspace_id       = optional(string)
    data_collection_rule_id          = optional(string)
    data_collection_rule_name        = optional(string)
    data_collection_rule_description = optional(string)
    data_collection_rule_kind        = optional(string)
    data_collection_endpoint_id      = optional(string)
    sampling_frequency_in_seconds    = optional(number)
    transform_kql                    = optional(string)
    output_stream                    = optional(string)
    built_in_transform               = optional(string)

    # The created rule's identity. Unset means SystemAssigned; type "None" means no identity.
    data_collection_rule_identity = optional(object({
      type         = string
      identity_ids = optional(list(string))
    }))

    data_collection_rule_timeouts = optional(object({
      create = optional(string)
      read   = optional(string)
      update = optional(string)
      delete = optional(string)
    }), {})
  })
  default = null

  validation {
    condition     = var.vm_insights == null || length([for v in [try(var.vm_insights.log_analytics_workspace_id, null), try(var.vm_insights.data_collection_rule_id, null)] : v if v != null]) == 1
    error_message = "vm_insights must set exactly one of log_analytics_workspace_id (the module creates the VM Insights DCR) or data_collection_rule_id (an existing DCR)."
  }

  validation {
    condition = var.vm_insights == null || try(var.vm_insights.log_analytics_workspace_id, null) != null || alltrue([
      for v in [
        try(var.vm_insights.data_collection_rule_name, null),
        try(var.vm_insights.data_collection_rule_description, null),
        try(var.vm_insights.data_collection_rule_kind, null),
        try(var.vm_insights.sampling_frequency_in_seconds, null),
        try(var.vm_insights.transform_kql, null),
        try(var.vm_insights.output_stream, null),
        try(var.vm_insights.built_in_transform, null),
        try(var.vm_insights.data_collection_rule_identity, null),
      ] : v == null
    ])
    error_message = "vm_insights.data_collection_rule_name, data_collection_rule_description, data_collection_rule_kind, sampling_frequency_in_seconds, transform_kql, output_stream, built_in_transform and data_collection_rule_identity shape the DCR the module creates, so they need log_analytics_workspace_id (an existing data_collection_rule_id is used as-is)."
  }

  validation {
    condition = (
      try(var.vm_insights.data_collection_rule_identity, null) == null ||
      contains(["None", "SystemAssigned", "UserAssigned"], try(var.vm_insights.data_collection_rule_identity.type, ""))
    )
    error_message = "vm_insights.data_collection_rule_identity.type must be None, SystemAssigned or UserAssigned (leave it unset for SystemAssigned). azurerm takes one identity type on a data collection rule, not both."
  }

  validation {
    condition = try(var.vm_insights.data_collection_rule_identity, null) == null ? true : (
      strcontains(try(var.vm_insights.data_collection_rule_identity.type, ""), "UserAssigned") ? length(coalesce(try(var.vm_insights.data_collection_rule_identity.identity_ids, null), [])) > 0 : length(coalesce(try(var.vm_insights.data_collection_rule_identity.identity_ids, null), [])) == 0
    )
    error_message = "vm_insights.data_collection_rule_identity.identity_ids is required for a UserAssigned identity type and not allowed for None or SystemAssigned."
  }

  validation {
    condition     = try(var.vm_insights.data_collection_rule_kind, null) == null || contains(["Linux", "Windows"], coalesce(try(var.vm_insights.data_collection_rule_kind, null), "-"))
    error_message = "vm_insights.data_collection_rule_kind must be Linux or Windows (or unset for an OS-agnostic rule): azurerm's other kinds (AgentDirectToStore, WorkspaceTransforms, Direct) do not take the VM Insights performance counters."
  }

  validation {
    condition     = try(var.vm_insights.sampling_frequency_in_seconds, null) == null || (coalesce(try(var.vm_insights.sampling_frequency_in_seconds, null), 0) >= 1 && coalesce(try(var.vm_insights.sampling_frequency_in_seconds, null), 0) <= 1800)
    error_message = "vm_insights.sampling_frequency_in_seconds must be between 1 and 1800."
  }
}
