"""Amazon Bedrock adapter for non-decisional explanations of calculated metrics."""

from __future__ import annotations

import json
from typing import Any


class BedrockExplainer:
    def __init__(self, client: Any, model_id: str) -> None:
        self._client = client
        self._model_id = model_id

    def explain(self, metrics: dict[str, int | float]) -> str:
        prompt = json.dumps(
            {
                "capacity": metrics["capacity"],
                "debtToIncomeRatio": metrics["debtToIncomeRatio"],
            },
            separators=(",", ":"),
        )
        response = self._client.converse(
            modelId=self._model_id,
            system=[
                {
                    "text": (
                        "Explain the supplied deterministic financial metrics in plain language. "
                        "Do not recalculate them, recommend an action, or make an approval decision. "
                        "Do not infer facts that are not present. Keep the explanation under 80 words."
                    )
                }
            ],
            messages=[{"role": "user", "content": [{"text": prompt}]}],
            inferenceConfig={"maxTokens": 180, "temperature": 0.1},
        )
        content = response.get("output", {}).get("message", {}).get("content", [])
        explanation = next((item.get("text", "").strip() for item in content if item.get("text")), "")
        if not explanation:
            raise ValueError("Bedrock returned an empty explanation")
        return explanation
