<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Terraform Azure Linux VM

Hardened Linux VMs by default: SSH-only, Trusted Launch, managed identity, a verified image catalog,
and VM Insights wired in one attribute.

[![CI](https://github.com/libre-devops/terraform-azurerm-linux-vm/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-azurerm-linux-vm/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-azurerm-linux-vm?sort=semver&label=release)](https://github.com/libre-devops/terraform-azurerm-linux-vm/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-azurerm-linux-vm)](./LICENSE)

---

## Overview

VMs keyed by name, each with its own NIC, built so the SECURE shape is the ZERO-CONFIG shape:

- **SSH-only authentication** (passwords are an explicit, plan-visible opt-in).
- **Trusted Launch** (secure boot + vTPM) on by default.
- **A system-assigned managed identity** on every VM (what the monitor agent and RBAC grants use),
  and on the VM Insights data collection rule the module creates.
- **Managed boot diagnostics** and **platform patch assessment** on by default.
- **Data disks closed to the network**: no public network access and a `DenyAll` network access
  policy, where Azure's own default is `AllowAll` from anywhere. Opening a disk is plan-visible.
- **Public IPs are inputs only** (they live in the public-ip module), and attaching one is
  plan-visible; the intended door is the bastion module's free Developer SKU.

**The image catalog** replaces the old external "SKU calculator" modules: `source_image_simple`
takes a friendly key (`Ubuntu2204`, `Ubuntu2404`, `Debian12`, `RHEL9`, `Sles15`, `AlmaLinux9`, `Rocky9`; discover
them via the `image_catalog_keys` output) resolving to marketplace references verified against the
live platform, all Gen2 and Trusted Launch capable; Rocky carries its marketplace plan
automatically. `source_image_reference` and `source_image_id` remain first-class, `os_managed_disk_id`
attaches an existing OS disk instead (the VM then keeps the disk's own OS profile, which azurerm
cannot manage, so the module leaves those arguments unset), and marketplace `plan` images get their
`azurerm_marketplace_agreement` created (deduplicated) when `accept_marketplace_agreement = true`.

**VM Insights in one attribute**: `vm_insights = { log_analytics_workspace_id = ... }` installs the
Azure Monitor agent on every VM (per-VM opt-out), creates the VM Insights data collection rule (or
associates an existing `data_collection_rule_id`), and associates each VM, using the VMs' managed
identities. The created rule has a system-assigned identity of its own unless
`data_collection_rule_identity` is set (`{ type = "None" }` for none, or `UserAssigned` with
`identity_ids`; a data collection rule takes one identity type, not both). The created rule is named
`dcr-vminsights-linux-<resource group>` (override with `data_collection_rule_name`), so windows-vm
and linux-vm calls in one resource group no longer collide on it; the rule is OS-agnostic, so
sharing one through `data_collection_rule_id` is the leanest shape when several calls send to the
same workspace. For Azure Monitor private link, `data_collection_endpoint_id` sets the rule's
endpoint and associates every monitored VM with it. The rule's description, kind, sampling interval
and an ingestion-time transformation (`transform_kql`) are inputs too, and `monitor_agent` passes
settings to each VM's agent extension (for example a user-assigned identity for the agent to
authenticate with).

**The rest of the surface**: identity (unset means SystemAssigned, `{ type = "None" }` means none,
and `UserAssigned` or `"SystemAssigned, UserAssigned"` take `identity_ids`), a `cloud_init`
convenience that base64-encodes plain cloud-init YAML for you (the often-forgotten step), data disks
with auto-assigned LUNs, spot pricing, zones and every placement option (availability sets, VMSS
attachment, proximity groups, capacity reservations, dedicated hosts), ASG associations, static
private IPs, secondary IPv4 and IPv6 addresses, NVA auxiliary modes, gateway load balancer chaining,
accelerated networking, encryption at host, gallery applications, key vault certificate secrets,
termination and OS image notifications, modern run commands with parameters and blob output, and
full patching controls. The often-forgotten subscription plumbing is opt-in and conditional too:
`resource_provider_feature_registrations` (for example `Microsoft.Compute/EncryptionAtHost`, which a
check reminds you about) and `resource_provider_registrations`, both documented as subscription-wide
and single-owner. azurerm 5 registers no resource providers by default, and the calling provider
block's `resource_providers_to_register` is the usual place for the namespaces a stack needs; the
module's `resource_provider_registrations` must not repeat one listed there, since azurerm refuses
to manage a namespace the provider block registers itself.

Every argument and block of every resource the module manages can be set through an input, except
these, left out on purpose:

- on the VM Insights data collection rule, the data sources other than the performance counters,
  the destinations other than Log Analytics, and `stream_declaration`: they would make it a
  different rule (the Map data needs the Dependency agent, which the module does not install). Use
  the data-collection module for any other rule;
- `data_collection_endpoint_id` on the rule association and `data_collection_rule_id` on the
  endpoint association: an association links a VM to exactly one rule or one endpoint, so each
  association sets one of the two;
- the inline `feature` block of `azurerm_resource_provider_registration`: features are
  `resource_provider_feature_registrations`, and both would manage the same feature.

**Timeouts:** every resource takes them, each key optional with no default, so the provider's own
default applies unless you set one. Per VM: `timeouts` (the VM), `nic_timeouts`,
`asg_association_timeouts`, `dcr_association_timeouts`, `dce_association_timeouts`,
`monitor_agent.timeouts`, `run_command.timeouts`, and per data disk `timeouts` and
`attachment_timeouts`. Per call: `vm_insights.data_collection_rule_timeouts`,
`marketplace_agreement_timeouts`, `resource_provider_registration_timeouts` and
`resource_provider_feature_registration_timeouts`.

## Disclaimers (from the provider, worth knowing)

- Terraform removes the OS disk with the VM by default (configurable via the provider `features`
  block).
- All arguments, including the administrator login and password, are stored in the raw state as
  plain text: protect the state.
- `azurerm_linux_virtual_machine` does not support unmanaged disks. It attaches an existing OS disk
  (`os_managed_disk_id`) but cannot then manage the OS profile: the admin account, SSH keys,
  computer name, custom data, secrets and patch settings stay as the disk has them, and gallery
  applications cannot be added.
- The OS disk the VM creates keeps Azure's default network access (`AllowAll`), which
  `azurerm_linux_virtual_machine` has no argument for; the data disks this module creates do not.
- `public_ip_address` outputs may be unpopulated for Dynamic public IPs.
- `vm_agent_platform_updates_enabled` is platform-controlled and, since azurerm 5, read-only; the
  `linux_virtual_machines` output reports it.

## Usage

```hcl
module "linux_vm" {
  source  = "libre-devops/linux-vm/azurerm"
  version = "~> 5.0"

  resource_group_id = module.rg.ids["rg-ldo-uks-prd-001"]
  location          = "uksouth"
  tags              = module.tags.tags

  vm_insights = {
    log_analytics_workspace_id = module.log_analytics.workspace_ids["log-ldo-uks-prd-001"]
  }

  linux_virtual_machines = {
    "vm-app-ldo-uks-prd-001" = {
      size                = "Standard_D2s_v5"
      admin_username      = "azureuser"
      source_image_simple = "Ubuntu2404"
      subnet_id           = module.network.subnet_ids["snet-app"]
      admin_ssh_keys = [{
        public_key = module.ssh_key.public_keys_openssh["ssh-ldo-uks-prd-001"]
      }]
      data_disks = {
        "datadisk001-vm-app-ldo-uks-prd-001" = { disk_size_gb = 128 }
      }
    }
  }
}
```

## Upgrading from 5.2.x to 5.3.0

**System-assigned identity on the VM Insights rule.** The data collection rule the module creates
(with `vm_insights.log_analytics_workspace_id`) now gets a system-assigned managed identity unless
`vm_insights.data_collection_rule_identity` is set. An existing rule gains the identity in place on
the next apply; it is not replaced. To keep the rule without one, add this line to `vm_insights`:

```hcl
data_collection_rule_identity = { type = "None" }
```

A rule passed in as `data_collection_rule_id` is not touched, and `data_collection_rule_identity`
needs `log_analytics_workspace_id`, like the rule's other settings. The rule takes one identity
type: `None`, `SystemAssigned` or `UserAssigned` (with `identity_ids`). azurerm refuses
`"SystemAssigned, UserAssigned"` on a data collection rule, so the plan does too.

**The VM `identity` input.** A VM that leaves `identity` unset still gets a system-assigned identity,
so it plans as it did on 5.2.x. When `identity` is set, `type` is now required: `identity = {}` no
longer means SystemAssigned, so leave `identity` out instead. The plan also checks what the provider
or Azure refused at apply: `identity_ids` is required for a `UserAssigned` type and not allowed for
`None` or `SystemAssigned`.

The new `data_collection_rule_principal_id` output gives the rule's system-assigned principal id.

## Upgrading from 4.x

This release needs azurerm `>= 5.0.0, < 6.0.0`. azurerm 5 removed or renamed nothing this module
sets (it made `vm_agent_platform_updates_enabled` read-only, which the module never set), so no
input is renamed or removed: a 4.x call works without edits. Two things a caller should know:

- **Existing data disks are closed to the network on the first apply.** Each data disk now defaults
  to `public_network_access_enabled = false` and `network_access_policy = "DenyAll"`, an in-place
  update of disks a 4.x call created with Azure's `AllowAll`. That stops SAS export and upload,
  not attaching or backups. To keep a disk open, set both on its `data_disks` entry, which a check
  then makes visible.
- **azurerm 5 registers no resource providers by default.** The calling stack's provider block
  should list what the VMs need, for example:

  ```hcl
  provider "azurerm" {
    features {}

    resource_providers_to_register = [
      "Microsoft.Compute",
      "Microsoft.Network",
      "Microsoft.Insights", # with vm_insights
    ]
  }
  ```

Everything else is new and optional, with the provider's default or a secure one: `os_managed_disk_id`
(so `admin_username` is now optional, and required unless it is set); on the NIC
`internal_dns_name_label`, `auxiliary_mode`, `auxiliary_sku`,
`gateway_load_balancer_frontend_ip_configuration_id` and `additional_ip_configurations`;
`os_disk.diff_disk_settings.placement`; on each data disk every remaining `azurerm_managed_disk`
argument (sources, performance, sharing, bursting, security type, Azure Disk Encryption
`encryption_settings`, network access) plus `write_accelerator_enabled` and
`attachment_create_option` for the attachment, with `disk_size_gb` now needed only for an empty
disk; `run_command` parameters, protected parameters, blob outputs and managed identities;
`monitor_agent` settings for the agent extension; `vm_insights.data_collection_endpoint_id`,
`data_collection_rule_description`, `data_collection_rule_kind`, `sampling_frequency_in_seconds`,
`transform_kql`, `output_stream` and `built_in_transform`; and the timeouts above.

## Examples

- [`examples/minimal`](./examples/minimal) - one VM with the secure defaults from a catalog image and
  a bring-your-own key.
- [`examples/complete`](./examples/complete) - the "secure VM estate in a pinch" build: tags, rg,
  vnet, forward and reverse private DNS with auto-registration, a free Developer bastion as the door,
  a firewalled vault holding ephemerally generated SSH keys (write-only, never in state), Log
  Analytics with VM Insights on every VM, and two hardened VMs exercising the full surface (catalog
  and explicit images, data disks, spot, zones, static IPs, accelerated networking, run commands,
  timeouts).

## Terraform policy

[`policies`](./policies) holds [Terraform policies](https://developer.hashicorp.com/terraform/policy) for
the resources this module manages. In an HCP Terraform or Terraform Enterprise policy set they check
every plan, whichever module or resource block a resource comes from.

| Policy | Resource | What it asks for |
|--------|----------|------------------|
| `ssh_keys_only` | `azurerm_linux_virtual_machine` | Set `disable_password_authentication` to true and use `admin_ssh_key`, so that nobody can get in by guessing a password. Changing it replaces the VM. |
| `secure_boot_on` | `azurerm_linux_virtual_machine` | Set `secure_boot_enabled` to true, so that the VM starts only signed boot loaders, kernels and drivers. Ignore this for an image, driver or VM size that does not support it; changing it replaces the VM. |
| `vtpm_on` | `azurerm_linux_virtual_machine` | Set `vtpm_enabled` to true, so that the VM's boot is measured and can be checked. Ignore this for an image or VM size that does not support it; changing it replaces the VM. |
| `patch_assessment_on` | `azurerm_linux_virtual_machine` | Set `patch_assessment_mode` to AutomaticByPlatform, so that Azure looks for missing updates every day. Ignore this for an image that Azure cannot assess. |
| `linux_vm_disk_closed_to_internet` | `azurerm_managed_disk` | Set `public_network_access_enabled` to false, or `network_access_policy` to DenyAll, so that nobody can export the disk's data over the internet with a SAS URL. Ignore this for a disk that you upload to or export that way. |

They warn and never stop a run, and the module works the same without them. To use them, copy the
folder at a release tag into the repository behind your policy set, and raise `enforcement_level` on
the ones that should stop a run. They need Terraform 1.17 or later. `just policy` checks them with
[`tfpolicy`](https://developer.hashicorp.com/terraform/policy/install), and the
[Terraform policy standards](https://libredevops.org/docs/documents/terraform-policy-standards) say how
they are written.

## Developing

Local work needs **PowerShell 7+** and **[`just`](https://github.com/casey/just)**, because the recipes
wrap the [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers)
PowerShell module (the same engine the `libre-devops/terraform-azure` action runs in CI). Install
just with `brew install just`, or `uv tool add rust-just` then `uv run just <recipe>`.

Run `just` to list recipes: `just update-ldo-pwsh` (install or force-update LibreDevOpsHelpers from
PSGallery), `just validate`, `just scan` (Trivy only), `just pwsh-analyze` (PSScriptAnalyzer only),
`just schema-coverage` (every provider argument and block exposed; needs uv), `just plan`,
`just apply`, `just destroy`, `just e2e`, `just test`, `just policy` (the Terraform policies and
their tests; needs tfpolicy), and `just docs` (the plan/apply/destroy recipes mirror the action,
including the storage firewall dance; `just e2e` applies an example then always destroys it,
defaulting to `minimal`, so nothing is left running). Releasing is also `just`:
`just increment-release [patch|minor|major]` bumps, tags, and publishes a GitHub release, and the
Terraform Registry picks up the tag.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in a table
here so the reason is auditable.

| ID | Scope | Reason |
| --- | --- | --- |
| AVD-AZU-0013 (vault network ACL default action) | `examples/complete/main.tf` | The disposable example vault opts out of the keyvault module's deny-by-default firewall so the CI self-test runner can reach the data plane; real deployments keep the secure default, and the firewalled shape plus the terraform-azure action's key vault dance are documented alongside. |

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here recording the reason. Both the file and
the table are reviewed in the pull request.

## Reference

The Requirements, Providers, Inputs, Outputs, and Resources below are generated by `terraform-docs`.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | >= 5.0.0, < 6.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | >= 5.0.0, < 6.0.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [azurerm_linux_virtual_machine.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/linux_virtual_machine) | resource |
| [azurerm_managed_disk.data](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/managed_disk) | resource |
| [azurerm_marketplace_agreement.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/marketplace_agreement) | resource |
| [azurerm_monitor_data_collection_rule.vm_insights](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_data_collection_rule) | resource |
| [azurerm_monitor_data_collection_rule_association.vm_insights](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_data_collection_rule_association) | resource |
| [azurerm_monitor_data_collection_rule_association.vm_insights_endpoint](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_data_collection_rule_association) | resource |
| [azurerm_network_interface.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/network_interface) | resource |
| [azurerm_network_interface_application_security_group_association.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/network_interface_application_security_group_association) | resource |
| [azurerm_resource_provider_feature_registration.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/resource_provider_feature_registration) | resource |
| [azurerm_resource_provider_registration.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/resource_provider_registration) | resource |
| [azurerm_virtual_machine_data_disk_attachment.data](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/virtual_machine_data_disk_attachment) | resource |
| [azurerm_virtual_machine_extension.monitor_agent](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/virtual_machine_extension) | resource |
| [azurerm_virtual_machine_run_command.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/virtual_machine_run_command) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_linux_virtual_machines"></a> [linux\_virtual\_machines](#input\_linux\_virtual\_machines) | The Linux VMs to create, keyed by VM name. Each VM gets its own NIC (subnet\_id is where it lives;<br/>public\_ip\_address\_id is ONLY an input, public IPs live in the public-ip module).<br/><br/>SECURE DEFAULTS: SSH-only authentication (disable\_password\_authentication = true, so admin\_ssh\_keys<br/>is required unless you explicitly enable passwords), Trusted Launch (secure\_boot\_enabled and<br/>vtpm\_enabled true; the image catalog entries are all Gen2 and Trusted Launch capable), a<br/>system-assigned managed identity, managed boot diagnostics, platform patch assessment, and data<br/>disks with no public network access and a DenyAll network access policy.<br/><br/>IMAGE SELECTION, exactly one of:<br/>- source\_image\_simple: a friendly catalog key (Ubuntu2204, Ubuntu2404, Debian12, RHEL9, Sles15,<br/>  AlmaLinux9, Rocky9; see the image\_catalog\_keys output), verified Gen2/Trusted Launch marketplace references.<br/>  Rocky carries its marketplace plan automatically (accept with accept\_marketplace\_agreement).<br/>- source\_image\_reference: { publisher, offer, sku, version (default latest) } for anything else.<br/>- source\_image\_id: a custom or gallery image id.<br/>- os\_managed\_disk\_id: an existing managed disk to attach as the OS disk. The VM then keeps the<br/>  disk's own OS profile, which azurerm cannot manage: admin\_username, admin\_password,<br/>  admin\_ssh\_keys, computer\_name, custom\_data / cloud\_init, secrets, gallery\_applications,<br/>  reboot\_setting, os\_disk.name and os\_disk.diff\_disk\_settings must be left unset, and the module<br/>  leaves patch\_mode, patch\_assessment\_mode, provision\_vm\_agent, disable\_password\_authentication,<br/>  the bypass flag and os\_disk.storage\_account\_type unset for it.<br/>Marketplace plan images: set plan { name, product, publisher } and optionally<br/>accept\_marketplace\_agreement = true to create the azurerm\_marketplace\_agreement.<br/><br/>NETWORKING per VM: subnet\_id (required), private\_ip\_address (static when set), public\_ip\_address\_id,<br/>gateway\_load\_balancer\_frontend\_ip\_configuration\_id, accelerated\_networking\_enabled (default false;<br/>not every size supports it), ip\_forwarding\_enabled, dns\_servers, internal\_dns\_name\_label,<br/>auxiliary\_mode and auxiliary\_sku (set both, for network virtual appliances),<br/>additional\_ip\_configurations (secondary IPv4 or IPv6 addresses in the same subnet: name, optional<br/>private\_ip\_address, private\_ip\_address\_version, public\_ip\_address\_id,<br/>gateway\_load\_balancer\_frontend\_ip\_configuration\_id), application\_security\_group\_ids (associations<br/>only; ASGs live with the network modules), nic\_name / ipconfig\_name overrides. The NIC follows the<br/>VM's edge\_zone.<br/><br/>DISKS: os\_disk (caching ReadWrite, StandardSSD\_LRS by default, plus size, encryption set, security<br/>encryption, write accelerator, diff\_disk\_settings { option, placement }) and data\_disks keyed by<br/>name (disk\_size\_gb required unless the source sets it; lun auto-assigned by declaration order unless<br/>set; storage\_account\_type, caching, create\_option and its sources, performance settings, sharing,<br/>bursting, encryption set and Azure Disk Encryption settings, write\_accelerator\_enabled and<br/>attachment\_create\_option for the attachment; zone and edge zone follow the VM). Each data disk<br/>defaults to public\_network\_access\_enabled = false and network\_access\_policy = "DenyAll" (Azure's<br/>own default is AllowAll from anywhere), which also stops SAS export and upload: set AllowPrivate<br/>with disk\_access\_id for private endpoints, or AllowAll with public access for an Upload disk.<br/><br/>EVERYTHING ELSE: zone, availability\_set\_id, virtual\_machine\_scale\_set\_id, proximity\_placement\_group\_id,<br/>capacity\_reservation\_group\_id, dedicated\_host\_id / dedicated\_host\_group\_id, platform\_fault\_domain,<br/>edge\_zone; spot { max\_bid\_price, eviction\_policy }; additional\_capabilities (ultra SSD, hibernation);<br/>encryption\_at\_host\_enabled (subscription feature-gated; see resource\_provider\_feature\_registrations<br/>for the often-forgotten registration); identity (unset means SystemAssigned; { type = "None" } means<br/>no identity; UserAssigned or "SystemAssigned, UserAssigned" take identity\_ids); patching<br/>(patch\_mode default ImageDefault, patch\_assessment\_mode default AutomaticByPlatform, reboot\_setting,<br/>bypass flag); license\_type; user\_data / custom\_data; computer\_name (defaults from the VM name);<br/>disk\_controller\_type; extensions\_time\_budget; gallery\_applications; secrets (key vault certificates);<br/>termination\_notification; os\_image\_notification; boot\_diagnostics\_storage\_account\_uri (unset =<br/>managed storage); run\_command { script \| script\_uri \| command\_id, script\_uri\_managed\_identity,<br/>parameters, protected\_parameters, run\_as\_user, run\_as\_password, output\_blob\_uri, error\_blob\_uri and<br/>their managed identities }; cloud\_init (plain cloud-init YAML, base64-encoded for you; mutually<br/>exclusive with custom\_data, which passes through pre-encoded); monitor\_agent\_enabled (default true,<br/>only relevant when vm\_insights is set); monitor\_agent { settings, protected\_settings or<br/>protected\_settings\_from\_key\_vault, failure\_suppression\_enabled, provision\_after\_extensions } for the<br/>Azure Monitor agent extension (a VM whose agent should use a user-assigned identity names it in<br/>settings: {"authentication":{"managedIdentity":{"identifier-name":"mi\_res\_id","identifier-value":"<identity id>"}}});<br/>and per-VM tags.<br/><br/>TIMEOUTS, each an object of optional create, read, update and delete (the associations and<br/>attachments take the keys their resource supports), unset by default so the provider's defaults<br/>apply: timeouts (the VM), nic\_timeouts, asg\_association\_timeouts, dcr\_association\_timeouts,<br/>dce\_association\_timeouts, monitor\_agent.timeouts, run\_command.timeouts, and per data disk timeouts<br/>(the disk) and attachment\_timeouts.<br/><br/>PROVIDER DISCLAIMERS worth knowing: the OS disk is deleted with the VM by default (configurable via<br/>the provider features block); all arguments including admin credentials are stored in the raw state<br/>as plain text (protect the state); unmanaged disks are not supported by<br/>azurerm\_linux\_virtual\_machine; and public\_ip\_address outputs may be unpopulated for Dynamic public<br/>IPs. | <pre>map(object({<br/>    size           = string<br/>    admin_username = optional(string)<br/><br/>    admin_ssh_keys = optional(list(object({<br/>      public_key = string<br/>      username   = optional(string)<br/>    })), [])<br/>    admin_password                  = optional(string)<br/>    disable_password_authentication = optional(bool, true)<br/><br/>    source_image_simple = optional(string)<br/>    source_image_reference = optional(object({<br/>      publisher = string<br/>      offer     = string<br/>      sku       = string<br/>      version   = optional(string, "latest")<br/>    }))<br/>    source_image_id    = optional(string)<br/>    os_managed_disk_id = optional(string)<br/>    plan = optional(object({<br/>      name      = string<br/>      product   = string<br/>      publisher = string<br/>    }))<br/>    accept_marketplace_agreement = optional(bool, false)<br/><br/>    subnet_id                                          = string<br/>    private_ip_address                                 = optional(string)<br/>    public_ip_address_id                               = optional(string)<br/>    gateway_load_balancer_frontend_ip_configuration_id = optional(string)<br/>    accelerated_networking_enabled                     = optional(bool, false)<br/>    ip_forwarding_enabled                              = optional(bool, false)<br/>    dns_servers                                        = optional(list(string))<br/>    internal_dns_name_label                            = optional(string)<br/>    auxiliary_mode                                     = optional(string)<br/>    auxiliary_sku                                      = optional(string)<br/>    additional_ip_configurations = optional(list(object({<br/>      name                                               = string<br/>      private_ip_address                                 = optional(string)<br/>      private_ip_address_version                         = optional(string, "IPv4")<br/>      public_ip_address_id                               = optional(string)<br/>      gateway_load_balancer_frontend_ip_configuration_id = optional(string)<br/>    })), [])<br/>    application_security_group_ids = optional(list(string), [])<br/>    nic_name                       = optional(string)<br/>    ipconfig_name                  = optional(string)<br/><br/>    os_disk = optional(object({<br/>      name                             = optional(string)<br/>      caching                          = optional(string, "ReadWrite")<br/>      storage_account_type             = optional(string, "StandardSSD_LRS")<br/>      disk_size_gb                     = optional(number)<br/>      disk_encryption_set_id           = optional(string)<br/>      secure_vm_disk_encryption_set_id = optional(string)<br/>      security_encryption_type         = optional(string)<br/>      write_accelerator_enabled        = optional(bool, false)<br/>      diff_disk_settings = optional(object({<br/>        option    = string<br/>        placement = optional(string)<br/>      }))<br/>    }), {})<br/><br/>    data_disks = optional(map(object({<br/>      disk_size_gb                      = optional(number)<br/>      lun                               = optional(number)<br/>      storage_account_type              = optional(string, "StandardSSD_LRS")<br/>      caching                           = optional(string, "ReadWrite")<br/>      create_option                     = optional(string, "Empty")<br/>      source_resource_id                = optional(string)<br/>      source_uri                        = optional(string)<br/>      storage_account_id                = optional(string)<br/>      image_reference_id                = optional(string)<br/>      gallery_image_reference_id        = optional(string)<br/>      upload_size_bytes                 = optional(number)<br/>      os_type                           = optional(string)<br/>      hyper_v_generation                = optional(string)<br/>      tier                              = optional(string)<br/>      logical_sector_size               = optional(number)<br/>      max_shares                        = optional(number)<br/>      disk_iops_read_write              = optional(number)<br/>      disk_mbps_read_write              = optional(number)<br/>      disk_iops_read_only               = optional(number)<br/>      disk_mbps_read_only               = optional(number)<br/>      on_demand_bursting_enabled        = optional(bool)<br/>      optimized_frequent_attach_enabled = optional(bool)<br/>      performance_plus_enabled          = optional(bool)<br/>      trusted_launch_enabled            = optional(bool)<br/>      security_type                     = optional(string)<br/>      disk_encryption_set_id            = optional(string)<br/>      secure_vm_disk_encryption_set_id  = optional(string)<br/>      public_network_access_enabled     = optional(bool, false)<br/>      network_access_policy             = optional(string, "DenyAll")<br/>      disk_access_id                    = optional(string)<br/>      encryption_settings = optional(object({<br/>        disk_encryption_key = object({<br/>          secret_url      = string<br/>          source_vault_id = string<br/>        })<br/>        key_encryption_key = optional(object({<br/>          key_url         = string<br/>          source_vault_id = string<br/>        }))<br/>      }))<br/>      write_accelerator_enabled = optional(bool, false)<br/>      attachment_create_option  = optional(string)<br/>      timeouts = optional(object({<br/>        create = optional(string)<br/>        read   = optional(string)<br/>        update = optional(string)<br/>        delete = optional(string)<br/>      }), {})<br/>      attachment_timeouts = optional(object({<br/>        create = optional(string)<br/>        read   = optional(string)<br/>        update = optional(string)<br/>        delete = optional(string)<br/>      }), {})<br/>    })), {})<br/><br/>    secure_boot_enabled        = optional(bool, true)<br/>    vtpm_enabled               = optional(bool, true)<br/>    encryption_at_host_enabled = optional(bool)<br/><br/>    # Identity. Unset means SystemAssigned; type "None" means no identity.<br/>    identity = optional(object({<br/>      type         = string<br/>      identity_ids = optional(list(string))<br/>    }))<br/><br/>    boot_diagnostics_enabled             = optional(bool, true)<br/>    boot_diagnostics_storage_account_uri = optional(string)<br/><br/>    patch_mode                                             = optional(string, "ImageDefault")<br/>    patch_assessment_mode                                  = optional(string, "AutomaticByPlatform")<br/>    bypass_platform_safety_checks_on_user_schedule_enabled = optional(bool, false)<br/>    reboot_setting                                         = optional(string)<br/>    provision_vm_agent                                     = optional(bool, true)<br/>    allow_extension_operations                             = optional(bool, true)<br/>    extensions_time_budget                                 = optional(string)<br/><br/>    zone                          = optional(string)<br/>    availability_set_id           = optional(string)<br/>    virtual_machine_scale_set_id  = optional(string)<br/>    proximity_placement_group_id  = optional(string)<br/>    capacity_reservation_group_id = optional(string)<br/>    dedicated_host_id             = optional(string)<br/>    dedicated_host_group_id       = optional(string)<br/>    platform_fault_domain         = optional(number)<br/>    edge_zone                     = optional(string)<br/><br/>    spot = optional(object({<br/>      max_bid_price   = optional(number, -1)<br/>      eviction_policy = optional(string, "Deallocate")<br/>    }))<br/><br/>    additional_capabilities = optional(object({<br/>      ultra_ssd_enabled   = optional(bool, false)<br/>      hibernation_enabled = optional(bool, false)<br/>    }))<br/><br/>    license_type         = optional(string)<br/>    user_data            = optional(string)<br/>    custom_data          = optional(string)<br/>    cloud_init           = optional(string)<br/>    computer_name        = optional(string)<br/>    disk_controller_type = optional(string)<br/><br/>    gallery_applications = optional(list(object({<br/>      version_id                                  = string<br/>      automatic_upgrade_enabled                   = optional(bool)<br/>      configuration_blob_uri                      = optional(string)<br/>      order                                       = optional(number)<br/>      tag                                         = optional(string)<br/>      treat_failure_as_deployment_failure_enabled = optional(bool)<br/>    })), [])<br/><br/>    secrets = optional(list(object({<br/>      key_vault_id     = string<br/>      certificate_urls = list(string)<br/>    })), [])<br/><br/>    termination_notification = optional(object({<br/>      enabled = bool<br/>      timeout = optional(string)<br/>    }))<br/>    os_image_notification_timeout = optional(string)<br/><br/>    run_command = optional(object({<br/>      name            = optional(string)<br/>      script          = optional(string)<br/>      script_uri      = optional(string)<br/>      command_id      = optional(string)<br/>      run_as_user     = optional(string)<br/>      run_as_password = optional(string)<br/>      output_blob_uri = optional(string)<br/>      error_blob_uri  = optional(string)<br/>      script_uri_managed_identity = optional(object({<br/>        client_id = optional(string)<br/>        object_id = optional(string)<br/>      }))<br/>      output_blob_managed_identity = optional(object({<br/>        client_id = optional(string)<br/>        object_id = optional(string)<br/>      }))<br/>      error_blob_managed_identity = optional(object({<br/>        client_id = optional(string)<br/>        object_id = optional(string)<br/>      }))<br/>      parameters = optional(list(object({<br/>        name  = string<br/>        value = string<br/>      })), [])<br/>      protected_parameters = optional(list(object({<br/>        name  = string<br/>        value = string<br/>      })), [])<br/>      timeouts = optional(object({<br/>        create = optional(string)<br/>        read   = optional(string)<br/>        update = optional(string)<br/>        delete = optional(string)<br/>      }), {})<br/>    }))<br/><br/>    monitor_agent_enabled = optional(bool, true)<br/>    monitor_agent = optional(object({<br/>      settings           = optional(string)<br/>      protected_settings = optional(string)<br/>      protected_settings_from_key_vault = optional(object({<br/>        secret_url      = string<br/>        source_vault_id = string<br/>      }))<br/>      failure_suppression_enabled = optional(bool)<br/>      provision_after_extensions  = optional(list(string))<br/>      timeouts = optional(object({<br/>        create = optional(string)<br/>        read   = optional(string)<br/>        update = optional(string)<br/>        delete = optional(string)<br/>      }), {})<br/>    }), {})<br/><br/>    timeouts = optional(object({<br/>      create = optional(string)<br/>      read   = optional(string)<br/>      update = optional(string)<br/>      delete = optional(string)<br/>    }), {})<br/>    nic_timeouts = optional(object({<br/>      create = optional(string)<br/>      read   = optional(string)<br/>      update = optional(string)<br/>      delete = optional(string)<br/>    }), {})<br/>    asg_association_timeouts = optional(object({<br/>      create = optional(string)<br/>      read   = optional(string)<br/>      delete = optional(string)<br/>    }), {})<br/>    dcr_association_timeouts = optional(object({<br/>      create = optional(string)<br/>      read   = optional(string)<br/>      update = optional(string)<br/>      delete = optional(string)<br/>    }), {})<br/>    dce_association_timeouts = optional(object({<br/>      create = optional(string)<br/>      read   = optional(string)<br/>      update = optional(string)<br/>      delete = optional(string)<br/>    }), {})<br/><br/>    tags = optional(map(string))<br/>  }))</pre> | `{}` | no |
| <a name="input_location"></a> [location](#input\_location) | Azure region for the VMs. | `string` | n/a | yes |
| <a name="input_marketplace_agreement_timeouts"></a> [marketplace\_agreement\_timeouts](#input\_marketplace\_agreement\_timeouts) | Timeouts for the marketplace agreements the module accepts (create, read, delete; for example "30m"). Each key left unset uses the provider's default. | <pre>object({<br/>    create = optional(string)<br/>    read   = optional(string)<br/>    delete = optional(string)<br/>  })</pre> | `{}` | no |
| <a name="input_resource_group_id"></a> [resource\_group\_id](#input\_resource\_group\_id) | Resource id of the resource group to create the VMs in. The name is parsed from it (pass the rg module's ids output). | `string` | n/a | yes |
| <a name="input_resource_provider_feature_registration_timeouts"></a> [resource\_provider\_feature\_registration\_timeouts](#input\_resource\_provider\_feature\_registration\_timeouts) | Timeouts for every feature registration in resource\_provider\_feature\_registrations (create, read, delete; for example "45m"). Each key left unset uses the provider's default. | <pre>object({<br/>    create = optional(string)<br/>    read   = optional(string)<br/>    delete = optional(string)<br/>  })</pre> | `{}` | no |
| <a name="input_resource_provider_feature_registrations"></a> [resource\_provider\_feature\_registrations](#input\_resource\_provider\_feature\_registrations) | Preview/opt-in features to register, as "Namespace/FeatureName" strings (for example<br/>"Microsoft.Compute/EncryptionAtHost", the classic forgotten prerequisite for<br/>encryption\_at\_host\_enabled). Empty (the default) manages nothing. Registration is subscription-wide<br/>and can take several minutes to propagate. The provider block cannot register features, so this is<br/>the place for them; the feature's namespace must already be registered. | `set(string)` | `[]` | no |
| <a name="input_resource_provider_registration_timeouts"></a> [resource\_provider\_registration\_timeouts](#input\_resource\_provider\_registration\_timeouts) | Timeouts for every namespace registration in resource\_provider\_registrations (create, read, update, delete; for example "2h"). Each key left unset uses the provider's default. | <pre>object({<br/>    create = optional(string)<br/>    read   = optional(string)<br/>    update = optional(string)<br/>    delete = optional(string)<br/>  })</pre> | `{}` | no |
| <a name="input_resource_provider_registrations"></a> [resource\_provider\_registrations](#input\_resource\_provider\_registrations) | Resource provider namespaces to register on the subscription as Terraform resources (for example<br/>Microsoft.Monitor), for a stack that deliberately owns the registration; destroying the stack<br/>unregisters them. Empty (the default) manages nothing. azurerm 5 registers no namespaces by default,<br/>and the usual place to register the ones a stack needs is the calling provider block's<br/>resource\_providers\_to\_register, which this must not repeat: azurerm refuses to manage a namespace the<br/>provider block registers itself, and a namespace already registered has to be imported first. | `set(string)` | `[]` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags applied to every resource this module creates (merged with any per-VM tags). | `map(string)` | `{}` | no |
| <a name="input_vm_insights"></a> [vm\_insights](#input\_vm\_insights) | Opt-in VM Insights for every VM in this call: the module installs the Azure Monitor agent (each VM's<br/>system-assigned identity is what the agent authenticates with, which the module enables by default),<br/>creates the VM Insights data collection rule pointed at log\_analytics\_workspace\_id (or associates an<br/>existing one passed as data\_collection\_rule\_id), and associates every VM with it. null (the default)<br/>creates nothing.<br/><br/>The created rule is named dcr-vminsights-linux-<resource group> unless data\_collection\_rule\_name<br/>says otherwise, so a windows-vm and a linux-vm call in one resource group each get their own. Two<br/>calls of the same OS in one resource group need distinct names, or better, one shared rule: the VM<br/>Insights rule is OS-agnostic, so pass one call's data\_collection\_rule\_id output to the others.<br/><br/>data\_collection\_endpoint\_id (Azure Monitor private link) sets the created rule's endpoint and also<br/>associates every monitored VM with the endpoint (Azure's configurationAccessEndpoint association),<br/>whether the rule is created or passed in.<br/><br/>These shape the rule the module creates, so they need log\_analytics\_workspace\_id:<br/>data\_collection\_rule\_name, data\_collection\_rule\_description (default "VM Insights performance<br/>counters, shipped to Log Analytics."), data\_collection\_rule\_kind (Linux or Windows; unset by default,<br/>which keeps the rule OS-agnostic and shareable), sampling\_frequency\_in\_seconds (1 to 1800, default<br/>60), and the data flow's transform\_kql, output\_stream and built\_in\_transform (an ingestion-time<br/>transformation, for example to drop counters you do not need). data\_collection\_rule\_timeouts sets<br/>the rule's timeouts; each key left unset uses the provider's default. data\_collection\_rule\_identity<br/>is the rule's managed identity: unset means SystemAssigned, { type = "None" } means no identity, and<br/>UserAssigned takes identity\_ids. azurerm takes one identity type on a data collection rule, so<br/>"SystemAssigned, UserAssigned" is refused.<br/><br/>The rule is the fixed VM Insights rule: for other data sources or destinations (syslog, event logs,<br/>custom logs, storage, event hubs, Azure Monitor workspaces), use the data-collection module. | <pre>object({<br/>    log_analytics_workspace_id       = optional(string)<br/>    data_collection_rule_id          = optional(string)<br/>    data_collection_rule_name        = optional(string)<br/>    data_collection_rule_description = optional(string)<br/>    data_collection_rule_kind        = optional(string)<br/>    data_collection_endpoint_id      = optional(string)<br/>    sampling_frequency_in_seconds    = optional(number)<br/>    transform_kql                    = optional(string)<br/>    output_stream                    = optional(string)<br/>    built_in_transform               = optional(string)<br/><br/>    # The created rule's identity. Unset means SystemAssigned; type "None" means no identity.<br/>    data_collection_rule_identity = optional(object({<br/>      type         = string<br/>      identity_ids = optional(list(string))<br/>    }))<br/><br/>    data_collection_rule_timeouts = optional(object({<br/>      create = optional(string)<br/>      read   = optional(string)<br/>      update = optional(string)<br/>      delete = optional(string)<br/>    }), {})<br/>  })</pre> | `null` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_data_collection_rule_id"></a> [data\_collection\_rule\_id](#output\_data\_collection\_rule\_id) | The VM Insights data collection rule in effect (created or passed in); null when vm\_insights is off. |
| <a name="output_data_collection_rule_principal_id"></a> [data\_collection\_rule\_principal\_id](#output\_data\_collection\_rule\_principal\_id) | The principal id of the system-assigned identity of the VM Insights data collection rule the module creates (null when it creates none, or the rule has no system-assigned identity). |
| <a name="output_data_disk_ids"></a> [data\_disk\_ids](#output\_data\_disk\_ids) | Map of "vm\|disk" to managed disk id. |
| <a name="output_data_disks"></a> [data\_disks](#output\_data\_disks) | The data disks, keyed "vm\|disk". Full resource objects. |
| <a name="output_identity_principal_ids"></a> [identity\_principal\_ids](#output\_identity\_principal\_ids) | Map of VM name to the principal id of its system-assigned identity (what RBAC assignments target; null where it has none: identity None or UserAssigned only). |
| <a name="output_ids"></a> [ids](#output\_ids) | Map of VM name to resource id. |
| <a name="output_ids_zipmap"></a> [ids\_zipmap](#output\_ids\_zipmap) | Map of VM name to { name, id }, for easy composition with other modules. |
| <a name="output_image_catalog"></a> [image\_catalog](#output\_image\_catalog) | The full image catalog (key => { publisher, offer, sku }), verified Gen2 / Trusted Launch capable marketplace references. |
| <a name="output_image_catalog_keys"></a> [image\_catalog\_keys](#output\_image\_catalog\_keys) | Every friendly key the image catalog offers for source\_image\_simple. |
| <a name="output_linux_virtual_machines"></a> [linux\_virtual\_machines](#output\_linux\_virtual\_machines) | The VMs, keyed by name, with their main attributes, including vm\_agent\_platform\_updates\_enabled, which azurerm 5 reports but no longer lets anyone set. Sensitive because admin\_password and custom\_data are inside. |
| <a name="output_names"></a> [names](#output\_names) | Map of VM name to name (convenience passthrough). |
| <a name="output_network_interface_ids"></a> [network\_interface\_ids](#output\_network\_interface\_ids) | Map of VM name to NIC id. |
| <a name="output_network_interfaces"></a> [network\_interfaces](#output\_network\_interfaces) | The NICs, keyed by VM name. Full resource objects. |
| <a name="output_private_ip_addresses"></a> [private\_ip\_addresses](#output\_private\_ip\_addresses) | Map of VM name to primary private IP address. |
| <a name="output_resource_group_name"></a> [resource\_group\_name](#output\_resource\_group\_name) | The resource group the VMs live in, parsed from resource\_group\_id. |
| <a name="output_virtual_machine_ids"></a> [virtual\_machine\_ids](#output\_virtual\_machine\_ids) | Map of VM name to the unique VM id (the compute fabric's GUID, not the resource id). |
<!-- END_TF_DOCS -->
