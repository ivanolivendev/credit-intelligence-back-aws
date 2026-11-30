import sys
import unittest
from pathlib import Path

from fastapi.testclient import TestClient

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "backend-python" / "src"))


class IntelligenceApiTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        from intelligence.api import app

        cls.client = TestClient(app)

    def test_reports_health_without_sensitive_details(self) -> None:
        response = self.client.get("/health")

        self.assertEqual(200, response.status_code)
        self.assertEqual({"status": "UP"}, response.json())

    def test_exposes_prometheus_metrics_and_propagates_correlation_id(self) -> None:
        traceparent = "00-0123456789abcdef0123456789abcdef-0123456789abcdef-01"
        response = self.client.get("/health", headers={"X-Correlation-Id": "synthetic-operation-1", "traceparent": traceparent})
        metrics = self.client.get("/metrics")

        self.assertEqual("synthetic-operation-1", response.headers["X-Correlation-Id"])
        self.assertEqual(traceparent, response.headers["traceparent"])
        self.assertEqual(200, metrics.status_code)
        self.assertIn("intelligence_http_requests_total", metrics.text)
        self.assertIn("intelligence_http_request_duration_seconds", metrics.text)

    def test_rejects_malformed_extraction_request(self) -> None:
        response = self.client.post("/local/extractions", json={"proposalId": "synthetic-1"})

        self.assertEqual(400, response.status_code)
        self.assertEqual({"detail": "invalid extraction request"}, response.json())

    def test_returns_permanent_failure_for_missing_synthetic_document(self) -> None:
        response = self.client.post(
            "/local/extractions",
            json={
                "proposalId": "synthetic-1",
                "operationId": "extract-synthetic-1-r1",
                "correlationId": "synthetic-operation-1",
                "payload": {"s3ObjectKey": "proposals/missing.pdf", "documentRevision": 1},
            },
        )

        self.assertEqual(200, response.status_code)
        self.assertEqual("DOCUMENT_NOT_FOUND", response.json()["payload"]["errorCode"])


if __name__ == "__main__":
    unittest.main()
