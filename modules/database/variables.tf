variable "name" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "subnet_ids" {
  type = list(string)
}

variable "client_security_group_id" {
  description = "The only security group allowed to connect"
  type        = string
}

variable "instance_class" {
  type = string
}

variable "storage_gb" {
  type    = number
  default = 20
}

variable "multi_az" {
  type = bool
}

variable "backup_days" {
  type = number
}

variable "protect" {
  description = "Block deletion and keep a final snapshot. Turn off only for throwaway environments."
  type        = bool
  default     = true
}
