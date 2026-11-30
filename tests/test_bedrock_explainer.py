import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "backend-python" / "src"))


class FakeBedrock:
    def __init__(self, response=None, error=None) -> None:
        self.response = response or {"output": {"message": {"content": [{"text": "Capacity is positive; no decision is made."}]}}}
        self.error = error
        self.calls: list[dict] = []

    def converse(self, **kwargs):
        self.calls.append(kwargs)
        if self.error:
            raise self.error
        return self.response


class BedrockExplainerTest(unittest.TestCase):
    def test_sends_only_synthetic_metrics_to_geo_inference_profile(self) -> None:
        from intelligence.bedrock import BedrockExplainer

        client = FakeBedrock()
        explainer = BedrockExplainer(client, "us.amazon.nova-micro-v1:0")

        explanation = explainer.explain({"capacity": 3000, "debtToIncomeRatio": 0.36})

        call = client.calls[0]
        self.assertEqual("us.amazon.nova-micro-v1:0", call["modelId"])
        self.assertEqual(180, call["inferenceConfig"]["maxTokens"])
        prompt = call["messages"][0]["content"][0]["text"]
        self.assertIn("3000", prompt)
        self.assertIn("0.36", prompt)
        self.assertNotIn("proposalId", prompt)
        self.assertEqual("Capacity is positive; no decision is made.", explanation)

    def test_rejects_empty_model_output(self) -> None:
        from intelligence.bedrock import BedrockExplainer

        explainer = BedrockExplainer(FakeBedrock({"output": {"message": {"content": []}}}), "model")

        with self.assertRaisesRegex(ValueError, "empty explanation"):
            explainer.explain({"capacity": 3000, "debtToIncomeRatio": 0.36})


if __name__ == "__main__":
    unittest.main()
