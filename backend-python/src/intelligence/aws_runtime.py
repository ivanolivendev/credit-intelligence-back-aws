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

from botocore.exceptions import BotoCoreError
from opentelemetry import propagate, trace
from opentelemetry.context import Context
from opentelemetry.trace.propagation.tracecontext import TraceContextTextMapPropagator
from prometheus_client import Counter, Histogram, start_http_server

from intelligence.service import ExtractionService, InMemoryObjectStore

LOGGER = logging.getLogger(__name__)
WORKER_MESSAGES = Counter(
    "intelligence_worker_messages_total",
    "Messages handled by the Intelligence Service worker",
    ("message_type", "outcome"),
)
WORKER_DURATION = Histogram(
    "intelligence_worker_message_duration_seconds",
    "Worker message processing duration in seconds",
    ("message_type",),
)
TRACE_CONTEXT_PROPAGATOR = TraceContextTextMapPropagator()


def _extract_message_context(message: dict[str, Any]) -> Context:
    attributes = message.get("MessageAttributes", {})
    carrier = {
        name.lower(): value["StringValue"]
        for name, value in attributes.items()
        if name.lower() in {"traceparent", "tracestate"} and isinstance(value, dict) and "StringValue" in value
    }
    return propagate.extract(carrier)


def _trace_message_attributes(context: Context | None = None) -> dict[str, dict[str, str]]:
    carrier: dict[str, str] = {}
    TRACE_CONTEXT_PROPAGATOR.inject(carrier, context=context)
    return {name: {"DataType": "String", "StringValue": value} for name, value in carrier.items()}


def create_tracer_provider(endpoint: str, service_name: str, span_exporter: Any | None = None) -> Any:
    """Build an explicit X-Ray-compatible provider for the worker process."""
    from opentelemetry.exporter.otlp.proto.grpc.trace_exporter import OTLPSpanExporter
    from opentelemetry.sdk.extension.aws.trace import AwsXRayIdGenerator
    from opentelemetry.sdk.resources import Resource
    from opentelemetry.sdk.trace import TracerProvider
    from opentelemetry.sdk.trace.export import BatchSpanProcessor
    from opentelemetry.sdk.trace.sampling import ALWAYS_ON

    exporter = span_exporter or OTLPSpanExporter(endpoint=endpoint)
    provider = TracerProvider(
        id_generator=AwsXRayIdGenerator(),
        resource=Resource.create(
            {
                "service.name": service_name,
                "service.namespace": "credit-intelligence",
                "deployment.environment": "poc",
            }
        ),
        sampler=ALWAYS_ON,
    )
    provider.add_span_processor(BatchSpanProcessor(exporter))
    return provider


def configure_telemetry(span_exporter: Any | None = None) -> Any | None:
    """Initialize explicit OTLP tracing only when an endpoint is configured."""
    endpoint = os.getenv("OTEL_EXPORTER_OTLP_ENDPOINT", "").strip()
    if not endpoint:
        return None

    from opentelemetry import propagate, trace
    from opentelemetry.instrumentation.botocore import BotocoreInstrumentor
    from opentelemetry.propagators.aws import AwsXRayPropagator
    from opentelemetry.propagators.composite import CompositePropagator
    from opentelemetry.trace.propagation.tracecontext import TraceContextTextMapPropagator

    service_name = os.getenv("OTEL_SERVICE_NAME", "intelligence-worker").strip() or "intelligence-worker"
    provider = create_tracer_provider(endpoint, service_name, span_exporter)
    trace.set_tracer_provider(provider)
    propagate.set_global_textmap(
        CompositePropagator([TraceContextTextMapPropagator(), AwsXRayPropagator()])
    )
    BotocoreInstrumentor().instrument(tracer_provider=provider)
    LOGGER.info("OpenTelemetry tracing configured for service %s", service_name)
    return provider


