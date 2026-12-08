mock_provider "aws" {
  source = "../_mocks"
}

variables {
  name_prefix            = "test"
  db_subnet_group_name   = "test-vpc"
  vpc_security_group_ids = ["sg-2222"]
  defaults = {
    instance_class = "db.t4g.small"
  }
  instances = {
    postgres = { db_name = "app" }
    reporting = {
      db_name             = "reporting"
      multi_az            = true
      deletion_protection = false
    }
  }
}

run "defaults_and_overrides" {
  command = plan

  assert {
    condition     = local.instances["postgres"].instance_class == "db.t4g.small" && local.instances["postgres"].engine_version == "17"
    error_message = "defaults apply"
  }
  assert {
    condition     = local.instances["reporting"].multi_az && !local.instances["reporting"].deletion_protection
    error_message = "per-instance overrides apply"
  }
  assert {
    condition     = tolist(local.instances["postgres"].vpc_security_group_ids) == tolist(["sg-2222"])
    error_message = "unit-wide security groups apply"
  }
}
