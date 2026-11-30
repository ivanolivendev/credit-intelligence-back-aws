import json
import os
import sys
import unittest
from pathlib import Path
from typing import ClassVar
from unittest.mock import patch

from opentelemetry.context import get_current
from opentelemetry.trace import (
    NonRecordingSpan,
    SpanContext,
    TraceFlags,
    TraceState,
    get_current_span,
    set_span_in_context,
)

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "backend-python" / "src"))


class AwsRuntimeConfigTest(unittest.TestCase):
    def test_reads_only_explicit_resource_configuration(self) -> None:
        from intelligence.aws_runtime import AwsRuntimeConfig

        with patch.dict(
            os.environ,
            {
                "AWS_REGION": "us-east-2",
                "APP_S3_BUCKET": "synthetic-bucket",
                "APP_SQS_REQUESTS_URL": "https://sqs.us-east-2.amazonaws.com/123/requests",
                "APP_SQS_RESULTS_URL": "https://sqs.us-east-2.amazonaws.com/123/results",
                "APP_DYNAMODB_TABLE": "synthetic-operations",
                "APP_BEDROCK_MODEL_ID": "us.amazon.nova-micro-v1:0",
            },
            clear=True,
        ):
            config = AwsRuntimeConfig.from_environment()

        self.assertEqual("us-east-2", config.region)
        self.assertEqual("synthetic-bucket", config.bucket)
        self.assertEqual("synthetic-operations", config.operations_table)
        self.assertEqual("us.amazon.nova-micro-v1:0", config.bedrock_model_id)

    def test_rejects_missing_resource_configuration(self) -> None:
        from intelligence.aws_runtime import AwsRuntimeConfig

        with patch.dict(os.environ, {"AWS_REGION": "us-east-2"}, clear=True), self.assertRaisesRegex(
            RuntimeError, "APP_S3_BUCKET"
        ):
            AwsRuntimeConfig.from_environment()


class AwsMessageTracePropagationTest(unittest.TestCase):
    def test_trace_context_round_trips_through_sqs_message_attributes(self) -> None:
        from intelligence.aws_runtime import (
            _extract_message_context,
            _trace_message_attributes,
        )

        remote_span = SpanContext(
            trace_id=int("0123456789abcdef0123456789abcdef", 16),
            span_id=int("0123456789abcdef", 16),
            is_remote=True,
            trace_flags=TraceFlags(TraceFlags.SAMPLED),
            trace_state=TraceState(),
        )
        parent = set_span_in_context(NonRecordingSpan(remote_span), get_current())

        attributes = _trace_message_attributes(parent)
        child_context = _extract_message_context({"MessageAttributes": attributes})

        self.assertEqual("traceparent", next(iter(attributes)))
        self.assertEqual(remote_span.trace_id, get_current_span(child_context).get_span_context().trace_id)
        self.assertEqual(remote_span.span_id, get_current_span(child_context).get_span_context().span_id)

    def test_worker_provider_exports_sampled_span_with_xray_resource(self) -> None:
        from intelligence.aws_runtime import create_tracer_provider
        from opentelemetry.sdk.trace.export.in_memory_span_exporter import (
            InMemorySpanExporter,
        )

        exporter = InMemorySpanExporter()
        provider = create_tracer_provider("http://127.0.0.1:4317", "intelligence-worker", exporter)
        try:
            with provider.get_tracer("test").start_as_current_span("intelligence.worker.process"):
                pass
            self.assertTrue(provider.force_flush(timeout_millis=5_000))
            spans = exporter.get_finished_spans()
        finally:
            provider.shutdown()

        self.assertEqual(1, len(spans))
        self.assertEqual("intelligence-worker", spans[0].resource.attributes["service.name"])
        self.assertEqual("credit-intelligence", spans[0].resource.attributes["service.namespace"])
        self.assertTrue(spans[0].context.trace_flags.sampled)


class ConditionalCheckFailed(Exception):
    response: ClassVar[dict] = {"Error": {"Code": "ConditionalCheckFailedException"}}


class FakeSqs:
    def __init__(self, deliveries: list[dict]) -> None:
        self.deliveries = deliveries
        self.sent: list[dict] = []
        self.deleted: list[dict] = []

    def receive_message(self, **_kwargs):
        return {"Messages": self.deliveries.pop(0) if self.deliveries else []}

    def send_message(self, **kwargs):
        self.sent.append(kwargs)

    def delete_message(self, **kwargs):
        self.deleted.append(kwargs)


class FailingResultSqs(FakeSqs):
    def send_message(self, **kwargs):
        if kwargs["QueueUrl"] == "results":
            raise RuntimeError("synthetic result queue outage")
        super().send_message(**kwargs)


class FakeS3:
    def __init__(self) -> None:
        self.reads = 0

    def get_object(self, **_kwargs):
        self.reads += 1

        class Body:
            @staticmethod
            def read():
                return b"%PDF-1.4\nMonthly income: 4000\nExpenses: 1000"

        return {"Body": Body()}


