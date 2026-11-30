"""Exercises Java -> SQS -> Python -> SQS -> Java against local containers."""

from __future__ import annotations

import json
import os
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "backend-python" / "src"))


def http_json(method: str, path: str, body: dict | None = None) -> dict:
    payload = json.dumps(body).encode() if body else None
    request = urllib.request.Request(
        f"http://localhost:{os.environ['JOURNEY_PORT']}{path}",
        data=payload,
        method=method,
        headers={"Content-Type": "application/json", "X-Analyst": "analyst-a"},
    )
    with urllib.request.urlopen(request, timeout=10) as response:
        if response.status not in {200, 201, 202}:
            raise AssertionError(f"unexpected HTTP {response.status}")
        return json.loads(response.read())


def database_value(sql: str) -> str:
    output = subprocess.check_output(
        ["docker", "compose", "exec", "-T", "postgres", "psql", "-U", "credit", "-d", "credit", "-tAc", sql],
        cwd=ROOT,
        text=True,
    )
    return output.strip()


def main() -> None:
    from intelligence.aws_worker import LocalStackExtractionWorker

    worker = LocalStackExtractionWorker(os.environ["LOCALSTACK_ENDPOINT"])
    worker._ensure_resources()
    created = http_json("POST", "/proposals/uploads", {
        "fileName": "synthetic-credit-application.pdf",
        "contentType": "application/pdf",
    })
    key = created["documentKey"]
    worker.s3.put_object(
        Bucket=worker.bucket,
        Key=key,
        Body=(ROOT / "contracts" / "fixtures" / "synthetic-credit-application.pdf").read_bytes(),
        ContentType="application/pdf",
    )
    proposal_id = created["proposalId"]
    http_json("POST", f"/proposals/{proposal_id}/submit")

    result = None
    for _ in range(15):
        result = worker.process_one_request()
        if result:
            break
        time.sleep(1)
    if not result or result["payload"]["status"] != "SUCCESS":
        raise AssertionError("Python worker did not consume the Java outbox request")

    for _ in range(15):
        if database_value(f"select status from proposals where id = '{proposal_id}'") == "COMPLETED":
            break
        time.sleep(1)
    else:
        raise AssertionError("Java result consumer did not complete proposal")

    worker.sqs.send_message(QueueUrl=worker._queue_url(worker.results), MessageBody=json.dumps(result))
    time.sleep(2)
    dedupe_count = database_value(f"select count(*) from processed_results where operation_id = '{result['operationId']}'")
    if dedupe_count != "1":
        raise AssertionError(f"expected exactly one persisted result, got {dedupe_count}")
    detail = http_json("GET", f"/proposals/{proposal_id}")
    if detail["extractionStatus"] != "COMPLETED" or not detail["extractedData"]:
        raise AssertionError("proposal detail did not expose completed extraction data")
    listing = http_json("GET", "/proposals?page=0&size=20")
    if not any(item["proposalId"] == proposal_id for item in listing["items"]):
        raise AssertionError("proposal list did not include the new proposal")
    print(json.dumps({"proposalId": proposal_id, "operationId": result["operationId"], "status": "COMPLETED", "extractedData": "present", "listed": True, "dedupe": 1}))


if __name__ == "__main__":
    main()
