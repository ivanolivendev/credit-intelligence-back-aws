"""Local extraction core; AWS adapters replace these in-memory ports at runtime."""

from __future__ import annotations

import re
from dataclasses import dataclass, field


@dataclass
class InMemoryObjectStore:
    objects: dict[str, bytes] = field(default_factory=dict)

    def put(self, key: str, content: bytes) -> None:
        self.objects[key] = content

    def get(self, key: str) -> bytes:
        return self.objects[key]


class ExtractionService:
    """Models DynamoDB conditional idempotency with operation/revision keys."""

    def __init__(self, objects: InMemoryObjectStore) -> None:
        self._objects = objects
        self._completed: dict[tuple[str, int], dict] = {}
        self.executions = 0

    def process(self, request: dict) -> dict:
        payload = request["payload"]
        key = (request["operationId"], payload["documentRevision"])
        if key not in self._completed:
            self.executions += 1
            self._completed[key] = self._extract(request, payload)
        return self._completed[key]

    def _extract(self, request: dict, payload: dict) -> dict:
        try:
            content = self._objects.get(payload["s3ObjectKey"])
        except KeyError:
            return self._result(request, {"status": "FAILURE", "errorCode": "DOCUMENT_NOT_FOUND"})
        if not content.startswith(b"%PDF-"):
            return self._result(request, {"status": "FAILURE", "errorCode": "INVALID_DOCUMENT"})
        text = content.decode("latin-1", errors="ignore")
        income = self._number(text, "Monthly income")
        expenses = self._number(text, "Expenses")
        if income is None or expenses is None:
            return self._result(request, {"status": "FAILURE", "errorCode": "UNSUPPORTED_DOCUMENT_TEMPLATE"})
        return self._result(request, {"status": "SUCCESS", "monthlyIncome": income, "monthlyExpenses": expenses, "monthlyObligations": 0, "requestedInstallment": 0})

    @staticmethod
    def _number(text: str, label: str) -> int | None:
        match = re.search(rf"{re.escape(label)}:\s*(\d+(?:\.\d+)?)", text)
        return int(float(match.group(1))) if match else None

    @staticmethod
    def _result(request: dict, payload: dict) -> dict:
        return {"schemaVersion": "1", "messageId": f"result-{request['operationId']}", "proposalId": request["proposalId"], "operationId": request["operationId"], "correlationId": request["correlationId"], "type": "EXTRACTION_RESULT", "payload": payload}
