import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "backend-python" / "src"))


class LocalExtractionTest(unittest.TestCase):
    def test_extraction_is_idempotent_by_operation_and_revision(self):
        from intelligence.service import ExtractionService, InMemoryObjectStore

        objects = InMemoryObjectStore()
        objects.put("proposals/p-1/document.pdf", (ROOT / "contracts" / "fixtures" / "synthetic-credit-application.pdf").read_bytes())
        service = ExtractionService(objects)
        request = {"proposalId": "p-1", "operationId": "extract-p-1-r1", "correlationId": "correlation-p-1", "payload": {"s3ObjectKey": "proposals/p-1/document.pdf", "documentRevision": 1}}

        first = service.process(request)
        second = service.process(request)

        self.assertEqual("SUCCESS", first["payload"]["status"])
        self.assertEqual(5000, first["payload"]["monthlyIncome"])
        self.assertEqual(first, second)
        self.assertEqual(1, service.executions)

    def test_invalid_document_returns_a_permanent_failure(self):
        from intelligence.service import ExtractionService, InMemoryObjectStore

        objects = InMemoryObjectStore()
        objects.put("proposals/p-2/document.pdf", b"not a PDF")
        service = ExtractionService(objects)

        result = service.process({"proposalId": "p-2", "operationId": "extract-p-2-r1", "correlationId": "correlation-p-2", "payload": {"s3ObjectKey": "proposals/p-2/document.pdf", "documentRevision": 1}})

        self.assertEqual({"status": "FAILURE", "errorCode": "INVALID_DOCUMENT"}, result["payload"])


if __name__ == "__main__":
    unittest.main()