class FakeDynamo:
    def __init__(self) -> None:
        self.item: dict | None = None

    def put_item(self, **kwargs):
        if self.item is not None:
            raise ConditionalCheckFailed()
        self.item = kwargs["Item"].copy()

    def get_item(self, **_kwargs):
        return {"Item": self.item.copy()} if self.item else {}

    def update_item(self, **kwargs):
        token = kwargs["ExpressionAttributeValues"]
        self.item.update(
            {
                "status": token[":completed"],
                "resultJson": token[":result"],
                "expiresAt": token[":expires"],
            }
        )


class FakeBedrock:
    def __init__(self, error: Exception | None = None) -> None:
        self.calls: list[dict] = []
        self.error = error

    def converse(self, **kwargs):
        self.calls.append(kwargs)
        if self.error:
            raise self.error
        return {"output": {"message": {"content": [{"text": "Capacity is positive; this explanation is not a decision."}]}}}


class AwsExtractionWorkerTest(unittest.TestCase):
    def setUp(self) -> None:
        from intelligence.aws_runtime import AwsRuntimeConfig

        self.config = AwsRuntimeConfig(
            region="us-east-2",
            bucket="synthetic-bucket",
            requests_url="requests",
            results_url="results",
            operations_table="operations",
            bedrock_model_id="us.amazon.nova-micro-v1:0",
        )
        self.request = {
            "schemaVersion": "1",
            "messageId": "request-1",
            "proposalId": "proposal-1",
            "operationId": "operation-1",
            "correlationId": "correlation-1",
            "type": "EXTRACTION_REQUESTED",
            "payload": {"documentRevision": 1, "s3ObjectKey": "proposal-1/document.pdf"},
        }

    def _delivery(self, receipt: str) -> list[dict]:
        return [{"Body": json.dumps(self.request), "ReceiptHandle": receipt}]

    def test_persists_ttl_and_reuses_completed_result_after_redelivery(self) -> None:
        from intelligence.aws_runtime import AwsExtractionWorker
        from prometheus_client import REGISTRY

        dynamodb = FakeDynamo()
        s3 = FakeS3()
        sqs = FakeSqs([self._delivery("first"), self._delivery("redelivery")])
        worker = AwsExtractionWorker(self.config, s3, sqs, dynamodb, now=lambda: 1_000)

        before = REGISTRY.get_sample_value(
            "intelligence_worker_messages_total",
            {"message_type": "EXTRACTION_REQUESTED", "outcome": "success"},
        ) or 0
        self.assertTrue(worker.process_one_request())
        self.assertTrue(worker.process_one_request())

        self.assertEqual(1, s3.reads)
        self.assertEqual({"N": "87400"}, dynamodb.item["expiresAt"])
        self.assertEqual({"S": "COMPLETED"}, dynamodb.item["status"])
        self.assertEqual(2, len(sqs.sent))
        self.assertEqual(json.loads(sqs.sent[0]["MessageBody"]), json.loads(sqs.sent[1]["MessageBody"]))
        self.assertEqual(2, len(sqs.deleted))
        after = REGISTRY.get_sample_value(
            "intelligence_worker_messages_total",
            {"message_type": "EXTRACTION_REQUESTED", "outcome": "success"},
        )
        self.assertEqual(before + 2, after)

    def test_rejects_invalid_contract_before_accessing_aws_resources(self) -> None:
        from intelligence.aws_runtime import AwsExtractionWorker

        invalid = self.request | {"type": "UNEXPECTED"}
        dynamodb = FakeDynamo()
        s3 = FakeS3()
        sqs = FakeSqs([[{"Body": json.dumps(invalid), "ReceiptHandle": "invalid"}]])
        worker = AwsExtractionWorker(self.config, s3, sqs, dynamodb, now=lambda: 1_000)

        with self.assertRaisesRegex(ValueError, "EXTRACTION_REQUESTED"):
            worker.process_one_request()

        self.assertIsNone(dynamodb.item)
        self.assertEqual(0, s3.reads)
        self.assertEqual([], sqs.sent)
        self.assertEqual([], sqs.deleted)

    def test_keeps_delivery_unacknowledged_when_result_publish_fails(self) -> None:
        from intelligence.aws_runtime import AwsExtractionWorker

        sqs = FailingResultSqs([self._delivery("publish-failure")])
        worker = AwsExtractionWorker(self.config, FakeS3(), sqs, FakeDynamo(), now=lambda: 1_000)

        with self.assertRaisesRegex(RuntimeError, "result queue outage"):
            worker.process_one_request()

        self.assertEqual([], sqs.deleted)

    def test_processes_ai_analysis_request_and_publishes_explanation_without_decision(self) -> None:
        from intelligence.aws_runtime import AwsExtractionWorker

        request = self.request | {
            "type": "AI_ANALYSIS_REQUESTED",
            "operationId": "explain-operation-1",
            "payload": {"capacity": 3000.0, "debtToIncomeRatio": 0.36},
        }
        bedrock = FakeBedrock()
        dynamodb = FakeDynamo()
        sqs = FakeSqs([[{"Body": json.dumps(request), "ReceiptHandle": "ai-receipt"}]])
        s3 = FakeS3()
        worker = AwsExtractionWorker(self.config, s3, sqs, dynamodb, now=lambda: 1_000, bedrock=bedrock)

        self.assertTrue(worker.process_one_request())

        result = json.loads(sqs.sent[0]["MessageBody"])
        self.assertEqual("AI_ANALYSIS_RESULT", result["type"])
        self.assertEqual("SUCCESS", result["payload"]["status"])
        self.assertIn("not a decision", result["payload"]["explanation"])
        self.assertNotIn("decision", result["payload"])
        self.assertEqual(0, s3.reads)
        self.assertEqual(1, len(sqs.deleted))

    def test_reuses_completed_ai_explanation_after_redelivery(self) -> None:
        from intelligence.aws_runtime import AwsExtractionWorker

        request = self.request | {
            "type": "AI_ANALYSIS_REQUESTED",
            "operationId": "explain-operation-1",
            "payload": {"capacity": 3000.0, "debtToIncomeRatio": 0.36},
        }
        bedrock = FakeBedrock()
        dynamodb = FakeDynamo()
        deliveries = [[{"Body": json.dumps(request), "ReceiptHandle": "first"}], [{"Body": json.dumps(request), "ReceiptHandle": "retry"}]]
        sqs = FakeSqs(deliveries)
        worker = AwsExtractionWorker(self.config, FakeS3(), sqs, dynamodb, now=lambda: 1_000, bedrock=bedrock)

        worker.process_one_request()
        worker.process_one_request()

        self.assertEqual(1, len(bedrock.calls))
        self.assertEqual(2, len(sqs.sent))
        self.assertEqual(json.loads(sqs.sent[0]["MessageBody"]), json.loads(sqs.sent[1]["MessageBody"]))

    def test_model_error_returns_safe_unavailable_result_without_leaking_details(self) -> None:
        from intelligence.aws_runtime import AwsExtractionWorker

        request = self.request | {
            "type": "AI_ANALYSIS_REQUESTED",
            "operationId": "explain-operation-failure",
            "payload": {"capacity": 3000.0, "debtToIncomeRatio": 0.36},
        }
        sqs = FakeSqs([[{"Body": json.dumps(request), "ReceiptHandle": "failure"}]])
        worker = AwsExtractionWorker(
            self.config,
            FakeS3(),
            sqs,
            FakeDynamo(),
            now=lambda: 1_000,
            bedrock=FakeBedrock(RuntimeError("sensitive upstream detail")),
        )

        worker.process_one_request()

        result = json.loads(sqs.sent[0]["MessageBody"])
        self.assertEqual({"status": "FAILURE", "errorCode": "EXPLANATION_UNAVAILABLE"}, result["payload"])
        self.assertNotIn("sensitive", sqs.sent[0]["MessageBody"])


