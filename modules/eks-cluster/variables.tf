variable "name" {
  description = "Name of the EKS cluster."
  type        = string
}

variable "kubernetes_version" {
  description = "Kubernetes version of the control plane. Node groups carry their own version, in their name (eks-node-group)."
  type        = string
}

variable "vpc_id" {
  description = "VPC of the cluster."
  type        = string
}

variable "subnet_ids" {
  description = "Private subnets of the control plane ENIs (unless control_plane_subnet_ids is set)."
  type        = list(string)
}

variable "control_plane_subnet_ids" {
  description = "Subnets of the control plane ENIs. Empty = subnet_ids."
  type        = list(string)
  default     = []
}

variable "endpoint_public_access" {
  description = "Expose the API endpoint publicly (restricted to endpoint_public_access_cidrs). The private endpoint is always on."
  type        = bool
  default     = false
}

variable "endpoint_public_access_cidrs" {
  description = "CIDRs allowed on the public endpoint when it is enabled."
  type        = list(string)
  default     = []

  validation {
    condition     = !contains(var.endpoint_public_access_cidrs, "0.0.0.0/0")
    error_message = "The public endpoint must be limited to known CIDRs, not 0.0.0.0/0."
  }
}

variable "api_ingress_cidrs" {
  description = "Networks allowed on the private API endpoint (TCP 443 on the cluster security group), by rule name: VPN, a peered VPC, ... The nodes are always allowed."
  type = map(object({
    description = string
    cidr_blocks = list(string)
  }))
  default = {}

  validation {
    condition     = alltrue([for k, r in var.api_ingress_cidrs : !contains(r.cidr_blocks, "0.0.0.0/0")])
    error_message = "The API endpoint may not be opened to 0.0.0.0/0."
  }
}

variable "addons" {
  description = <<-EOT
    Add-ons installed with the control plane, before any node joins: only
    DaemonSets a node needs to become Ready. addon_version = null takes the
    newest build for kubernetes_version (pin it: the newest build moves).
    Add-ons that run on nodes (coredns, aws-ebs-csi-driver, metrics-server,
    ...) belong to the eks/<cluster>/addons unit.
  EOT
  type = map(object({
    addon_version        = optional(string)
    configuration_values = optional(string)
  }))
  default = {
    vpc-cni                = {}
    kube-proxy             = {}
    eks-pod-identity-agent = {}
  }

  validation {
    condition     = alltrue([for k in keys(var.addons) : contains(["vpc-cni", "kube-proxy", "eks-pod-identity-agent", "eks-node-monitoring-agent"], k)])
    error_message = "Only node DaemonSet add-ons (vpc-cni, kube-proxy, eks-pod-identity-agent, eks-node-monitoring-agent) are installed with the control plane; the others go to the eks/<cluster>/addons unit."
  }

  validation {
    condition     = contains(keys(var.addons), "eks-pod-identity-agent")
    error_message = "eks-pod-identity-agent is required: workload IAM is EKS Pod Identity."
  }
}

variable "admin_principal_arns" {
  description = "IAM principals given cluster-admin (AmazonEKSClusterAdminPolicy, cluster scope), next to the creator (the apply role). Every other principal: the access-entries unit."
  type        = list(string)
  default     = []
}

variable "enabled_log_types" {
  description = "Control plane log types sent to CloudWatch."
  type        = list(string)
  default     = ["api", "audit", "authenticator"]
}

variable "log_retention_days" {
  description = "Retention of the control plane log group, in days."
  type        = number
  default     = 30
}

variable "deletion_protection" {
  description = "Refuse deleting the cluster while true (production)."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Tags added to every resource of this module (provider default_tags already carry the account tags)."
  type        = map(string)
  default     = {}
}
