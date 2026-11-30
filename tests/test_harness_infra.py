import unittest

from scripts.harness import ROOT, tracked_terraform_sources


class TerraformSourceSelectionTest(unittest.TestCase):
    def test_selects_only_tracked_module_tf_files(self) -> None:
        tracked = [
            "infra/main.tf",
            "infra/variables.tf",
            "infra/terraform.tfvars",
            "infra/terraform.tfvars.example",
            "infra/state/main.tf",
        ]

        self.assertEqual(
            ["main.tf", "variables.tf"],
            tracked_terraform_sources(ROOT / "infra", tracked),
        )
        self.assertEqual(
            ["main.tf"],
            tracked_terraform_sources(ROOT / "infra" / "state", tracked),
        )


if __name__ == "__main__":
    unittest.main()
