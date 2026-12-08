output "vpc_id" {
  description = "ID of the VPC."
  value       = module.vpc.vpc_id
}

output "vpc_cidr_block" {
  description = "IPv4 CIDR of the VPC."
  value       = module.vpc.vpc_cidr_block
}

output "azs" {
  description = "Availability zones of the subnets."
  value       = module.vpc.azs
}

output "public_subnet_ids" {
  description = "Public subnet ids, one per AZ."
  value       = module.vpc.public_subnets
}

output "private_subnet_ids" {
  description = "Private subnet ids, one per AZ."
  value       = module.vpc.private_subnets
}

output "private_subnet_cidrs" {
  description = "Private subnet CIDRs, one per AZ."
  value       = module.vpc.private_subnets_cidr_blocks
}

output "database_subnet_ids" {
  description = "Database subnet ids, one per AZ."
  value       = module.vpc.database_subnets
}

output "database_subnet_group_name" {
  description = "DB subnet group over the database subnets."
  value       = module.vpc.database_subnet_group_name
}

output "private_route_table_ids" {
  description = "Route tables of the private subnets."
  value       = module.vpc.private_route_table_ids
}

output "nat_public_ips" {
  description = "Public IPs of the NAT gateways (egress IPs to allow-list elsewhere)."
  value       = module.vpc.nat_public_ips
}
