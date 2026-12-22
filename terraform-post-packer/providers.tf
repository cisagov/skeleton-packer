locals {
  # These values are used again in ami_janitor.tf, so it makes sense
  # to define them in one place.
  aws_profile_for_default_provider = "cool-images-ec2amicreate"
  aws_region_for_default_provider  = "us-east-1"

  tags = {
    Application = "skeleton-packer"
    Team        = "CISA - Development"
  }
}

# Default AWS provider (EC2AMICreate role in the Images account)
provider "aws" {
  default_tags {
    tags = local.tags
  }
  profile = local.aws_profile_for_default_provider
  region  = local.aws_region_for_default_provider
}

# AWS provider for the Master account (OrganizationsReadOnly role)
provider "aws" {
  alias = "master"
  default_tags {
    tags = local.tags
  }
  profile = "cool-master-organizationsreadonly"
  region  = "us-east-1"
}
