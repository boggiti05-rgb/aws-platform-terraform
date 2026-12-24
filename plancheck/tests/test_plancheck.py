from datetime import date

import pytest

from plancheck import costs, problems, report

TODAY = date(2026, 12, 24)


def plan(kind, values, actions=("create",)):
    address = f"module.x.{kind}.this"
    return {
        "planned_values": {
            "root_module": {
                "child_modules": [
                    {"resources": [{"address": address, "mode": "managed", "type": kind, "values": values}]}
                ]
            }
        },
        "resource_changes": [
            {"address": address, "type": kind, "change": {"actions": list(actions), "after": values}}
        ],
    }


DB = {"instance_class": "db.t4g.micro", "allocated_storage": 20, "storage_encrypted": True}


def total(p):
    return sum(cost for _, cost in costs(p, TODAY)[0])


def test_multi_az_doubles_the_database():
    assert total(plan("aws_db_instance", DB)) == pytest.approx(13.98)
    assert total(plan("aws_db_instance", {**DB, "multi_az": True})) == pytest.approx(27.96)


def test_old_kubernetes_costs_six_times_more_and_is_flagged():
    old, new = (plan("aws_eks_cluster", {"version": v}) for v in ("1.34", "1.36"))
    assert total(old) == pytest.approx(6 * total(new))
    assert "adds $365 a month" in next(problems(old, TODAY))
    assert not list(problems(new, TODAY))


def test_support_ends_on_the_day_itself():
    p = plan("aws_eks_cluster", {"version": "1.34"})
    assert not list(problems(p, date(2026, 12, 1)))
    assert list(problems(p, date(2026, 12, 2)))


def test_unknown_prices_are_reported_not_counted_as_free():
    rows, unpriced = costs(plan("aws_db_instance", {**DB, "instance_class": "db.x9.huge"}), TODAY)
    assert rows == []
    assert "db.x9.huge" in unpriced[0]


@pytest.mark.parametrize("actions", [("delete",), ("delete", "create"), ("create", "delete")])
def test_losing_a_database_is_a_problem(actions):
    assert "data goes with it" in next(problems(plan("aws_db_instance", DB, actions), TODAY))


def test_replacing_something_stateless_is_fine():
    assert not list(problems(plan("aws_nat_gateway", {}, ("delete", "create")), TODAY))


@pytest.mark.parametrize(
    ("rule", "bad"),
    [
        ({"cidr_ipv4": "0.0.0.0/0", "from_port": 443, "to_port": 443}, False),
        ({"cidr_ipv4": "0.0.0.0/0", "from_port": 22, "to_port": 22}, True),
        ({"cidr_ipv6": "::/0", "from_port": 5432, "to_port": 5432}, True),
        ({"cidr_ipv4": "0.0.0.0/0", "from_port": 80, "to_port": 443}, True),
        ({"cidr_ipv4": "0.0.0.0/0", "ip_protocol": "-1"}, True),
        ({"cidr_ipv4": "10.0.0.0/8", "from_port": 22, "to_port": 22}, False),
    ],
)
def test_open_ports(rule, bad):
    assert bool(list(problems(plan("aws_vpc_security_group_ingress_rule", rule), TODAY))) is bad


def test_over_budget_fails():
    rows = [("db", 120.0)]
    assert report(rows, [], [], budget=100)[1]
    assert not report(rows, [], [], budget=150)[1]
