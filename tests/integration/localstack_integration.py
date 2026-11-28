import os
import sys
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "backend-python" / "src"))


class LocalStackFlowTest(unittest.TestCase):
    def test_extraction_worker_moves_result_between_local_aws_services(self):
        from intelligence.aws_worker import LocalStackExtractionWorker

        worker = LocalStackExtractionWorker(os.environ["LOCALSTACK_ENDPOINT"])
        outcome = worker.run_fixture_flow(ROOT / "contracts" / "fixtures" / "synthetic-credit-application.pdf")

        self.assertEqual("SUCCESS", outcome["payload"]["status"])
        self.assertEqual("EXTRACTION_RESULT", outcome["type"])

    def test_request_is_redriven_to_dlq_after_max_receive_count(self):
        from intelligence.aws_worker import LocalStackExtractionWorker

        worker = LocalStackExtractionWorker(os.environ["LOCALSTACK_ENDPOINT"])
        worker._ensure_resources()
        queue = worker._queue_url(worker.requests)
        worker.sqs.send_message(QueueUrl=queue, MessageBody="invalid-json")
        for _ in range(3):
            message = worker.sqs.receive_message(QueueUrl=queue, MaxNumberOfMessages=1, WaitTimeSeconds=2)["Messages"][0]
            worker.sqs.change_message_visibility(QueueUrl=queue, ReceiptHandle=message["ReceiptHandle"], VisibilityTimeout=1)
            time.sleep(1.5)
        time.sleep(1.5)
        self.assertEqual([], worker.sqs.receive_message(QueueUrl=queue, MaxNumberOfMessages=1, WaitTimeSeconds=2).get("Messages", []))
        self.assertTrue(worker.sqs.receive_message(QueueUrl=worker._queue_url(worker.requests_dlq), MaxNumberOfMessages=1, WaitTimeSeconds=2).get("Messages", []))


if __name__ == "__main__":
    unittest.main()
