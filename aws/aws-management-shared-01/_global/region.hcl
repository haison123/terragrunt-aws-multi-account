# Layer 3, region-less services (IAM, Organizations, Route 53 zones, ...): they
# have no region of their own, the provider still needs one - us-east-1, where
# those APIs live.
locals {
  aws_region = "us-east-1"
}
