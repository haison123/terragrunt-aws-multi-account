terraform {
  required_version = ">= 1.11, < 2.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.59, < 7.0"
    }
  }

  # Local state on the first run; then move it into the bucket this module
  # creates (README.md, step 3) - the only state that is not managed by CI.
}

provider "aws" {
  region              = var.region
  allowed_account_ids = [var.account_id]

  default_tags {
    tags = {
      ManagedBy = "terraform-bootstrap"
      Account   = var.account_name
    }
  }
}
