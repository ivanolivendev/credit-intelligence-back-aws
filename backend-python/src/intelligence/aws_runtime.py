"""AWS-native polling runtime for the synthetic extraction worker.

Resource identifiers are injected by ECS.  Credentials deliberately come only
from the task role through boto3's default provider chain.
"""

from __future__ import annotations

import json
import logging
import os
import time
import uuid
from dataclasses import dataclass
from typing import Any

from intelligence.service import ExtractionService, InMemoryObjectStore

LOGGER = logging.getLogger(__name__)


@dataclass(frozen=True)
class AwsRuntimeConfig:
    region: str
    bucket: str
    requests_url: str
    results_url: str
    operations_table: str
    operation_ttl_seconds: int = 86400
    processing_lease_seconds: int = 120

    @classmethod
    def from_environment(cls) -> "AwsRuntimeConfig":
        required = (
            "AWS_REGION",
            "APP_S3_BUCKET",
            "APP_SQS_REQUESTS_URL",
            "APP_SQS_RESULTS_URL",
            "APP_DYNAMODB_TABLE",
        )
        values = {name: os.getenv(name, "").strip() for name in required}
        for name in required:
            if not values[name]:
                raise RuntimeError(f"Missing required runtime setting: {name}")
        ttl_seconds = _positive_integer("APP_OPERATION_TTL_SECONDS", os.getenv("APP_OPERATION_TTL_SECONDS", "86400"))
        lease_seconds = _positive_integer("APP_PROCESSING_LEASE_SECONDS", os.getenv("APP_PROCESSING_LEASE_SECONDS", "120"))
        return cls(
            region=values["AWS_REGION"],
            bucket=values["APP_S3_BUCKET"],
            requests_url=values["APP_SQS_REQUESTS_URL"],
            results_url=values["APP_SQS_RESULTS_URL"],
            operations_table=values["APP_DYNAMODB_TABLE"],
            operation_ttl_seconds=ttl_seconds,
            processing_lease_seconds=lease_seconds,
        )


def _positive_integer(name: str, value: str) -> int:
    try:
        parsed = int(value)
    except ValueError as error:
        raise RuntimeError(f"{name} must be a positive integer") from error
    if parsed <= 0:
        raise RuntimeError(f"{name} must be a positive integer")
    return parsed


