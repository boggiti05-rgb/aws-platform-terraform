variable "api_allowed_cidrs" {
  description = "Ranges that may reach the Kubernetes API, for example your office or VPN"
  type        = list(string)
  default     = []
}

variable "admin_role_arns" {
  type    = list(string)
  default = []
}
