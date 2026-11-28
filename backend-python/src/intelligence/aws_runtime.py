"""AWS-native polling runtime for the synthetic extraction worker.

Resource identifiers are injected by ECS.  Credentials deliberately come only
from the task role through boto3's default provider chain.
"""

from __future__ import annotations

import json
import logging
import os
import time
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
        return cls(
            region=values["AWS_REGION"],
            bucket=values["APP_S3_BUCKET"],
            requests_url=values["APP_SQS_REQUESTS_URL"],
            results_url=values["APP_SQS_RESULTS_URL"],
            operations_table=values["APP_DYNAMODB_TABLE"],
        )


class AwsExtractionWorker:
    """Consumes one SQS request at a time and acknowledges only after publish."""

    def __init__(self, config: AwsRuntimeConfig, s3: Any, sqs: Any, dynamodb: Any) -> None:
        self.config = config
        self.s3 = s3
        self.sqs = sqs
        self.dynamodb = dynamodb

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
        result = self._process(request)
        self.sqs.send_message(QueueUrl=self.config.results_url, MessageBody=json.dumps(result))
        self.sqs.delete_message(QueueUrl=self.config.requests_url, ReceiptHandle=delivery["ReceiptHandle"])
        return True

    def _process(self, request: dict[str, Any]) -> dict[str, Any]:
        revision = request["payload"]["documentRevision"]
        operation_key = f"{request['operationId']}#{revision}"
        try:
            self.dynamodb.put_item(
                TableName=self.config.operations_table,
                Item={"operationRevision": {"S": operation_key}},
                ConditionExpression="attribute_not_exists(operationRevision)",
            )
        except Exception as error:
            response = getattr(error, "response", {})
            code = response.get("Error", {}).get("Code") if isinstance(response, dict) else None
            if code != "ConditionalCheckFailedException":
                raise
        key = request["payload"]["s3ObjectKey"]
        content = self.s3.get_object(Bucket=self.config.bucket, Key=key)["Body"].read()
        return ExtractionService(InMemoryObjectStore({key: content})).process(request)


def main() -> None:
    logging.basicConfig(level=os.getenv("LOG_LEVEL", "INFO"), format="%(asctime)s %(levelname)s %(name)s %(message)s")
    worker = AwsExtractionWorker.from_config(AwsRuntimeConfig.from_environment())
    while True:
        if not worker.process_one_request():
            time.sleep(1)


if __name__ == "__main__":
    main()
