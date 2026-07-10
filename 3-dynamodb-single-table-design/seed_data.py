"""Seed sample User + Order + OrderItem records into the single-table.

Usage:
    python3 seed_data.py --table <table_name>

Writes exactly the entities the lesson queries walk through:
  - USER#u-001 / META            (user profile)
  - USER#u-001 / ORDER#o-100     (order, status PAID)
  - USER#u-001 / ORDER#o-101     (order, status PENDING)
  - ORDER#o-100 / ITEM#i-1, ITEM#i-2   (order line items)
"""

import argparse
from decimal import Decimal

import boto3


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--table", required=True)
    args = parser.parse_args()

    ddb = boto3.resource("dynamodb")
    table = ddb.Table(args.table)

    items = [
        {"PK": "USER#u-001", "SK": "META", "name": "Alice Nguyen", "email": "alice@example.com"},
        {
            "PK": "USER#u-001",
            "SK": "ORDER#o-100",
            "status": "PAID",
            "total": Decimal("129.90"),
            "GSI1PK": "STATUS#PAID",
            "GSI1SK": "2026-07-01T10:00:00Z",
        },
        {
            "PK": "USER#u-001",
            "SK": "ORDER#o-101",
            "status": "PENDING",
            "total": Decimal("45.00"),
            "GSI1PK": "STATUS#PENDING",
            "GSI1SK": "2026-07-05T09:30:00Z",
        },
        {"PK": "ORDER#o-100", "SK": "ITEM#i-1", "sku": "SKU-001", "qty": 2, "price": Decimal("39.95")},
        {"PK": "ORDER#o-100", "SK": "ITEM#i-2", "sku": "SKU-002", "qty": 1, "price": Decimal("50.00")},
    ]

    for item in items:
        table.put_item(Item=item)

    print(f"Seeded {len(items)} items into table {args.table}")


if __name__ == "__main__":
    main()
