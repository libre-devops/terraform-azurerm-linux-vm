# The often-forgotten subscription plumbing, opt-in and conditional. Both are SUBSCRIPTION-WIDE and
# owned by whoever manages them first: only enable these when this module call is the deliberate
# owner, and never register the same namespace or feature from two places.

variable "resource_provider_feature_registration_timeouts" {
  description = "Timeouts for every feature registration in resource_provider_feature_registrations (create, read, delete; for example \"45m\"). Each key left unset uses the provider's default."
  type = object({
    create = optional(string)
    read   = optional(string)
    delete = optional(string)
  })
  default  = {}
  nullable = false
}

variable "resource_provider_feature_registrations" {
  description = <<DESC
Preview/opt-in features to register, as "Namespace/FeatureName" strings (for example
"Microsoft.Compute/EncryptionAtHost", the classic forgotten prerequisite for
encryption_at_host_enabled). Empty (the default) manages nothing. Registration is subscription-wide
and can take several minutes to propagate. The provider block cannot register features, so this is
the place for them; the feature's namespace must already be registered.
DESC

  type    = set(string)
  default = []

  validation {
    condition     = alltrue([for f in var.resource_provider_feature_registrations : length(split("/", f)) == 2])
    error_message = "Each feature registration must be \"Namespace/FeatureName\", for example \"Microsoft.Compute/EncryptionAtHost\"."
  }
}

variable "resource_provider_registration_timeouts" {
  description = "Timeouts for every namespace registration in resource_provider_registrations (create, read, update, delete; for example \"2h\"). Each key left unset uses the provider's default."
  type = object({
    create = optional(string)
    read   = optional(string)
    update = optional(string)
    delete = optional(string)
  })
  default  = {}
  nullable = false
}

variable "resource_provider_registrations" {
  description = <<DESC
Resource provider namespaces to register on the subscription as Terraform resources (for example
Microsoft.Monitor), for a stack that deliberately owns the registration; destroying the stack
unregisters them. Empty (the default) manages nothing. azurerm 5 registers no namespaces by default,
and the usual place to register the ones a stack needs is the calling provider block's
resource_providers_to_register, which this must not repeat: azurerm refuses to manage a namespace the
provider block registers itself, and a namespace already registered has to be imported first.
DESC

  type    = set(string)
  default = []
}

# The feature block is not set: features are azurerm_resource_provider_feature_registration resources
# below (resource_provider_feature_registrations), and setting both would manage the same feature
# from two resources.
resource "azurerm_resource_provider_registration" "this" {
  for_each = var.resource_provider_registrations

  name = each.value

  timeouts {
    create = var.resource_provider_registration_timeouts.create
    read   = var.resource_provider_registration_timeouts.read
    update = var.resource_provider_registration_timeouts.update
    delete = var.resource_provider_registration_timeouts.delete
  }
}

resource "azurerm_resource_provider_feature_registration" "this" {
  for_each = var.resource_provider_feature_registrations

  provider_name = split("/", each.value)[0]
  name          = split("/", each.value)[1]

  timeouts {
    create = var.resource_provider_feature_registration_timeouts.create
    read   = var.resource_provider_feature_registration_timeouts.read
    delete = var.resource_provider_feature_registration_timeouts.delete
  }
}

# encryption_at_host without its feature registration is the classic silent 400: remind when the
# module sees the flag but is not registering the feature (it may of course be registered elsewhere).
check "encryption_at_host_feature_reminder" {
  assert {
    condition = !(
      anytrue([for v in values(var.linux_virtual_machines) : coalesce(v.encryption_at_host_enabled, false)]) &&
      !contains(var.resource_provider_feature_registrations, "Microsoft.Compute/EncryptionAtHost")
    )
    error_message = "encryption_at_host_enabled is set but this call does not register Microsoft.Compute/EncryptionAtHost; the apply fails unless the feature is already registered on the subscription (add it to resource_provider_feature_registrations, or register it once elsewhere)."
  }
}
