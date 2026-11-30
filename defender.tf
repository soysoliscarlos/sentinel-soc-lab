variable "enable_defender_for_servers" {
  description = "Enables subscription-wide Microsoft Defender for Servers (Plan 1 by default) and WDATP integration. Defender for Cloud asynchronously provisions Defender for Endpoint on eligible VMs."
  type        = bool
  default     = false
  nullable    = false
}

variable "defender_servers_subplan" {
  description = "Microsoft Defender for Servers subplan (P1 or P2). Plan 1 includes full Defender for Endpoint licensing."
  type        = string
  default     = "P1"
  nullable    = false

  validation {
    condition     = contains(["P1", "P2"], var.defender_servers_subplan)
    error_message = "Defender for Servers subplan must be 'P1' or 'P2'."
  }
}

# 1. Enable Defender for Servers at the subscription level (Plan 1 provides MDE licensing for VMs)
resource "azurerm_security_center_subscription_pricing" "servers" {
  count         = var.enable_defender_for_servers ? 1 : 0
  tier          = "Standard"
  resource_type = "VirtualMachines"
  subplan       = var.defender_servers_subplan
}

# 2. Bidirectional integration with Microsoft Defender for Endpoint (WDATP)
resource "azurerm_security_center_setting" "wdatp" {
  count        = var.enable_defender_for_servers ? 1 : 0
  setting_name = "WDATP"
  enabled      = true

  depends_on = [azurerm_security_center_subscription_pricing.servers]
}

