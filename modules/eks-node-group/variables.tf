variable "name" {
  description = "Name of the node group: <purpose>-<major>-<minor>, the Kubernetes version it runs (general-1-37)."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]*-[0-9]+-[0-9]+$", var.name))
    error_message = "The name must end with the Kubernetes version of the group: <purpose>-<major>-<minor>, e.g. general-1-37."
  }
}

# The cluster (outputs of the eks/<cluster>/cluster unit)

variable "cluster_name" {
  description = "Name of the EKS cluster."
  type        = string
}

variable "cluster_endpoint" {
  description = "Endpoint of the cluster API (node bootstrap)."
  type        = string
}

variable "cluster_certificate_authority_data" {
  description = "Base64 CA certificate of the cluster API (node bootstrap)."
  type        = string
}

variable "cluster_service_cidr" {
  description = "Service CIDR of the cluster (node bootstrap: cluster DNS address)."
  type        = string
}

variable "node_security_group_id" {
  description = "Node security group of the cluster."
  type        = string
}

variable "subnet_ids" {
  description = "Private subnets of the nodes."
  type        = list(string)
}

# The group

variable "ami_type" {
  description = "EKS AMI type (AL2023_x86_64_STANDARD, AL2023_ARM_64_STANDARD, BOTTLEROCKET_x86_64, ...)."
  type        = string
  default     = "AL2023_x86_64_STANDARD"
}

variable "ami_release_version" {
  description = "AMI release of the nodes. null = the newest one when the group is created, then kept: set it to roll the nodes onto another release."
  type        = string
  default     = null
}

variable "instance_types" {
  description = "Instance types (several only make sense with SPOT)."
  type        = list(string)
  default     = ["t3.large"]
}

variable "capacity_type" {
  description = "ON_DEMAND or SPOT."
  type        = string
  default     = "ON_DEMAND"

  validation {
    condition     = contains(["ON_DEMAND", "SPOT"], var.capacity_type)
    error_message = "capacity_type is ON_DEMAND or SPOT."
  }
}

variable "min_size" {
  description = "Minimum number of nodes."
  type        = number
  default     = 1
}

variable "max_size" {
  description = "Maximum number of nodes."
  type        = number
  default     = 3
}

variable "desired_size" {
  description = "Number of nodes at creation; the cluster autoscaler owns it afterwards."
  type        = number
  default     = 2

  validation {
    condition     = var.desired_size >= var.min_size && var.desired_size <= var.max_size
    error_message = "desired_size must be between min_size and max_size."
  }
}

variable "disk_size" {
  description = "Root volume size, GiB (gp3, encrypted)."
  type        = number
  default     = 50
}

variable "max_unavailable_percentage" {
  description = "Share of the nodes replaced at once during an update."
  type        = number
  default     = 33
}

variable "labels" {
  description = "Kubernetes labels of the nodes (node-group=<name> is always added)."
  type        = map(string)
  default     = {}
}

variable "taints" {
  description = "Kubernetes taints of the nodes, by name."
  type = map(object({
    key    = string
    value  = optional(string)
    effect = string
  }))
  default = {}
}

variable "tags" {
  description = "Tags added to every resource of this module (provider default_tags already carry the account tags)."
  type        = map(string)
  default     = {}
}
