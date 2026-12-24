"""Read a Terraform plan and say what it will cost and what is wrong with it.

    terraform show -json tfplan | python plancheck.py --budget 200

Exits 1 if the plan breaks a rule or goes over budget.
"""

import argparse
import json
import sys
from datetime import date
from pathlib import Path

HOURS = 730  # AWS's own figure for a month
PRICES = json.loads((Path(__file__).parent / "prices.json").read_text())
HOURLY = PRICES["hourly"]
SUPPORT_ENDS = {v: date.fromisoformat(d) for v, d in PRICES["eks_standard_support_ends"].items()}

# Replacing one of these loses data, whatever the plan summary calls it.
STATEFUL = {"aws_db_instance", "aws_s3_bucket", "aws_kms_key", "aws_ebs_volume"}
WEB_PORTS = {80, 443}


class Unpriced(Exception):
    pass


def hourly(name):
    if name not in HOURLY:
        raise Unpriced(f"no price for {name}")
    return HOURLY[name] * HOURS


def eks_cost(r, today):
    ends = SUPPORT_ENDS.get(r["version"])
    if ends is None:
        raise Unpriced(f"unknown Kubernetes version {r['version']}")
    return hourly("eks_extended" if today >= ends else "eks")


def rds_cost(r, today):
    one = hourly(r["instance_class"]) + r["allocated_storage"] * PRICES["gb_month"]["rds_gp3"]
    return one * (2 if r.get("multi_az") else 1)


def nodes_cost(r, today):
    # Disk size lives in the launch template, so it is added by node_disks().
    return hourly(r["instance_types"][0]) * r["scaling_config"][0]["min_size"]


COST = {
    "aws_eks_cluster": eks_cost,
    "aws_eks_node_group": nodes_cost,
    "aws_db_instance": rds_cost,
    "aws_nat_gateway": lambda r, today: hourly("nat_gateway"),
    "aws_eip": lambda r, today: hourly("public_ipv4"),
    "aws_kms_key": lambda r, today: PRICES["monthly"]["kms_key"],
}


def resources(module):
    yield from module.get("resources", [])
    for child in module.get("child_modules", []):
        yield from resources(child)


def node_disks(planned):
    """EBS cost of each node group, matched to the launch template in the same module."""
    disks = {}
    for r in planned:
        if r["type"] == "aws_launch_template":
            for mapping in r["values"].get("block_device_mappings") or []:
                disks[r["address"].rsplit(".", 2)[0]] = mapping["ebs"][0]["volume_size"]
    for r in planned:
        size = disks.get(r["address"].rsplit(".", 2)[0])
        if r["type"] == "aws_eks_node_group" and size:
            count = r["values"]["scaling_config"][0]["min_size"]
            yield f"{r['address']} (disks)", size * count * PRICES["gb_month"]["ebs_gp3"]


def costs(plan, today):
    planned = [r for r in resources(plan["planned_values"]["root_module"]) if r["mode"] == "managed"]
    rows, unpriced = list(node_disks(planned)), []
    for r in planned:
        if r["type"] in COST:
            try:
                rows.append((r["address"], COST[r["type"]](r["values"], today)))
            except Unpriced as e:
                unpriced.append(f"{r['address']}: {e}")
    return sorted(rows, key=lambda row: -row[1]), unpriced


def open_to_world(rule):
    cidrs = [rule.get("cidr_ipv4"), rule.get("cidr_ipv6")]
    cidrs += (rule.get("cidr_blocks") or []) + (rule.get("ipv6_cidr_blocks") or [])
    if not {"0.0.0.0/0", "::/0"} & set(cidrs):
        return False
    start, end = rule.get("from_port"), rule.get("to_port")
    return not (start == end and start in WEB_PORTS)


def problems(plan, today):
    for change in plan.get("resource_changes", []):
        kind, address = change["type"], change["address"]
        actions, after = change["change"]["actions"], change["change"].get("after") or {}

        if "delete" in actions and kind in STATEFUL:
            verb = "replaces" if "create" in actions else "deletes"
            yield f"{address}: this plan {verb} it, and its data goes with it"
        if "delete" in actions and "create" not in actions:
            continue

        if kind == "aws_db_instance":
            if after.get("publicly_accessible"):
                yield f"{address}: database is reachable from the internet"
            if not after.get("storage_encrypted"):
                yield f"{address}: storage is not encrypted"

        if kind == "aws_eks_cluster":
            ends = SUPPORT_ENDS.get(after.get("version"))
            if ends and today >= ends:
                extra = (HOURLY["eks_extended"] - HOURLY["eks"]) * HOURS
                yield (
                    f"{address}: Kubernetes {after['version']} left standard support on {ends}, "
                    f"which adds ${extra:.0f} a month"
                )

        rules = []
        if kind == "aws_vpc_security_group_ingress_rule":
            rules = [after]
        elif kind == "aws_security_group_rule" and after.get("type") == "ingress":
            rules = [after]
        elif kind == "aws_security_group":
            rules = after.get("ingress") or []
        if any(open_to_world(rule) for rule in rules):
            yield f"{address}: open to the internet on something other than 80 or 443"


def report(rows, unpriced, found, budget):
    total = sum(cost for _, cost in rows)
    lines = ["| Resource | $/month |", "|---|---:|"]
    lines += [f"| `{address}` | {cost:.2f} |" for address, cost in rows]
    lines.append(f"| **Total** | **{total:.2f}** |")
    lines += ["", "Excludes traffic, logs, snapshots and anything created inside the cluster."]
    if unpriced:
        lines += ["", "**Not priced, so the total is too low:**", *(f"- {u}" for u in unpriced)]
    if budget is not None and total > budget:
        found = [*found, f"${total:.0f} a month is over the ${budget:.0f} budget"]
    if found:
        lines += ["", "**Problems:**", *(f"- {p}" for p in found)]
    return "\n".join(lines), bool(found)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("plan", nargs="?", type=argparse.FileType(), default=sys.stdin)
    parser.add_argument("--budget", type=float, help="fail above this many dollars a month")
    args = parser.parse_args()

    plan, today = json.load(args.plan), date.today()
    text, failed = report(*costs(plan, today), list(problems(plan, today)), args.budget)
    print(text)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
