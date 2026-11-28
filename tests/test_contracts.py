import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


class ContractFilesTest(unittest.TestCase):
    def test_contract_bundle_is_valid(self):
        from scripts.contract_validation import validate_contract_bundle

        errors = validate_contract_bundle(ROOT / "contracts")

        self.assertEqual([], errors)

    def test_synthetic_fixture_is_a_pdf_with_no_personal_data(self):
        fixture = ROOT / "contracts" / "fixtures" / "synthetic-credit-application.pdf"
        content = fixture.read_bytes()

        self.assertTrue(content.startswith(b"%PDF-"))
        self.assertIn(b"SYNTHETIC", content)
        self.assertNotIn(b"CPF", content)


if __name__ == "__main__":
    unittest.main()
