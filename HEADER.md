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