class AwsExtractionWorker:
    """Consumes one SQS request at a time and acknowledges only after publish."""

    def __init__(self, config: AwsRuntimeConfig, s3: Any, sqs: Any, dynamodb: Any, now: Any = time.time) -> None:
        self.config = config
        self.s3 = s3
        self.sqs = sqs
        self.dynamodb = dynamodb
        self.now = now

    @classmethod
    def from_config(cls, config: AwsRuntimeConfig) -> "AwsExtractionWorker":
        import boto3

        return cls(
            config,
            boto3.client("s3", region_name=config.region),
            boto3.client("sqs", region_name=config.region),
            boto3.client("dynamodb", region_name=config.region),
        )

    def process_one_request(self) -> bool:
        messages = self.sqs.receive_message(
            QueueUrl=self.config.requests_url,
            MaxNumberOfMessages=1,
            WaitTimeSeconds=20,
        ).get("Messages", [])
        if not messages:
            return False

        delivery = messages[0]
        request = json.loads(delivery["Body"])
        self._validate_request(request)
        result = self._process(request)
        self.sqs.send_message(QueueUrl=self.config.results_url, MessageBody=json.dumps(result))
        self.sqs.delete_message(QueueUrl=self.config.requests_url, ReceiptHandle=delivery["ReceiptHandle"])
        return True

    def _process(self, request: dict[str, Any]) -> dict[str, Any]:
        revision = request["payload"]["documentRevision"]
        operation_key = f"{request['operationId']}#{revision}"
        now = int(self.now())
        worker_token = uuid.uuid4().hex
        try:
            self.dynamodb.put_item(
                TableName=self.config.operations_table,
                Item={
                    "operationRevision": {"S": operation_key},
                    "status": {"S": "PROCESSING"},
                    "workerToken": {"S": worker_token},
                    "leaseExpiresAt": {"N": str(now + self.config.processing_lease_seconds)},
                    "expiresAt": {"N": str(now + self.config.operation_ttl_seconds)},
                },
                ConditionExpression="attribute_not_exists(operationRevision)",
            )
        except Exception as error:
            response = getattr(error, "response", {})
            code = response.get("Error", {}).get("Code") if isinstance(response, dict) else None
            if code != "ConditionalCheckFailedException":
                raise
            existing = self.dynamodb.get_item(
                TableName=self.config.operations_table,
                Key={"operationRevision": {"S": operation_key}},
                ConsistentRead=True,
            ).get("Item")
            if existing is None:
                raise RuntimeError("Operation record disappeared while handling a duplicate delivery")
            if existing.get("status", {}).get("S") == "COMPLETED":
                return json.loads(existing["resultJson"]["S"])
            lease_expires_at = int(existing.get("leaseExpiresAt", {}).get("N", "0"))
            if lease_expires_at >= now:
                raise RuntimeError("Operation is still being processed; leave the message for retry")
            self.dynamodb.update_item(
                TableName=self.config.operations_table,
                Key={"operationRevision": {"S": operation_key}},
                UpdateExpression="SET workerToken = :token, leaseExpiresAt = :lease",
                ConditionExpression="#status = :processing AND leaseExpiresAt < :now",
                ExpressionAttributeNames={"#status": "status"},
                ExpressionAttributeValues={
                    ":token": {"S": worker_token},
                    ":lease": {"N": str(now + self.config.processing_lease_seconds)},
                    ":processing": {"S": "PROCESSING"},
                    ":now": {"N": str(now)},
                },
            )
        key = request["payload"]["s3ObjectKey"]
        content = self.s3.get_object(Bucket=self.config.bucket, Key=key)["Body"].read()
        result = ExtractionService(InMemoryObjectStore({key: content})).process(request)
        self.dynamodb.update_item(
            TableName=self.config.operations_table,
            Key={"operationRevision": {"S": operation_key}},
            UpdateExpression="SET #status = :completed, resultJson = :result, expiresAt = :expires",
            ConditionExpression="workerToken = :token",
            ExpressionAttributeNames={"#status": "status"},
            ExpressionAttributeValues={
                ":token": {"S": worker_token},
                ":completed": {"S": "COMPLETED"},
                ":result": {"S": json.dumps(result, separators=(",", ":"), sort_keys=True)},
                ":expires": {"N": str(now + self.config.operation_ttl_seconds)},
            },
        )
        return result

    @staticmethod
    def _validate_request(request: Any) -> None:
        if not isinstance(request, dict):
            raise ValueError("SQS body must be a JSON object")
        required_strings = ("messageId", "proposalId", "operationId")
        if request.get("schemaVersion") != "1":
            raise ValueError("Unsupported schemaVersion")
        if request.get("type") != "EXTRACTION_REQUESTED":
            raise ValueError("Expected EXTRACTION_REQUESTED message type")
        if any(not isinstance(request.get(name), str) or not request[name] for name in required_strings):
            raise ValueError("Message envelope has missing required identifiers")
        payload = request.get("payload")
        if not isinstance(payload, dict):
            raise ValueError("Message payload must be an object")
        if not isinstance(payload.get("s3ObjectKey"), str) or not payload["s3ObjectKey"]:
            raise ValueError("EXTRACTION_REQUESTED requires a non-empty s3ObjectKey")
        revision = payload.get("documentRevision")
        if not isinstance(revision, int) or isinstance(revision, bool) or revision < 1:
            raise ValueError("EXTRACTION_REQUESTED requires documentRevision >= 1")


def main() -> None:
    logging.basicConfig(level=os.getenv("LOG_LEVEL", "INFO"), format="%(asctime)s %(levelname)s %(name)s %(message)s")
    worker = AwsExtractionWorker.from_config(AwsRuntimeConfig.from_environment())
    while True:
        if not worker.process_one_request():
            time.sleep(1)


if __name__ == "__main__":
    main()