@dataclass(frozen=True)
class AwsRuntimeConfig:
    region: str
    bucket: str
    requests_url: str
    results_url: str
    operations_table: str
    bedrock_model_id: str = ""
    operation_ttl_seconds: int = 86400
    processing_lease_seconds: int = 120

    @classmethod
    def from_environment(cls) -> AwsRuntimeConfig:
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
            bedrock_model_id=os.getenv("APP_BEDROCK_MODEL_ID", "").strip(),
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

    def __init__(
        self,
        config: AwsRuntimeConfig,
        s3: Any,
        sqs: Any,
        dynamodb: Any,
        now: Any = time.time,
        bedrock: Any | None = None,
    ) -> None:
        self.config = config
        self.s3 = s3
        self.sqs = sqs
        self.dynamodb = dynamodb
        self.now = now
        self.bedrock = bedrock

    @classmethod
    def from_config(cls, config: AwsRuntimeConfig) -> AwsExtractionWorker:
        import boto3

        bedrock = boto3.client("bedrock-runtime", region_name=config.region) if config.bedrock_model_id else None
        return cls(
            config,
            boto3.client("s3", region_name=config.region),
            boto3.client("sqs", region_name=config.region),
            boto3.client("dynamodb", region_name=config.region),
            bedrock=bedrock,
        )

    def process_one_request(self) -> bool:
        messages = self.sqs.receive_message(
            QueueUrl=self.config.requests_url,
            MaxNumberOfMessages=1,
            WaitTimeSeconds=20,
            MessageAttributeNames=["All"],
        ).get("Messages", [])
        if not messages:
            return False

        delivery = messages[0]
        with trace.get_tracer(__name__).start_as_current_span(
            "intelligence.worker.process",
            context=_extract_message_context(delivery),
            attributes={"messaging.system": "aws_sqs", "messaging.operation": "process"},
        ):
            return self._process_delivery(delivery)

    def _process_delivery(self, delivery: dict[str, Any]) -> bool:
        started = time.perf_counter()
        request: Any = None
        outcome = "retry"
        message_type = "unknown"
        try:
            request = json.loads(delivery["Body"])
            if isinstance(request, dict) and request.get("type") in {"EXTRACTION_REQUESTED", "AI_ANALYSIS_REQUESTED"}:
                message_type = request["type"]
            self._validate_request(request)
            result = self._process(request)
            send_result: dict[str, Any] = {"QueueUrl": self.config.results_url, "MessageBody": json.dumps(result)}
            message_attributes = _trace_message_attributes()
            if message_attributes:
                send_result["MessageAttributes"] = message_attributes
            self.sqs.send_message(**send_result)
            self.sqs.delete_message(QueueUrl=self.config.requests_url, ReceiptHandle=delivery["ReceiptHandle"])
            outcome = "success"
        except Exception:
            WORKER_MESSAGES.labels(message_type, outcome).inc()
            WORKER_DURATION.labels(message_type).observe(time.perf_counter() - started)
            raise
        WORKER_MESSAGES.labels(message_type, outcome).inc()
        WORKER_DURATION.labels(message_type).observe(time.perf_counter() - started)
        return True

    def _process(self, request: dict[str, Any]) -> dict[str, Any]:
        revision = request["payload"].get("documentRevision", 1)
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
        if request["type"] == "EXTRACTION_REQUESTED":
            key = request["payload"]["s3ObjectKey"]
            content = self.s3.get_object(Bucket=self.config.bucket, Key=key)["Body"].read()
            result = ExtractionService(InMemoryObjectStore({key: content})).process(request)
        else:
            from intelligence.bedrock import BedrockExplainer

            try:
                if self.bedrock is None or not self.config.bedrock_model_id:
                    raise RuntimeError("Bedrock model is not configured")
                explanation = BedrockExplainer(self.bedrock, self.config.bedrock_model_id).explain(request["payload"])
                payload = {"status": "SUCCESS", "explanation": explanation}
            except (BotoCoreError, KeyError, RuntimeError, TypeError, ValueError) as error:
                LOGGER.warning("Bedrock explanation unavailable: %s", type(error).__name__)
                payload = {"status": "FAILURE", "errorCode": "EXPLANATION_UNAVAILABLE"}
            result = {
                "schemaVersion": "1",
                "messageId": f"result-{request['operationId']}",
                "proposalId": request["proposalId"],
                "operationId": request["operationId"],
                "correlationId": request["correlationId"],
                "type": "AI_ANALYSIS_RESULT",
                "payload": payload,
            }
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
            raise TypeError("SQS body must be a JSON object")
        required_strings = ("messageId", "proposalId", "operationId", "correlationId")
        if request.get("schemaVersion") != "1":
            raise ValueError("Unsupported schemaVersion")
        message_type = request.get("type")
        if message_type not in {"EXTRACTION_REQUESTED", "AI_ANALYSIS_REQUESTED"}:
            raise ValueError("Expected EXTRACTION_REQUESTED or AI_ANALYSIS_REQUESTED message type")
        if any(not isinstance(request.get(name), str) or not request[name] for name in required_strings):
            raise ValueError("Message envelope has missing required identifiers")
        payload = request.get("payload")
        if not isinstance(payload, dict):
            raise TypeError("Message payload must be an object")
        if message_type == "EXTRACTION_REQUESTED":
            if not isinstance(payload.get("s3ObjectKey"), str) or not payload["s3ObjectKey"]:
                raise ValueError("EXTRACTION_REQUESTED requires a non-empty s3ObjectKey")
            revision = payload.get("documentRevision")
            if not isinstance(revision, int) or isinstance(revision, bool) or revision < 1:
                raise ValueError("EXTRACTION_REQUESTED requires documentRevision >= 1")
        else:
            import math

            if set(payload) != {"capacity", "debtToIncomeRatio"}:
                raise ValueError("AI_ANALYSIS_REQUESTED requires only capacity and debtToIncomeRatio")
            for field in ("capacity", "debtToIncomeRatio"):
                value = payload.get(field)
                if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
                    raise ValueError(f"AI_ANALYSIS_REQUESTED requires numeric {field}")
            if payload["debtToIncomeRatio"] < 0:
                raise ValueError("AI_ANALYSIS_REQUESTED requires debtToIncomeRatio >= 0")


def main() -> None:
    logging.basicConfig(level=os.getenv("LOG_LEVEL", "INFO"), format="%(asctime)s %(levelname)s %(name)s %(message)s")
    metrics_port = _positive_integer("APP_METRICS_PORT", os.getenv("APP_METRICS_PORT", "9464"))
    start_http_server(metrics_port, addr="0.0.0.0")
    LOGGER.info("Prometheus metrics exporter listening on port %s", metrics_port)
    tracer_provider = configure_telemetry()
    worker = AwsExtractionWorker.from_config(AwsRuntimeConfig.from_environment())
    try:
        while True:
            if worker.process_one_request():
                if tracer_provider and not tracer_provider.force_flush(timeout_millis=10_000):
                    LOGGER.warning("OpenTelemetry trace flush did not complete before timeout")
            else:
                time.sleep(1)
    finally:
        if tracer_provider:
            tracer_provider.shutdown()


if __name__ == "__main__":
    main()
