mock_provider "aws" {
  source = "../_mocks"
}

variables {
  name                               = "general-1-37"
  cluster_name                       = "test"
  cluster_endpoint                   = "https://EXAMPLE.gr7.ap-southeast-1.eks.amazonaws.com"
  cluster_certificate_authority_data = "LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0tCg=="
  cluster_service_cidr               = "172.20.0.0/16"
  node_security_group_id             = "sg-0123456789abcdef0"
  subnet_ids                         = ["subnet-aaaa", "subnet-bbbb", "subnet-cccc"]
}

run "version_from_name" {
  command = plan

  assert {
    condition     = output.kubernetes_version == "1.37"
    error_message = "the Kubernetes version comes from the name: ${output.kubernetes_version}"
  }
  assert {
    condition     = output.node_group_name == "general-1-37"
    error_message = "the node group keeps its exact name"
  }
}

run "spot" {
  command = plan

  variables {
    name           = "spot-1-38"
    capacity_type  = "SPOT"
    instance_types = ["m6i.large", "m5.large"]
  }

  assert {
    condition     = output.kubernetes_version == "1.38"
    error_message = "version of spot-1-38"
  }
}

run "name_without_version_refused" {
  command = plan

  variables {
    name = "general"
  }

  expect_failures = [var.name]
}

run "desired_outside_range_refused" {
  command = plan

  variables {
    min_size     = 3
    max_size     = 6
    desired_size = 1
  }

  expect_failures = [var.desired_size]
}

run "capacity_type_checked" {
  command = plan

  variables {
    capacity_type = "spot"
  }

  expect_failures = [var.capacity_type]
}