class ZAwsWorkerTelemetryIntegrationTest(unittest.TestCase):
    def test_configured_provider_exports_real_worker_processing_span(self) -> None:
        from intelligence.aws_runtime import (
            AwsExtractionWorker,
            AwsRuntimeConfig,
            configure_telemetry,
        )
        from opentelemetry.sdk.trace.export.in_memory_span_exporter import (
            InMemorySpanExporter,
        )

        exporter = InMemorySpanExporter()
        config = AwsRuntimeConfig(
            region="us-east-2",
            bucket="synthetic-bucket",
            requests_url="requests",
            results_url="results",
            operations_table="operations",
        )
        request = {
            "schemaVersion": "1",
            "messageId": "request-trace",
            "proposalId": "proposal-trace",
            "operationId": "operation-trace",
            "correlationId": "correlation-trace",
            "type": "EXTRACTION_REQUESTED",
            "payload": {"documentRevision": 1, "s3ObjectKey": "proposal-trace/document.pdf"},
        }
        worker = AwsExtractionWorker(
            config,
            FakeS3(),
            FakeSqs([[{"Body": json.dumps(request), "ReceiptHandle": "trace"}]]),
            FakeDynamo(),
            now=lambda: 1_000,
        )

        with patch.dict(
            os.environ,
            {
                "OTEL_EXPORTER_OTLP_ENDPOINT": "http://127.0.0.1:4317",
                "OTEL_SERVICE_NAME": "intelligence-worker",
            },
        ), patch("opentelemetry.instrumentation.botocore.BotocoreInstrumentor.instrument"):
            provider = configure_telemetry(exporter)
            self.assertIsNotNone(provider)
            try:
                self.assertTrue(worker.process_one_request())
                self.assertTrue(provider.force_flush(timeout_millis=5_000))
                spans = exporter.get_finished_spans()
            finally:
                provider.shutdown()

        worker_span = next(span for span in spans if span.name == "intelligence.worker.process")
        self.assertEqual("intelligence-worker", worker_span.resource.attributes["service.name"])
        self.assertTrue(worker_span.context.trace_flags.sampled)
