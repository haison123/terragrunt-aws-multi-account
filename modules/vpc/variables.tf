variable "name" {
  description = "Name of the VPC; subnets, route tables and NAT gateways are named after it."
  type        = string
}

variable "cidr" {
  description = "IPv4 CIDR of the VPC (a /16 gives /19 private, /22 public and /22 database subnets)."
  type        = string

  validation {
    condition     = can(cidrhost(var.cidr, 0))
    error_message = "cidr must be a valid IPv4 CIDR block."
  }
}

variable "azs" {
  description = "Availability zones, one subnet of each tier per zone."
  type        = list(string)

  validation {
    condition     = length(var.azs) >= 2 && length(var.azs) <= 3
    error_message = "Use 2 or 3 availability zones (the computed subnet plan has room for 3)."
  }
}

variable "public_subnets" {
  description = "Public subnet CIDRs. Empty = computed from cidr: cidrsubnet(cidr, 6, 24 + i)."
  type        = list(string)
  default     = []
}

variable "private_subnets" {
  description = "Private subnet CIDRs (workloads, EKS nodes and pods). Empty = computed from cidr: cidrsubnet(cidr, 3, i)."
  type        = list(string)
  default     = []
}

variable "database_subnets" {
  description = "Database subnet CIDRs (no route to the internet). Empty = computed from cidr: cidrsubnet(cidr, 6, 28 + i)."
  type        = list(string)
  default     = []
}

variable "nat_gateway" {
  description = "NAT layout of the private subnets: single (one NAT, cheapest), per_az (one per zone, survives a zone outage) or none."
  type        = string
  default     = "single"

  validation {
    condition     = contains(["single", "per_az", "none"], var.nat_gateway)
    error_message = "nat_gateway must be single, per_az or none."
  }
}

variable "enable_flow_log" {
  description = "VPC flow logs to a CloudWatch log group."
  type        = bool
  default     = true
}

variable "flow_log_retention_days" {
  description = "Retention of the flow log group, in days."
  type        = number
  default     = 30
}

variable "tags" {
  description = "Tags added to every resource of this module (provider default_tags already carry the account tags)."
  type        = map(string)
  default     = {}
}
