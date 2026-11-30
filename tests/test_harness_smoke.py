import contextlib
import io
import json
import os
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))

import harness


def services(running_java: int = 1, running_python: int = 1) -> dict:
    return {
        "services": [
            {
                "serviceName": "credit-intelligence-java",
                "status": "ACTIVE",
                "desiredCount": 1,
                "runningCount": running_java,
            },
            {
                "serviceName": "credit-intelligence-python",
                "status": "ACTIVE",
                "desiredCount": 1,
                "runningCount": running_python,
            },
        ],
        "failures": [],
    }


class AwsSmokeTest(unittest.TestCase):
    def setUp(self) -> None:
        self.environment = patch.dict(
            os.environ,
            {"AWS_SMOKE_URL": "https://api.example.invalid"},
            clear=True,
        )
        self.environment.start()
        self.addCleanup(self.environment.stop)
        self.aws = patch.object(
            harness,
            "aws_json",
            side_effect=[{"Account": harness.EXPECTED_AWS_ACCOUNT_ID}, services()],
        )
        self.aws_mock = self.aws.start()
        self.addCleanup(self.aws.stop)
        self.unavailable = patch.object(harness, "unavailable")
        self.unavailable.start()
        self.addCleanup(self.unavailable.stop)

    def test_passes_only_when_account_services_health_and_auth_gate_match(self) -> None:
        with patch.object(
            harness,
            "http_status",
            side_effect=[
                (200, b'{"status":"UP"}'),
                (401, b'{"error":"unauthorized"}'),
                (401, b'{"error":"unauthorized"}'),
            ],
        ), contextlib.redirect_stdout(io.StringIO()) as output:
            harness.smoke_aws()

        result = json.loads(output.getvalue())
        self.assertEqual(harness.EXPECTED_AWS_ACCOUNT_ID, result["account"])
        self.assertEqual("UP", result["api_health"])
        self.assertEqual(401, result["unauthenticated_proposals"])
        self.assertEqual(401, result["protected_metrics"])

    def test_refuses_unexpected_account_before_http_requests(self) -> None:
        with patch.object(harness, "aws_json", return_value={"Account": "000000000000"}), patch.object(
            harness, "http_status"
        ) as request, self.assertRaisesRegex(SystemExit, "unexpected AWS account"):
            harness.smoke_aws()

        request.assert_not_called()

    def test_fails_when_either_ecs_service_is_not_stable(self) -> None:
        self.aws_mock.side_effect = [
            {"Account": harness.EXPECTED_AWS_ACCOUNT_ID},
            services(running_python=0),
        ]
        with patch.object(harness, "http_status") as request, self.assertRaisesRegex(SystemExit, "not stable"):
            harness.smoke_aws()

        request.assert_not_called()

    def test_requires_https_api_gateway_url(self) -> None:
        os.environ["AWS_SMOKE_URL"] = "http://example.invalid"
        with patch.object(harness, "aws_json") as aws, self.assertRaisesRegex(SystemExit, "HTTPS"):
            harness.smoke_aws()

        aws.assert_not_called()

    def test_rejects_health_or_authorization_mismatch(self) -> None:
        self.aws_mock.side_effect = [{"Account": harness.EXPECTED_AWS_ACCOUNT_ID}, services()]
        with patch.object(harness, "http_status", return_value=(503, b"")), self.assertRaisesRegex(
            SystemExit, "expected 200"
        ):
            harness.smoke_aws()

        self.aws_mock.side_effect = [{"Account": harness.EXPECTED_AWS_ACCOUNT_ID}, services()]
        with patch.object(
            harness,
            "http_status",
            side_effect=[(200, b'{"status":"UP"}'), (200, b"[]")],
        ), self.assertRaisesRegex(SystemExit, "expected 401"):
            harness.smoke_aws()

    def test_rejects_unexpected_metrics_status(self) -> None:
        self.aws_mock.side_effect = [{"Account": harness.EXPECTED_AWS_ACCOUNT_ID}, services()]
        with patch.object(
            harness,
            "http_status",
            side_effect=[(200, b'{"status":"UP"}'), (401, b""), (200, b"metric data")],
        ), self.assertRaisesRegex(SystemExit, "expected 401"):
            harness.smoke_aws()


if __name__ == "__main__":
    unittest.main()
