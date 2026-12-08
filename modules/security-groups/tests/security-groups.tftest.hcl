mock_provider "aws" {
  source = "../_mocks"
}

variables {
  vpc_id      = "vpc-0123456789abcdef0"
  name_prefix = "test"
  security_groups = {
    bastion = {
      description = "SSM-only bastion"
    }
    postgres = {
      description = "PostgreSQL"
      ingress = {
        postgres = {
          from_port      = 5432
          to_port        = 5432
          security_group = "bastion"
          cidr_ipv4      = ["10.10.0.0/19", "10.10.32.0/19"]
        }
      }
    }
    web = {
      description          = "Public HTTPS"
      allow_public_ingress = true
      ingress = {
        https = { from_port = 443, to_port = 443, cidr_ipv4 = ["0.0.0.0/0"], cidr_ipv6 = ["::/0"] }
      }
    }
  }
}

run "rules_expanded" {
  command = plan

  assert {
    condition     = tolist(keys(local.module_rules["postgres"].ingress)) == tolist(["postgres/10.10.0.0/19", "postgres/10.10.32.0/19"])
    error_message = "one module rule per CIDR: ${jsonencode(keys(local.module_rules["postgres"].ingress))}"
  }
  assert {
    condition     = length(aws_vpc_security_group_ingress_rule.peer) == 1
    error_message = "the bastion -> postgres rule is a standalone rule"
  }
  assert {
    condition     = tolist(keys(local.module_rules["bastion"].egress)) == tolist(["all/0.0.0.0/0"])
    error_message = "egress defaults to all traffic"
  }
  assert {
    condition     = tolist(local.groups_with_key_rules) == tolist(["postgres"])
    error_message = "only postgres turns off exclusive rule management"
  }
}

run "public_ingress_needs_opt_in" {
  command = plan

  variables {
    security_groups = {
      web = {
        description = "HTTPS"
        ingress     = { https = { from_port = 443, to_port = 443, cidr_ipv4 = ["0.0.0.0/0"] } }
      }
    }
  }

  expect_failures = [var.security_groups]
}

run "unknown_peer_refused" {
  command = plan

  variables {
    security_groups = {
      db = {
        description = "DB"
        ingress     = { pg = { from_port = 5432, to_port = 5432, security_group = "nope" } }
      }
    }
  }

  expect_failures = [var.security_groups]
}
