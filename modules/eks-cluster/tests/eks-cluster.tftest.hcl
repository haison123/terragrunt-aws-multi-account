mock_provider "aws" {
  source = "../_mocks"
}

variables {
  name               = "test"
  kubernetes_version = "1.37"
  vpc_id             = "vpc-0123456789abcdef0"
  subnet_ids         = ["subnet-aaaa", "subnet-bbbb", "subnet-cccc"]
  addons = {
    vpc-cni                = { addon_version = "v1.23.2-eksbuild.1" }
    kube-proxy             = {}
    eks-pod-identity-agent = {}
  }
  admin_principal_arns = ["arn:aws:iam::111111111111:role/platform-admin"]
  api_ingress_cidrs = {
    vpn = { description = "VPN", cidr_blocks = ["10.200.0.0/16"] }
  }
}

run "cluster" {
  command = plan

  assert {
    condition     = alltrue([for k, a in local.addons : a.before_compute])
    error_message = "every add-on of the control plane is installed before the nodes"
  }
  assert {
    condition     = local.addons["vpc-cni"].addon_version == "v1.23.2-eksbuild.1" && !local.addons["vpc-cni"].most_recent
    error_message = "a pinned add-on version is used as is"
  }
  assert {
    condition     = local.addons["kube-proxy"].most_recent
    error_message = "no version = newest build"
  }
  assert {
    condition     = local.access_entries["admin-0"].policy_associations.admin.policy_arn == "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
    error_message = "admin access entry"
  }
}

run "node_addon_refused" {
  command = plan

  variables {
    addons = {
      vpc-cni                = {}
      kube-proxy             = {}
      eks-pod-identity-agent = {}
      coredns                = {}
    }
  }

  expect_failures = [var.addons]
}

run "pod_identity_agent_required" {
  command = plan

  variables {
    addons = { vpc-cni = {}, kube-proxy = {} }
  }

  expect_failures = [var.addons]
}

run "public_endpoint_to_world_refused" {
  command = plan

  variables {
    endpoint_public_access       = true
    endpoint_public_access_cidrs = ["0.0.0.0/0"]
  }

  expect_failures = [var.endpoint_public_access_cidrs]
}

run "private_endpoint_to_world_refused" {
  command = plan

  variables {
    api_ingress_cidrs = {
      any = { description = "everyone", cidr_blocks = ["0.0.0.0/0"] }
    }
  }

  expect_failures = [var.api_ingress_cidrs]
}
