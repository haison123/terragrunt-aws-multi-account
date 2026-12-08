mock_provider "aws" {
  source = "../_mocks"
}

variables {
  cluster_name = "test"
  access_entries = {
    developers = {
      principal_arn = "arn:aws:iam::111111111111:role/developer"
      policies = {
        view = { policy = "AmazonEKSViewPolicy" }
        edit = { policy = "AmazonEKSEditPolicy", namespaces = ["app"] }
      }
    }
    log-readers = {
      principal_arn     = "arn:aws:iam::111111111111:role/log-reader"
      kubernetes_groups = ["log-readers"]
    }
  }
}

run "entries" {
  command = plan

  assert {
    condition     = aws_eks_access_policy_association.this["developers/view"].policy_arn == "arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy"
    error_message = "a policy name becomes its ARN"
  }
  assert {
    condition     = aws_eks_access_policy_association.this["developers/view"].access_scope[0].type == "cluster"
    error_message = "no namespaces = cluster scope"
  }
  assert {
    condition     = aws_eks_access_policy_association.this["developers/edit"].access_scope[0].type == "namespace" && aws_eks_access_policy_association.this["developers/edit"].access_scope[0].namespaces == toset(["app"])
    error_message = "namespaces = namespace scope"
  }
  assert {
    condition     = aws_eks_access_entry.this["log-readers"].kubernetes_groups == toset(["log-readers"]) && length([for k, p in local.policy_associations : k if p.entry == "log-readers"]) == 0
    error_message = "an RBAC-only entry has groups and no policy"
  }
}

run "cluster_admin_refused" {
  command = plan

  variables {
    access_entries = {
      ci = {
        principal_arn = "arn:aws:iam::111111111111:role/ci"
        policies      = { admin = { policy = "AmazonEKSClusterAdminPolicy" } }
      }
    }
  }

  expect_failures = [var.access_entries]
}

run "empty_entry_refused" {
  command = plan

  variables {
    access_entries = {
      nothing = { principal_arn = "arn:aws:iam::111111111111:role/nothing" }
    }
  }

  expect_failures = [var.access_entries]
}

run "system_masters_refused" {
  command = plan

  variables {
    access_entries = {
      masters = { principal_arn = "arn:aws:iam::111111111111:role/masters", kubernetes_groups = ["system:masters"] }
    }
  }

  expect_failures = [var.access_entries]
}
