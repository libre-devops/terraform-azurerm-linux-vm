# VM Insights: the Azure Monitor agent on every (non-opted-out) VM, the VM Insights data collection
# rule (created here, or an existing one passed in), and the association between them. The agent
# authenticates with the VM's managed identity, which the module enables by default.

# The rule is the fixed VM Insights rule: performance counters to Log Analytics. Its other data
# sources, destinations and stream declarations are not set, since they make it a different rule
# (the Map data needs the Dependency agent, which this module does not install);
# terraform-azurerm-data-collection manages any other rule. The rule has a system-assigned identity
# unless vm_insights.data_collection_rule_identity says otherwise.
resource "azurerm_monitor_data_collection_rule" "vm_insights" {
  count = local.create_dcr ? 1 : 0

  resource_group_name         = local.rg_name
  location                    = var.location
  tags                        = var.tags
  name                        = local.dcr_name
  description                 = coalesce(var.vm_insights.data_collection_rule_description, "VM Insights performance counters, shipped to Log Analytics.")
  kind                        = var.vm_insights.data_collection_rule_kind
  data_collection_endpoint_id = var.vm_insights.data_collection_endpoint_id

  destinations {
    log_analytics {
      workspace_resource_id = var.vm_insights.log_analytics_workspace_id
      name                  = "vminsights-law"
    }
  }

  data_sources {
    performance_counter {
      name                          = "VMInsightsPerfCounters"
      streams                       = ["Microsoft-InsightsMetrics"]
      sampling_frequency_in_seconds = coalesce(var.vm_insights.sampling_frequency_in_seconds, 60)
      counter_specifiers            = ["\\VmInsights\\DetailedMetrics"]
    }
  }

  data_flow {
    streams            = ["Microsoft-InsightsMetrics"]
    destinations       = ["vminsights-law"]
    transform_kql      = var.vm_insights.transform_kql
    output_stream      = var.vm_insights.output_stream
    built_in_transform = var.vm_insights.built_in_transform
  }

  dynamic "identity" {
    for_each = local.dcr_identity == null ? [] : [local.dcr_identity]
    content {
      type         = identity.value.type
      identity_ids = identity.value.identity_ids
    }
  }

  timeouts {
    create = var.vm_insights.data_collection_rule_timeouts.create
    read   = var.vm_insights.data_collection_rule_timeouts.read
    update = var.vm_insights.data_collection_rule_timeouts.update
    delete = var.vm_insights.data_collection_rule_timeouts.delete
  }

  # Replace by creating the new rule first: Azure refuses to delete a rule that still has
  # associations (ExistingAssociationsPreventDelete), so a rename (a data_collection_rule_name
  # change, or the OS-qualified default name arriving on upgrade) must re-point the associations,
  # which update in place, before the old rule is deleted. Verified live.
  lifecycle {
    create_before_destroy = true
  }
}

resource "azurerm_virtual_machine_extension" "monitor_agent" {
  for_each = local.monitored_vms

  name                        = "AzureMonitorLinuxAgent"
  virtual_machine_id          = azurerm_linux_virtual_machine.this[each.key].id
  publisher                   = "Microsoft.Azure.Monitor"
  type                        = "AzureMonitorLinuxAgent"
  type_handler_version        = "1.0"
  auto_upgrade_minor_version  = true
  automatic_upgrade_enabled   = true
  tags                        = var.tags
  settings                    = each.value.monitor_agent.settings
  protected_settings          = each.value.monitor_agent.protected_settings
  failure_suppression_enabled = each.value.monitor_agent.failure_suppression_enabled
  provision_after_extensions  = each.value.monitor_agent.provision_after_extensions

  dynamic "protected_settings_from_key_vault" {
    for_each = each.value.monitor_agent.protected_settings_from_key_vault != null ? [each.value.monitor_agent.protected_settings_from_key_vault] : []
    content {
      secret_url      = protected_settings_from_key_vault.value.secret_url
      source_vault_id = protected_settings_from_key_vault.value.source_vault_id
    }
  }

  timeouts {
    create = each.value.monitor_agent.timeouts.create
    read   = each.value.monitor_agent.timeouts.read
    update = each.value.monitor_agent.timeouts.update
    delete = each.value.monitor_agent.timeouts.delete
  }
}

# An association links a VM to exactly one rule or one endpoint, never both, so the rule and the
# data collection endpoint each get their own association (data_collection_endpoint_id is not set on
# this one, nor data_collection_rule_id on the endpoint's).
resource "azurerm_monitor_data_collection_rule_association" "vm_insights" {
  for_each = local.monitored_vms

  name                    = "dcra-vminsights-${each.key}"
  target_resource_id      = azurerm_linux_virtual_machine.this[each.key].id
  data_collection_rule_id = local.effective_dcr_id
  description             = "VM Insights data collection for ${each.key}."

  timeouts {
    create = each.value.dcr_association_timeouts.create
    read   = each.value.dcr_association_timeouts.read
    update = each.value.dcr_association_timeouts.update
    delete = each.value.dcr_association_timeouts.delete
  }
}

# With vm_insights.data_collection_endpoint_id set (Azure Monitor private link), each monitored VM is
# also associated with the endpoint, which is where its agent fetches its configuration. Azure names
# an endpoint association configurationAccessEndpoint, one per VM.
resource "azurerm_monitor_data_collection_rule_association" "vm_insights_endpoint" {
  for_each = local.endpoint_associated_vms

  name                        = "configurationAccessEndpoint"
  target_resource_id          = azurerm_linux_virtual_machine.this[each.key].id
  data_collection_endpoint_id = var.vm_insights.data_collection_endpoint_id
  description                 = "VM Insights configuration access for ${each.key}."

  timeouts {
    create = each.value.dce_association_timeouts.create
    read   = each.value.dce_association_timeouts.read
    update = each.value.dce_association_timeouts.update
    delete = each.value.dce_association_timeouts.delete
  }
}
