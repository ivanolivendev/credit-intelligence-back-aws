"""Dependency-free structural validation for versioned local contracts."""

from __future__ import annotations

import json
from pathlib import Path


MESSAGE_TYPES = {
    "EXTRACTION_REQUESTED",
    "EXTRACTION_RESULT",
    "AI_ANALYSIS_REQUESTED",
    "AI_ANALYSIS_RESULT",
}


def load_json(path: Path, errors: list[str]) -> dict:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        errors.append(f"{path.name}: {error}")
        return {}


def validate_contract_bundle(contracts: Path) -> list[str]:
    errors: list[str] = []
    message = load_json(contracts / "message.schema.json", errors)
    openapi = load_json(contracts / "openapi.json", errors)
    required = {"schemaVersion", "messageId", "proposalId", "operationId", "type", "payload"}
    if not required.issubset(set(message.get("required", []))):
        errors.append("message.schema.json: envelope required fields are incomplete")
    types = set(message.get("properties", {}).get("type", {}).get("enum", []))
    if types != MESSAGE_TYPES:
        errors.append("message.schema.json: unexpected message type set")
    if openapi.get("openapi") != "3.1.0":
        errors.append("openapi.json: expected OpenAPI 3.1.0")
    paths = openapi.get("paths", {})
    for path in ("/proposals", "/proposals/{proposalId}", "/proposals/{proposalId}/submit"):
        if path not in paths:
            errors.append(f"openapi.json: missing {path}")
    for name in ("extraction-request", "extraction-result", "ai-analysis-request", "ai-analysis-result"):
        payload = load_json(contracts / "messages" / f"{name}.schema.json", errors)
        if payload.get("$schema") != "https://json-schema.org/draft/2020-12/schema":
            errors.append(f"{name}: expected JSON Schema draft 2020-12")
    return errors
