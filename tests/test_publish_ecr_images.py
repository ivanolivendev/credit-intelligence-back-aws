import os
import sys
import unittest
from pathlib import Path
from subprocess import CompletedProcess
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))

import publish_ecr_images


class PublishEcrImagesTest(unittest.TestCase):
    def test_publishes_collector_only_when_enabled(self) -> None:
        with patch.dict(os.environ, {"REGISTRY": "registry", "SHA": "a" * 40, "PUBLISH_OTEL": "true"}), patch.object(
            publish_ecr_images, "publish_one", return_value="published"
        ) as publish:
            publish_ecr_images.main()

        self.assertEqual(
            [
                ("registry", "credit-intelligence-java", "a" * 40, "backend-java"),
                ("registry", "credit-intelligence-python", "a" * 40, "backend-python"),
                ("registry", "credit-intelligence-otel-collector", f"sha-{'a' * 40}", "backend-otel-collector"),
            ],
            [call.args for call in publish.call_args_list],
        )

    def test_reuses_existing_immutable_image_without_build_or_push(self) -> None:
        with patch.object(
            publish_ecr_images.subprocess,
            "run",
            return_value=CompletedProcess([], 0, stdout="sha256:existing\n", stderr=""),
        ) as run:
            result = publish_ecr_images.publish_one("registry", "service", "commit", "context")

        self.assertEqual("reused", result)
        run.assert_called_once()

    def test_builds_and_pushes_when_tag_is_missing(self) -> None:
        with patch.object(
            publish_ecr_images.subprocess,
            "run",
            side_effect=[
                CompletedProcess([], 254, stdout="", stderr="ImageNotFoundException: image not found"),
                CompletedProcess([], 0),
                CompletedProcess([], 0),
            ],
        ) as run:
            result = publish_ecr_images.publish_one("registry", "service", "commit", "context")

        self.assertEqual("published", result)
        self.assertEqual(
            [
                ["aws", "ecr", "describe-images", "--repository-name", "service", "--image-ids", "imageTag=commit", "--query", "imageDetails[0].imageDigest", "--output", "text"],
                ["docker", "build", "--tag", "registry/service:commit", "context"],
                ["docker", "push", "registry/service:commit"],
            ],
            [call.args[0] for call in run.call_args_list],
        )

    def test_refuses_to_build_when_image_lookup_failed_for_another_reason(self) -> None:
        with patch.object(
            publish_ecr_images.subprocess,
            "run",
            return_value=CompletedProcess([], 254, stdout="", stderr="AccessDeniedException"),
        ) as run, self.assertRaisesRegex(SystemExit, "image lookup failed"):
            publish_ecr_images.publish_one("registry", "service", "commit", "context")

        run.assert_called_once()

    def test_does_not_push_when_build_fails(self) -> None:
        with patch.object(
            publish_ecr_images.subprocess,
            "run",
            side_effect=[
                CompletedProcess([], 254, stdout="", stderr="ImageNotFoundException"),
                CompletedProcess([], 1),
            ],
        ) as run, self.assertRaisesRegex(SystemExit, "Docker build failed"):
            publish_ecr_images.publish_one("registry", "service", "commit", "context")

        self.assertEqual(2, run.call_count)


if __name__ == "__main__":
    unittest.main()
