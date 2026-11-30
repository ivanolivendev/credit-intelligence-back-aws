"""LocalStack-compatible S3/SQS/DynamoDB extraction worker for the vertical slice."""

from __future__ import annotations

import json
import time
import uuid
from pathlib import Path

import boto3
from botocore.exceptions import ClientError

from intelligence.service import ExtractionService, InMemoryObjectStore


class LocalStackExtractionWorker:
    bucket = "credit-intelligence-documents"
    requests = "intelligence-requests"
    results = "intelligence-results"
    requests_dlq = "intelligence-requests-dlq"
    results_dlq = "intelligence-results-dlq"
    table = "intelligence-operations"

    def __init__(self, endpoint_url: str) -> None:
        kwargs = {"endpoint_url": endpoint_url, "region_name": "us-east-1", "aws_access_key_id": "test", "aws_secret_access_key": "test"}
        self.s3 = boto3.client("s3", **kwargs)
        self.sqs = boto3.client("sqs", **kwargs)
        self.ddb = boto3.client("dynamodb", **kwargs)

    def run_fixture_flow(self, fixture: Path) -> dict:
        self._ensure_resources()
        proposal_id = f"proposal-{uuid.uuid4()}"
        operation_id = f"extract-{proposal_id}-r1"
        key = f"proposals/{proposal_id}/document.pdf"
        self.s3.put_object(Bucket=self.bucket, Key=key, Body=fixture.read_bytes(), ContentType="application/pdf")
        request = {"schemaVersion": "1", "messageId": str(uuid.uuid4()), "proposalId": proposal_id, "operationId": operation_id, "correlationId": operation_id, "type": "EXTRACTION_REQUESTED", "payload": {"s3ObjectKey": key, "documentRevision": 1}}
        self.sqs.send_message(QueueUrl=self._queue_url(self.requests), MessageBody=json.dumps(request))
        message = self.sqs.receive_message(QueueUrl=self._queue_url(self.requests), MaxNumberOfMessages=1, WaitTimeSeconds=1)["Messages"][0]
        result = self._process(json.loads(message["Body"]))
        self.sqs.send_message(QueueUrl=self._queue_url(self.results), MessageBody=json.dumps(result))
        self.sqs.delete_message(QueueUrl=self._queue_url(self.requests), ReceiptHandle=message["ReceiptHandle"])
        received = self.sqs.receive_message(QueueUrl=self._queue_url(self.results), MaxNumberOfMessages=1, WaitTimeSeconds=1)["Messages"][0]
        self.sqs.delete_message(QueueUrl=self._queue_url(self.results), ReceiptHandle=received["ReceiptHandle"])
        return json.loads(received["Body"])

    def process_one_request(self) -> dict | None:
        """Consume one durable request and acknowledge it only after storing/publishing its result."""
        self._ensure_resources()
        message = self.sqs.receive_message(QueueUrl=self._queue_url(self.requests), MaxNumberOfMessages=1, WaitTimeSeconds=1).get("Messages", [])
        if not message:
            return None
        delivery = message[0]
        result = self._process(json.loads(delivery["Body"]))
        self.sqs.send_message(QueueUrl=self._queue_url(self.results), MessageBody=json.dumps(result))
        self.sqs.delete_message(QueueUrl=self._queue_url(self.requests), ReceiptHandle=delivery["ReceiptHandle"])
        return result

    def _process(self, request: dict) -> dict:
        revision = request["payload"]["documentRevision"]
        operation_key = f"{request['operationId']}#{revision}"
        try:
            self.ddb.put_item(TableName=self.table, Item={"operationRevision": {"S": operation_key}}, ConditionExpression="attribute_not_exists(operationRevision)")
        except ClientError as error:
            if error.response["Error"]["Code"] != "ConditionalCheckFailedException":
                raise
        content = self.s3.get_object(Bucket=self.bucket, Key=request["payload"]["s3ObjectKey"])["Body"].read()
        objects = InMemoryObjectStore({request["payload"]["s3ObjectKey"]: content})
        return ExtractionService(objects).process(request)

    def _ensure_resources(self) -> None:
        try:
            self.s3.create_bucket(Bucket=self.bucket)
        except ClientError as error:
            if error.response["Error"]["Code"] not in {"BucketAlreadyOwnedByYou", "BucketAlreadyExists"}:
                raise
        request_dlq = self.sqs.create_queue(QueueName=self.requests_dlq)["QueueUrl"]
        result_dlq = self.sqs.create_queue(QueueName=self.results_dlq)["QueueUrl"]
        for queue, dlq in ((self.requests, request_dlq), (self.results, result_dlq)):
            dlq_arn = self.sqs.get_queue_attributes(QueueUrl=dlq, AttributeNames=["QueueArn"])["Attributes"]["QueueArn"]
            self.sqs.create_queue(QueueName=queue, Attributes={"RedrivePolicy": json.dumps({"deadLetterTargetArn": dlq_arn, "maxReceiveCount": "3"})})
        try:
            self.ddb.create_table(TableName=self.table, KeySchema=[{"AttributeName": "operationRevision", "KeyType": "HASH"}], AttributeDefinitions=[{"AttributeName": "operationRevision", "AttributeType": "S"}], BillingMode="PAY_PER_REQUEST")
        except ClientError as error:
            if error.response["Error"]["Code"] != "ResourceInUseException":
                raise
        for _ in range(20):
            if self.ddb.describe_table(TableName=self.table)["Table"]["TableStatus"] == "ACTIVE":
                return
            time.sleep(0.1)
        raise RuntimeError("DynamoDB table did not become active")

    def _queue_url(self, queue: str) -> str:
        return self.sqs.get_queue_url(QueueName=queue)["QueueUrl"]
