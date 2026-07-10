"""Burst concurrent writes into a single partition key to reproduce a hot
partition and observe throttling.

Usage:
    python3 hot_partition_demo.py --table <table_name> \
        --partition-key "USER#hot-user" --writes 1000 --concurrent 50
"""

import argparse
import time
import uuid
from concurrent.futures import ThreadPoolExecutor, as_completed

import boto3
from botocore.exceptions import ClientError


def write_one(table, pk: str, i: int) -> str:
    try:
        table.put_item(
            Item={
                "PK": pk,
                "SK": f"EVENT#{i}#{uuid.uuid4().hex[:8]}",
                "payload": "x" * 256,
            }
        )
        return "ok"
    except ClientError as exc:
        code = exc.response["Error"]["Code"]
        if code == "ProvisionedThroughputExceededException":
            return "throttled"
        raise


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--table", required=True)
    parser.add_argument("--partition-key", required=True)
    parser.add_argument("--writes", type=int, default=1000)
    parser.add_argument("--concurrent", type=int, default=50)
    args = parser.parse_args()

    ddb = boto3.resource("dynamodb")
    table = ddb.Table(args.table)

    start = time.monotonic()
    results = {"ok": 0, "throttled": 0}
    with ThreadPoolExecutor(max_workers=args.concurrent) as pool:
        futures = [pool.submit(write_one, table, args.partition_key, i) for i in range(args.writes)]
        for fut in as_completed(futures):
            results[fut.result()] += 1
    elapsed = time.monotonic() - start

    throttled_pct = (results["throttled"] / args.writes) * 100
    effective_wcu = results["ok"] / elapsed if elapsed > 0 else 0

    print(f"Writes attempted: {args.writes}")
    print(f"Writes throttled: {results['throttled']} ({throttled_pct:.1f}%)")
    print(f"Writes ok: {results['ok']}")
    print(f"Elapsed: {elapsed:.1f}s | Effective WCU: ~{effective_wcu:.0f}/s")


if __name__ == "__main__":
    main()
