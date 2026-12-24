variable "name" {
  type = string
}

variable "cidr" {
  description = "VPC range. Must be a /16: the subnet layout depends on it."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.cidr)) && endswith(var.cidr, "/16")
    error_message = "cidr must be a valid /16, for example 10.10.0.0/16."
  }
}

variable "azs" {
  description = "Availability zones to spread across"
  type        = list(string)

  validation {
    condition     = length(var.azs) >= 2 && length(var.azs) <= 4
    error_message = "Use 2 to 4 zones. EKS and RDS both refuse a single one."
  }
}

variable "nat_per_az" {
  description = "true: one NAT gateway per zone. false: one shared, cheaper, but losing its zone cuts outbound traffic for all of them."
  type        = bool
}
