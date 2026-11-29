import json
import sys
import unittest
from pathlib import Path
from unittest.mock import Mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "backend-python" / "src"))


class LocalStackWorkerTest(unittest.TestCase):
    def _worker(self):
        from intelligence.aws_worker import LocalStackExtractionWorker

        worker = LocalStackExtractionWorker.__new__(LocalStackExtractionWorker)
        worker._ensure_resources = Mock()
        worker._queue_url = Mock(side_effect=lambda queue: queue)
        worker.sqs = Mock()
        return worker

    def test_returns_none_without_acknowledging_when_queue_is_empty(self) -> None:
        worker = self._worker()
        worker.sqs.receive_message.return_value = {}

        self.assertIsNone(worker.process_one_request())

        worker.sqs.delete_message.assert_not_called()

    def test_publishes_result_before_acknowledging_request(self) -> None:
        worker = self._worker()
        request = {"proposalId": "synthetic-1", "operationId": "extract-synthetic-1-r1", "payload": {"documentRevision": 1}}
        worker.sqs.receive_message.return_value = {"Messages": [{"Body": json.dumps(request), "ReceiptHandle": "receipt-1"}]}
        worker._process = Mock(return_value={"payload": {"status": "SUCCESS"}})

        self.assertEqual({"payload": {"status": "SUCCESS"}}, worker.process_one_request())

        self.assertEqual(worker.results, worker.sqs.send_message.call_args.kwargs["QueueUrl"])
        self.assertEqual(worker.requests, worker.sqs.delete_message.call_args.kwargs["QueueUrl"])

    def test_does_not_acknowledge_request_when_result_publish_fails(self) -> None:
        worker = self._worker()
        worker.sqs.receive_message.return_value = {"Messages": [{"Body": "{}", "ReceiptHandle": "receipt-1"}]}
        worker._process = Mock(return_value={"payload": {"status": "SUCCESS"}})
        worker.sqs.send_message.side_effect = RuntimeError("synthetic publish outage")

        with self.assertRaisesRegex(RuntimeError, "publish outage"):
            worker.process_one_request()

        worker.sqs.delete_message.assert_not_called()
