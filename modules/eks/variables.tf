variable "name" {
  type = string
}

variable "kubernetes_version" {
  type = string
}

variable "subnet_ids" {
  description = "Private subnets for the control plane interfaces and the nodes"
  type        = list(string)
}

variable "public_access_cidrs" {
  description = "Who may reach the API server from outside the VPC. Empty means nobody."
  type        = list(string)
  default     = []

  validation {
    condition     = !contains(var.public_access_cidrs, "0.0.0.0/0")
    error_message = "Do not open the API server to the whole internet. List your own ranges."
  }
}

variable "admin_role_arns" {
  description = "IAM roles that get cluster admin"
  type        = list(string)
  default     = []
}

variable "nodes" {
  type = object({
    instance_type = string
    min           = number
    max           = number
    disk_gb       = optional(number, 30)
  })
}
