variable "admin_cidrs" {
  description = "IP ranges allowed to reach the Kubernetes API, Jenkins SSH and Key Vault, for example [\"203.0.113.7/32\"]"
  type        = list(string)

  validation {
    condition     = length(var.admin_cidrs) > 0 && alltrue([for c in var.admin_cidrs : can(cidrhost(c, 0)) && !endswith(c, "/0")])
    error_message = "Give at least one valid CIDR range, and never open access to the whole internet."
  }
}

variable "admin_object_ids" {
  description = "Microsoft Entra object IDs of the users who administer the cluster and its secrets"
  type        = set(string)
}

variable "alert_email" {
  description = "Address that receives Azure budget, uptime and Redis alerts"
  type        = string
  sensitive   = true
}

variable "domain" {
  description = "Domain for the prod site, for example shop.example.com. Leave empty to use the free Azure addresses."
  type        = string
  default     = ""
}

variable "github_repository" {
  description = "GitHub repository that Jenkins builds, as owner/name"
  type        = string
  default     = "vasuantala049/Micro-Svc-Claude-"
}

variable "jenkins_ssh_public_key" {
  description = "SSH public key for the Jenkins VM administrator"
  type        = string
}

variable "kubernetes_version" {
  description = "AKS minor version; patches are applied automatically"
  type        = string
  default     = "1.36"
}

variable "location" {
  description = "Azure region"
  type        = string
  default     = "centralindia"
}

variable "monthly_budget" {
  description = "Monthly budget in the billing currency of the subscription. Alerts only; it does not stop spending."
  type        = number
  default     = 500
}

variable "name_suffix" {
  description = "Short unique suffix for globally unique names (3 to 8 lowercase letters or digits)"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]{3,8}$", var.name_suffix))
    error_message = "Use 3 to 8 lowercase letters or digits."
  }
}

variable "node_count" {
  description = "Autoscaler limits for the node pool"
  type        = object({ min = number, max = number })
  default     = { min = 2, max = 4 }
}

variable "node_vm_size" {
  description = "VM size of the cluster nodes"
  type        = string
  default     = "Standard_D4as_v5"
}

variable "prod_is_live" {
  description = "Set to true after the first prod release to turn on the external uptime check"
  type        = bool
  default     = false
}

variable "subscription_id" {
  description = "Azure subscription to deploy into"
  type        = string
}
