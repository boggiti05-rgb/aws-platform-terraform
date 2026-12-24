# aws-platform-terraform

[![ci](https://github.com/boggiti05-rgb/aws-platform-terraform/actions/workflows/ci.yaml/badge.svg)](https://github.com/boggiti05-rgb/aws-platform-terraform/actions/workflows/ci.yaml)

Terraform for a VPC, an EKS cluster and a PostgreSQL database on AWS, in a cheap dev version and a
prod version that survives losing a zone. Before anything is applied, a small script reads the plan
and tells you what it will cost and what's wrong with it.

The script exists because of EKS. Kubernetes 1.34 left standard support on 2 December 2026, and
from that day the same cluster costs $0.60 an hour instead of $0.10. Nothing in a Terraform plan
mentions it. Now this does:

```
Problems:
- module.eks.aws_eks_cluster.this: Kubernetes 1.34 left standard support on 2026-12-02, which adds $365 a month
```

It also fails a plan that would delete or replace a database, open a port other than 80 or 443 to
the internet, expose or leave unencrypted an RDS instance, or go over budget.

## The prod design

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/architecture-dark.svg">
  <img src="docs/architecture-light.svg" alt="Prod design: a VPC over three zones, each with a NAT gateway and a node, plus PostgreSQL with a standby copy in a second zone. Two extra NAT gateways and the standby cost $207 a month." width="100%">
</picture>

AWS picks which zone holds the main database, so it may not be the first one.

## What it costs

From the plan check, us-east-1 list prices, before traffic and logs:

| | dev | prod |
|---|---:|---:|
| EKS control plane | $73 | $73 |
| Nodes and disks | $54 | $191 |
| NAT gateways and their IPs | $37 | $110 |
| PostgreSQL | $14 | $268 |
| KMS key | $1 | $1 |
| **Per month** | **$178** | **$642** |

About $207 of the prod bill is only there to survive losing a zone: two more NAT gateways ($73) and
the standby database ($134). Dev skips both.

## Layout

```
bootstrap/    S3 bucket for state, run once per account
modules/      network, eks, database
envs/         dev and prod, each with its own state
plancheck/    the cost and safety check, plain Python
scripts/      local test
```

## Trying it without an AWS account

Needs Terraform 1.11+, Python 3 and `pip install 'moto[server]'`:

```bash
bash scripts/test-local.sh
```

This starts [moto](https://github.com/getmoto/moto), a fake AWS, on your machine. It plans both
environments, checks that an outdated cluster gets refused, then creates the network and database,
confirms a second plan changes nothing, and destroys them. CI does the same on every push.

moto can't fake EKS add-ons, so the cluster is planned and unit tested but not created there. **I
haven't applied this to a real account yet**, so treat the EKS module as reviewed, not proven.

## Using it for real

This costs money from the moment it's applied.

```bash
cd bootstrap && terraform init && terraform apply -var bucket_name=YOUR_BUCKET

cd ../envs/dev
terraform init -backend-config=bucket=YOUR_BUCKET
terraform plan -out=tfplan \
  -var 'api_allowed_cidrs=["YOUR_IP/32"]' \
  -var 'admin_role_arns=["YOUR_ROLE_ARN"]'
terraform show -json tfplan | python3 ../../plancheck/plancheck.py --budget 200
terraform apply tfplan
```

Set both variables. Without them the API server is private and nobody has admin, not even whoever
created the cluster.

To take dev down again: `terraform destroy` with the same variables. Prod refuses, because its
database has deletion protection on.

## Notes

- State locking uses S3's own lock file, so there's no DynamoDB table.
- `support_type = "STANDARD"` makes AWS upgrade an old cluster rather than bill the extended rate.
  The catch is that the upgrade happens on their schedule, so don't leave it until then.
- The database subnets have no route out, and only the cluster's security group can connect. RDS
  makes the password and keeps it in Secrets Manager, so it never ends up in state.
- S3 traffic goes through a gateway endpoint. It's free, and image layers from ECR would otherwise
  go through NAT at $0.045 a GB.

## Not done

- VPC flow logs
- An OIDC role so CI can plan against a real account
- Prices are a hand-kept file, `plancheck/prices.json`. An instance type that isn't in it gets
  listed as not priced instead of counted as free.
