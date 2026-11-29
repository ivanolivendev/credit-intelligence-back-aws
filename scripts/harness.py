#!/usr/bin/env python3
"""Cross-platform deterministic command interface for the project harness."""

from __future__ import annotations

import argparse
import json
import shutil
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def run(command: list[str]) -> None:
    result = subprocess.run(command, cwd=ROOT, check=False)
    if result.returncode:
        raise SystemExit(result.returncode)


def command_exists(name: str) -> bool:
    return shutil.which(name) is not None


def bootstrap() -> None:
    required = {"java": command_exists("java"), "python": command_exists("python") or command_exists("py")}
    optional = {"maven": command_exists("mvn"), "docker": command_exists("docker"), "terraform": command_exists("terraform"), "aws": command_exists("aws")}
    print(json.dumps({"required": required, "optional": optional}, sort_keys=True))
    if not all(required.values()):
        raise SystemExit("Missing required local runtime")


def contracts() -> None:
    from contract_validation import validate_contract_bundle

    errors = validate_contract_bundle(ROOT / "contracts")
    if errors:
        raise SystemExit("contracts: " + "; ".join(errors))
    print("contracts: bundle valid")


def unit() -> None:
    run([sys.executable, "-m", "unittest", "discover", "-s", "tests", "-p", "test_*.py"])
    if (ROOT / "backend-java" / "pom.xml").exists():
        unavailable("docker")
        run(["docker", "run", "--rm", "-v", f"{ROOT}:/workspace", "-w", "/workspace/backend-java", "maven:3.9.9-eclipse-temurin-21", "mvn", "-B", "test"])


def lint() -> None:
    run([sys.executable, "-m", "ruff", "check", "backend-python/src", "tests"])


def quality() -> None:
    environment = __import__("os").environ.copy()
    environment["PYTHONPATH"] = str(ROOT / "backend-python" / "src")
    result = subprocess.run(
        [sys.executable, "-m", "coverage", "run", "--source=backend-python/src", "-m", "unittest", "discover", "-s", "tests", "-p", "test_*.py"],
        cwd=ROOT,
        env=environment,
        check=False,
    )
    if result.returncode:
        raise SystemExit(result.returncode)
    run([sys.executable, "-m", "coverage", "report", "--fail-under=70"])


def unavailable(name: str) -> None:
    if not command_exists(name):
        raise SystemExit(f"{name} is not installed; see docs/HARNESS.md")


def integration() -> None:
    unavailable("docker")
    run(["docker", "compose", "up", "-d", "localstack"])
    # Docker Desktop can take longer than the short local startup path after image builds.
    # The bounded wait keeps failure deterministic without racing LocalStack initialization.
    for _ in range(60):
        try:
            with urllib.request.urlopen("http://localhost:4566/_localstack/health", timeout=1) as response:
                if response.status == 200:
                    break
        except OSError:
            time.sleep(1)
    else:
        raise SystemExit("LocalStack did not become ready")
    environment = ROOT / ".venv" / "Scripts" / "python.exe"
    if not environment.exists():
        raise SystemExit("Python virtual environment is missing; run bootstrap setup")
    env = __import__("os").environ.copy()
    env["LOCALSTACK_ENDPOINT"] = "http://localhost:4566"
    result = subprocess.run([str(environment), "-m", "unittest", "tests/integration/localstack_integration.py"], cwd=ROOT, env=env, check=False)
    if result.returncode:
        raise SystemExit(result.returncode)


def full_integration() -> None:
    unavailable("docker")
    run(["docker", "compose", "up", "-d", "postgres", "localstack"])
    try:
        for _ in range(60):
            try:
                with urllib.request.urlopen("http://localhost:4566/_localstack/health", timeout=1) as response:
                    if response.status == 200:
                        break
            except OSError:
                time.sleep(1)
        else:
            raise SystemExit("LocalStack did not become ready")
        run(["docker", "build", "-q", "-t", "credit-intelligence/java:journey", "-f", "backend-java/Dockerfile", "backend-java"])
        name = "credit-intelligence-java-journey"
        subprocess.run(["docker", "rm", "-f", name], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        network = f"{ROOT.name}_default"
        run(["docker", "run", "-d", "--name", name, "--network", network, "-p", "18080:8080", "-e", "DATABASE_URL=jdbc:postgresql://postgres:5432/credit", "-e", "DATABASE_USER=credit", "-e", "DATABASE_PASSWORD=credit", "-e", "APP_SQS_ENDPOINT=http://localstack:4566", "-e", "APP_SQS_REQUESTS_URL=http://localstack:4566/queue/us-east-1/000000000000/intelligence-requests", "-e", "APP_SQS_RESULTS_URL=http://localstack:4566/queue/us-east-1/000000000000/intelligence-results", "credit-intelligence/java:journey"])
        for _ in range(30):
            try:
                with urllib.request.urlopen("http://localhost:18080/actuator/health", timeout=1) as response:
                    if response.status == 200:
                        break
            except OSError:
                time.sleep(1)
        else:
            raise SystemExit("Java service did not become ready")
        env = __import__("os").environ.copy()
        env.update({"LOCALSTACK_ENDPOINT": "http://localhost:4566", "JOURNEY_PORT": "18080"})
        result = subprocess.run([str(ROOT / ".venv" / "Scripts" / "python.exe"), "tests/integration/java_python_journey.py"], cwd=ROOT, env=env, check=False)
        if result.returncode:
            raise SystemExit(result.returncode)
    finally:
        subprocess.run(["docker", "logs", "--tail", "100", "credit-intelligence-java-journey"], check=False)
        subprocess.run(["docker", "rm", "-f", "credit-intelligence-java-journey"], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        run(["docker", "compose", "down"])


def compose_up() -> None:
    unavailable("docker")
    run(["docker", "compose", "up", "-d", "localstack"])


def compose_down() -> None:
    unavailable("docker")
    run(["docker", "compose", "down"])


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("command", choices=["bootstrap", "up", "down", "unit", "integration", "full-integration", "contracts", "lint", "quality", "mutation", "e2e", "smoke-aws", "infra-plan"])
    command = parser.parse_args().command
    if command == "bootstrap":
        bootstrap()
    elif command == "contracts":
        contracts()
    elif command == "unit":
        unit()
    elif command == "lint":
        lint()
    elif command == "quality":
        quality()
    elif command == "up":
        compose_up()
    elif command == "down":
        compose_down()
    elif command == "e2e":
        unavailable("docker")
    elif command == "integration":
        integration()
    elif command == "full-integration":
        full_integration()
    elif command == "infra-plan":
        unavailable("terraform")
    elif command == "smoke-aws":
        unavailable("aws")
    else:
        print(f"{command}: no language sources are present yet")


if __name__ == "__main__":
    main()
