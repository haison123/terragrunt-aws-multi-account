mock_provider "aws" {
  source = "../_mocks"
}

variables {
  cluster_name = "test"
  associations = {
    app-backend = {
      namespace       = "app"
      service_account = "app-backend"
      role_arn        = "arn:aws:iam::111111111111:role/test-app-backend"
      tags            = { App = "app-backend" }
    }
    external-secrets = {
      namespace       = "external-secrets"
      service_account = "external-secrets"
      role_arn        = "arn:aws:iam::111111111111:role/test-external-secrets"
    }
  }
  tags = { Component = "pod-identity" }
}

run "associations" {
  command = plan

  assert {
    condition     = aws_eks_pod_identity_association.this["app-backend"].namespace == "app" && aws_eks_pod_identity_association.this["app-backend"].service_account == "app-backend"
    error_message = "service account of the association"
  }
  assert {
    condition     = aws_eks_pod_identity_association.this["app-backend"].tags == tomap({ Component = "pod-identity", App = "app-backend" })
    error_message = "module tags + association tags"
  }
}

run "same_service_account_twice_refused" {
  command = plan

  variables {
    associations = {
      a = { namespace = "app", service_account = "app", role_arn = "arn:aws:iam::111111111111:role/a" }
      b = { namespace = "app", service_account = "app", role_arn = "arn:aws:iam::111111111111:role/b" }
    }
  }

  expect_failures = [var.associations]
}

run "not_a_role_refused" {
  command = plan

  variables {
    associations = {
      a = { namespace = "app", service_account = "app", role_arn = "arn:aws:iam::111111111111:user/someone" }
    }
  }

  expect_failures = [var.associations]
}
