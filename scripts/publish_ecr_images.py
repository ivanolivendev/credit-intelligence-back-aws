#!/usr/bin/env python3
"""Publish SHA-tagged ECR images without retrying immutable tags."""

from __future__ import annotations

import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
IMAGE_NOT_FOUND = "ImageNotFoundException"


def publish_one(registry: str, repository: str, tag: str, context: str) -> str:
    lookup = subprocess.run(
        [
            "aws",
            "ecr",
            "describe-images",
            "--repository-name",
            repository,
            "--image-ids",
            f"imageTag={tag}",
            "--query",
            "imageDetails[0].imageDigest",
            "--output",
            "text",
        ],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    if lookup.returncode == 0 and lookup.stdout.strip() not in ("", "None"):
        return "reused"
    if lookup.returncode != 0 and IMAGE_NOT_FOUND not in lookup.stderr:
        raise SystemExit(f"ECR image lookup failed for {repository}; check AWS permissions and repository access.")

    image = f"{registry}/{repository}:{tag}"
    build = subprocess.run(["docker", "build", "--tag", image, context], cwd=ROOT, check=False)
    if build.returncode:
        raise SystemExit(f"Docker build failed for {repository}.")
    push = subprocess.run(["docker", "push", image], cwd=ROOT, check=False)
    if push.returncode:
        raise SystemExit(f"Docker push failed for {repository}.")
    return "published"


def main() -> None:
    registry = os.environ.get("REGISTRY", "")
    tag = os.environ.get("SHA", "")
    if not registry or not re.fullmatch(r"[0-9a-f]{40,64}", tag):
        raise SystemExit("REGISTRY and a full Git SHA are required.")

    for repository, context in (
        ("credit-intelligence-java", "backend-java"),
        ("credit-intelligence-python", "backend-python"),
    ):
        status = publish_one(registry, repository, tag, context)
        print(f"{repository}: {status}")

    if os.environ.get("PUBLISH_OTEL", "").strip().lower() == "true":
        status = publish_one(registry, "credit-intelligence-otel-collector", f"sha-{tag}", "backend-otel-collector")
        print(f"credit-intelligence-otel-collector: {status}")


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        sys.exit(130)
