# One VPC (terraform-aws-modules/vpc) with the network plan of this
# organisation built in:
#   - three tiers per AZ: public (load balancers, NAT), private (workloads,
#     EKS nodes and pods), database (no internet route, own subnet group)
#   - subnets computed from the VPC CIDR unless given: for a /16,
#       private  /19 x3   cidrsubnet(cidr, 3, 0..2)    x.x.0.0   - x.x.95.255
#       public   /22 x3   cidrsubnet(cidr, 6, 24..26)  x.x.96.0  - x.x.107.255
#       database /22 x3   cidrsubnet(cidr, 6, 28..30)  x.x.112.0 - x.x.123.255
#     and the rest of the range is left free
#   - subnets tagged for the AWS Load Balancer Controller (role/elb, role/internal-elb)
#   - default security group stripped of every rule, no public IP on launch
#   - S3 gateway endpoint on every route table (free, keeps S3 traffic off NAT)
#   - flow logs to CloudWatch

locals {
  n = length(var.azs)

  private_subnets  = length(var.private_subnets) > 0 ? var.private_subnets : [for i in range(local.n) : cidrsubnet(var.cidr, 3, i)]
  public_subnets   = length(var.public_subnets) > 0 ? var.public_subnets : [for i in range(local.n) : cidrsubnet(var.cidr, 6, 24 + i)]
  database_subnets = length(var.database_subnets) > 0 ? var.database_subnets : [for i in range(local.n) : cidrsubnet(var.cidr, 6, 28 + i)]
}

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "6.9.0"

  name = var.name
  cidr = var.cidr
  azs  = var.azs

  public_subnets   = local.public_subnets
  private_subnets  = local.private_subnets
  database_subnets = local.database_subnets

  enable_dns_hostnames    = true
  enable_dns_support      = true
  map_public_ip_on_launch = false

  public_subnet_tags  = { "kubernetes.io/role/elb" = "1", Tier = "public" }
  private_subnet_tags = { "kubernetes.io/role/internal-elb" = "1", Tier = "private" }

  create_database_subnet_group       = true
  database_subnet_group_name         = var.name
  create_database_subnet_route_table = true

  enable_nat_gateway     = var.nat_gateway != "none"
  single_nat_gateway     = var.nat_gateway == "single"
  one_nat_gateway_per_az = var.nat_gateway == "per_az"

  manage_default_security_group  = true
  default_security_group_ingress = []
  default_security_group_egress  = []

  enable_flow_log                                 = var.enable_flow_log
  create_flow_log_cloudwatch_log_group            = var.enable_flow_log
  create_flow_log_cloudwatch_iam_role             = var.enable_flow_log
  flow_log_max_aggregation_interval               = 60
  flow_log_cloudwatch_log_group_retention_in_days = var.flow_log_retention_days

  tags = var.tags
}

module "endpoints" {
  source  = "terraform-aws-modules/vpc/aws//modules/vpc-endpoints"
  version = "6.9.0"

  vpc_id = module.vpc.vpc_id

  endpoints = {
    s3 = {
      service         = "s3"
      service_type    = "Gateway"
      route_table_ids = concat(module.vpc.private_route_table_ids, module.vpc.database_route_table_ids, module.vpc.public_route_table_ids)
      tags            = { Name = "${var.name}-s3" }
    }
  }

  tags = var.tags
}
