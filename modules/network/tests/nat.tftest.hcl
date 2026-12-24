mock_provider "aws" {}

variables {
  name = "test"
  cidr = "10.0.0.0/16"
  azs  = ["us-east-1a", "us-east-1b", "us-east-1c"]
}

run "one_nat_per_zone" {
  command = plan
  variables {
    nat_per_az = true
  }
  assert {
    condition     = length(aws_nat_gateway.this) == 3
    error_message = "expected a NAT gateway in every zone"
  }
}

run "shared_nat_still_routes_every_zone" {
  command = plan
  variables {
    nat_per_az = false
  }
  assert {
    condition     = length(aws_nat_gateway.this) == 1 && length(aws_route.private_nat) == 3
    error_message = "every private subnet needs a route through the one NAT gateway"
  }
}

run "rejects_a_small_range" {
  command = plan
  variables {
    cidr       = "10.0.0.0/20"
    nat_per_az = false
  }
  expect_failures = [var.cidr]
}
