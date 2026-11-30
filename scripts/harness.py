#!/usr/bin/env python3
"""Cross-platform deterministic command interface for the project harness."""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
EXPECTED_AWS_ACCOUNT_ID = "526808519005"
EXPECTED_AWS_REGION = "us-east-2"


def run(command: list[str], cwd: Path = ROOT, env: dict[str, str] | None = None) -> None:
    result = subprocess.run(command, cwd=cwd, env=env, check=False)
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
    run([test_python(), "-m", "unittest", "discover", "-s", "tests", "-p", "test_*.py"])
    if (ROOT / "backend-java" / "pom.xml").exists():
        unavailable("docker")
        maven_cache = ROOT / ".tools" / "maven-cache"
        maven_cache.mkdir(parents=True, exist_ok=True)
        run(["docker", "run", "--rm", "-v", f"{ROOT}:/workspace", "-v", f"{maven_cache}:/root/.m2", "-w", "/workspace/backend-java", "maven:3.9.9-eclipse-temurin-21", "mvn", "-B", "-Dtest=*Test", "test"])


def lint() -> None:
    run([test_python(), "-m", "ruff", "check", "backend-python/src", "tests"])


def quality() -> None:
    environment = __import__("os").environ.copy()
    environment["PYTHONPATH"] = str(ROOT / "backend-python" / "src")
    result = subprocess.run(
        [test_python(), "-m", "coverage", "run", "--source=backend-python/src", "-m", "unittest", "discover", "-s", "tests", "-p", "test_*.py"],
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


def aws_json(arguments: list[str]) -> dict:
    command = ["aws", *arguments, "--region", EXPECTED_AWS_REGION, "--output", "json"]
    result = subprocess.run(command, cwd=ROOT, capture_output=True, text=True, check=False)
    if result.returncode:
        raise SystemExit(f"AWS CLI {arguments[0]} failed; verify the active identity and read permissions.")
    try:
        return json.loads(result.stdout)
    except json.JSONDecodeError as error:
        raise SystemExit(f"AWS CLI {arguments[0]} returned invalid JSON.") from error


def http_status(url: str) -> tuple[int, bytes]:
    try:
        with urllib.request.urlopen(url, timeout=15) as response:
            return response.status, response.read()
    except urllib.error.HTTPError as error:
        return error.code, error.read()


def smoke_aws() -> None:
    unavailable("aws")
    base_url = os.environ.get("AWS_SMOKE_URL", "").rstrip("/")
    if not base_url.startswith("https://"):
        raise SystemExit("Set AWS_SMOKE_URL to the HTTPS API Gateway base URL.")

    identity = aws_json(["sts", "get-caller-identity"])
    if identity.get("Account") != EXPECTED_AWS_ACCOUNT_ID:
        raise SystemExit(f"Refusing smoke against unexpected AWS account {identity.get('Account', 'unknown')}.")

    response = aws_json(
        [
            "ecs",
            "describe-services",
            "--cluster",
            "credit-intelligence-cluster",
            "--services",
            "credit-intelligence-java",
            "credit-intelligence-python",
        ]
    )
    services = response.get("services", [])
    failures = response.get("failures", [])
    if failures or len(services) != 2:
        raise SystemExit("Expected both Credit Intelligence ECS services; check deployment and read permissions.")
    for service in services:
        if service.get("status") != "ACTIVE" or service.get("desiredCount", 0) < 1 or service.get("runningCount") != service.get("desiredCount"):
            raise SystemExit(f"ECS service {service.get('serviceName', 'unknown')} is not stable at desired capacity.")

    health_status, health_body = http_status(f"{base_url}/actuator/health")
    if health_status != 200:
        raise SystemExit(f"API health endpoint returned HTTP {health_status}, expected 200.")
    try:
        health = json.loads(health_body)
    except json.JSONDecodeError as error:
        raise SystemExit("API health endpoint did not return JSON.") from error
    if health.get("status") != "UP":
        raise SystemExit("API health endpoint did not report UP.")

    auth_status, _ = http_status(f"{base_url}/proposals")
    if auth_status != 401:
        raise SystemExit(f"Unauthenticated /proposals returned HTTP {auth_status}, expected 401.")

    metrics_status, _ = http_status(f"{base_url}/actuator/prometheus")
    if metrics_status != 401:
        raise SystemExit(f"Protected /actuator/prometheus returned HTTP {metrics_status}, expected 401.")

    print(
        json.dumps(
            {
                "account": identity["Account"],
                "region": EXPECTED_AWS_REGION,
                "ecs_services": {service["serviceName"]: "stable" for service in services},
                "api_health": "UP",
                "unauthenticated_proposals": 401,
                "protected_metrics": 401,
            },
            sort_keys=True,
        )
    )


def terraform() -> str:
    installed = shutil.which("terraform")
    bundled = ROOT / ".tools" / "terraform-1.10.5" / "terraform.exe"
    if installed:
        return installed
    if bundled.exists():
        return str(bundled)
    raise SystemExit("terraform is not installed; see docs/HARNESS.md")


def tracked_terraform_sources(module: Path, tracked_paths: list[str]) -> list[str]:
    prefix = module.relative_to(ROOT).as_posix()
    return sorted(
        Path(path).name
        for path in tracked_paths
        if Path(path).parent.as_posix() == prefix and Path(path).suffix == ".tf"
    )


def test_python() -> str:
    for candidate in (ROOT / ".venv" / "Scripts" / "python.exe", ROOT / ".venv" / "bin" / "python"):
        if candidate.exists():
            return str(candidate)
    return sys.executable


def localstack_host_port() -> int:
    return host_port("LOCALSTACK_HOST_PORT", 4566)


def host_port(variable: str, default: int) -> int:
    try:
        port = int(os.environ.get(variable, str(default)))
    except ValueError as error:
        raise SystemExit(f"{variable} must be a TCP port number") from error
    if not 1 <= port <= 65535:
        raise SystemExit(f"{variable} must be between 1 and 65535")
    return port


def integration() -> None:
    unavailable("docker")
    endpoint = f"http://localhost:{localstack_host_port()}"
    host_port("POSTGRES_HOST_PORT", 5432)
    run(["docker", "compose", "up", "-d", "localstack"])
    # Docker Desktop can take longer than the short local startup path after image builds.
    # The bounded wait keeps failure deterministic without racing LocalStack initialization.
    for _ in range(60):
        try:
            with urllib.request.urlopen(f"{endpoint}/_localstack/health", timeout=1) as response:
                if response.status == 200:
                    break
        except OSError:
            time.sleep(1)
    else:
        raise SystemExit("LocalStack did not become ready")
    env = __import__("os").environ.copy()
    env["LOCALSTACK_ENDPOINT"] = endpoint
    result = subprocess.run([test_python(), "-m", "unittest", "tests/integration/localstack_integration.py"], cwd=ROOT, env=env, check=False)
    if result.returncode:
        raise SystemExit(result.returncode)


def full_integration() -> None:
    unavailable("docker")
    endpoint = f"http://localhost:{localstack_host_port()}"
    host_port("POSTGRES_HOST_PORT", 5432)
    journey_port = host_port("JOURNEY_HOST_PORT", 18080)
    run(["docker", "compose", "up", "-d", "postgres", "localstack"])
    try:
        for _ in range(60):
            try:
                with urllib.request.urlopen(f"{endpoint}/_localstack/health", timeout=1) as response:
                    if response.status == 200:
                        break
            except OSError:
                time.sleep(1)
        else:
            raise SystemExit("LocalStack did not become ready")
        run(["docker", "build", "--target", "e2e", "-q", "-t", "credit-intelligence/java:journey", "-f", "backend-java/Dockerfile", "backend-java"])
        name = "credit-intelligence-java-journey"
        subprocess.run(["docker", "rm", "-f", name], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        network = f"{ROOT.name}_default"
        run(["docker", "run", "-d", "--name", name, "--network", network, "-p", f"127.0.0.1:{journey_port}:8080", "-e", "DATABASE_URL=jdbc:postgresql://postgres:5432/credit", "-e", "DATABASE_USER=credit", "-e", "DATABASE_PASSWORD=credit", "-e", "APP_SQS_ENDPOINT=http://localstack:4566", "-e", "APP_SQS_REQUESTS_URL=http://localstack:4566/queue/us-east-1/000000000000/intelligence-requests", "-e", "APP_SQS_RESULTS_URL=http://localstack:4566/queue/us-east-1/000000000000/intelligence-results", "-e", "APP_S3_ENDPOINT=http://localstack:4566", "-e", "APP_S3_BUCKET=credit-intelligence-documents", "credit-intelligence/java:journey"])
        for _ in range(30):
            try:
                with urllib.request.urlopen(f"http://localhost:{journey_port}/actuator/health", timeout=1) as response:
                    if response.status == 200:
                        break
            except OSError:
                time.sleep(1)
        else:
            raise SystemExit("Java service did not become ready")
        env = __import__("os").environ.copy()
        env.update({"LOCALSTACK_ENDPOINT": endpoint, "JOURNEY_PORT": str(journey_port)})
        result = subprocess.run([test_python(), "tests/integration/java_python_journey.py"], cwd=ROOT, env=env, check=False)
        if result.returncode:
            raise SystemExit(result.returncode)
    finally:
        subprocess.run(["docker", "logs", "--tail", "100", "credit-intelligence-java-journey"], check=False)
        subprocess.run(["docker", "rm", "-f", "credit-intelligence-java-journey"], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        run(["docker", "compose", "down"])


def e2e() -> None:
    """Exercise the public local API across Java, queues, Python, and persistence."""
    full_integration()


def infra_plan() -> None:
    """Validate both Terraform modules without creating or querying cloud resources."""
    binary = terraform()
    tracked_paths = subprocess.run(
        ["git", "ls-files", "-z"], cwd=ROOT, capture_output=True, check=True
    ).stdout.decode().split("\0")
    data_root = Path(tempfile.gettempdir()) / "credit-intelligence-terraform-validation"
    for module in (ROOT / "infra", ROOT / "infra" / "state"):
        sources = tracked_terraform_sources(module, tracked_paths)
        run([binary, f"-chdir={module}", "fmt", "-check", *sources])
        environment = os.environ.copy()
        environment["TF_DATA_DIR"] = str(data_root / module.relative_to(ROOT).as_posix().replace("/", "-"))
        run([binary, f"-chdir={module}", "init", "-backend=false", "-input=false"], env=environment)
        run([binary, f"-chdir={module}", "validate"], env=environment)
    print("infra-plan: offline validation passed; authenticated plan remains a separate AWS-authorized operation")


def mutation() -> None:
    """Run the focused Java mutation gate without needing a Docker daemon."""
    maven = ROOT / ".tools" / "apache-maven-3.9.9" / "bin" / "mvn.cmd"
    if not maven.exists():
        raise SystemExit("isolated Maven is missing; see docs/HARNESS.md")
    run([str(maven), "-q", "test-compile", "org.pitest:pitest-maven:mutationCoverage"], ROOT / "backend-java")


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
        e2e()
    elif command == "integration":
        integration()
    elif command == "full-integration":
        full_integration()
    elif command == "infra-plan":
        infra_plan()
    elif command == "mutation":
        mutation()
    elif command == "smoke-aws":
        smoke_aws()


if __name__ == "__main__":
    main()
