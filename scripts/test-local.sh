#!/usr/bin/env bash
# Run the whole thing against moto, a fake AWS on this machine. Costs nothing
# and needs no account. Works with terraform or tofu: TF=tofu scripts/test-local.sh
set -euo pipefail
cd "$(dirname "$0")/.."

TF=${TF:-terraform}
export AWS_ENDPOINT_URL=http://127.0.0.1:5555
export AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_REGION=us-east-1
export TF_IN_AUTOMATION=1 TF_INPUT=0

# Work on a copy so no state or .terraform folder is left behind.
work=$(mktemp -d)
cp -R bootstrap modules envs plancheck scripts "$work"
MOTO_IAM_LOAD_MANAGED_POLICIES=true moto_server -p 5555 >"$work/moto.log" 2>&1 &
moto=$!
trap 'kill $moto; rm -rf "$work"' EXIT
until curl -s -o /dev/null "$AWS_ENDPOINT_URL/moto-api/"; do
  kill -0 $moto || { cat "$work/moto.log" >&2; exit 1; }
  sleep 1
done
cd "$work"

echo "--- bootstrap: plan"
$TF -chdir=bootstrap init >/dev/null
$TF -chdir=bootstrap plan -no-color -var bucket_name=tfstate-local | grep '^Plan:'
# The provider reads bucket tags from ACCOUNT_ID.endpoint, which an IP address
# cannot serve, so the bucket itself is made by hand here.
curl -fsS -o /dev/null -X PUT "$AWS_ENDPOINT_URL/tfstate-local" -H "Authorization: AWS4-HMAC-SHA256 Credential=test/20260101/us-east-1/s3/aws4_request"

check() { # environment, budget
  echo "--- $1: plan"
  $TF -chdir="envs/$1" init -backend-config=bucket=tfstate-local -backend-config=use_path_style=true >/dev/null
  $TF -chdir="envs/$1" plan -no-color -out=tfplan | grep '^Plan:'
  $TF -chdir="envs/$1" show -json tfplan | python3 plancheck/plancheck.py --budget "$2" | tee "$work/$1.md"
  if [[ -n ${GITHUB_STEP_SUMMARY:-} ]]; then
    { echo "### $1"; cat "$work/$1.md"; echo; } >>"$GITHUB_STEP_SUMMARY"
  fi
}

check prod 1000
check dev 200

echo "--- an outdated cluster version must be refused"
sed -i.bak 's/"1.36"/"1.34"/' envs/dev/main.tf
$TF -chdir=envs/dev plan -no-color -out=tfplan >/dev/null
if $TF -chdir=envs/dev show -json tfplan | python3 plancheck/plancheck.py >old.md; then
  echo "plancheck let Kubernetes 1.34 through" >&2
  exit 1
fi
grep 'standard support' old.md

echo "--- network and database: apply"
$TF -chdir=scripts/apply-test init >/dev/null
$TF -chdir=scripts/apply-test apply -no-color -auto-approve | grep '^Apply complete'
echo "--- a second plan must change nothing"
# Two known exceptions, both moto's: it accepts database parameters and rule
# descriptions but never returns them.
$TF -chdir=scripts/apply-test plan -out=again >/dev/null
$TF -chdir=scripts/apply-test show -json again | python3 -c '
import json, sys
changed = {c["address"] for c in json.load(sys.stdin)["resource_changes"] if c["change"]["actions"] != ["no-op"]}
changed -= {
    "module.database.aws_db_parameter_group.this",
    "module.database.aws_vpc_security_group_ingress_rule.postgres",
}
sys.exit(f"drift in {sorted(changed)}" if changed else 0)'
echo "ok"
echo "--- destroy"
$TF -chdir=scripts/apply-test destroy -no-color -auto-approve | grep '^Destroy complete'
