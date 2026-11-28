import os
import sys
import unittest
from pathlib import Path
from unittest.mock import patch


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
            },
            clear=True,
        ):
            config = AwsRuntimeConfig.from_environment()

        self.assertEqual("us-east-2", config.region)
        self.assertEqual("synthetic-bucket", config.bucket)
        self.assertEqual("synthetic-operations", config.operations_table)

    def test_rejects_missing_resource_configuration(self) -> None:
        from intelligence.aws_runtime import AwsRuntimeConfig

        with patch.dict(os.environ, {"AWS_REGION": "us-east-2"}, clear=True):
            with self.assertRaisesRegex(RuntimeError, "APP_S3_BUCKET"):
                AwsRuntimeConfig.from_environment()
