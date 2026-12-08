# Layer 3: the region the units below create their resources in. The folder
# name and aws_region must match (root.hcl refuses a unit otherwise).
locals {
  aws_region = "ap-southeast-1"
  azs        = ["ap-southeast-1a", "ap-southeast-1b", "ap-southeast-1c"]
}
