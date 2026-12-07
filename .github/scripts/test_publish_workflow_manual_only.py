from pathlib import Path
import re
import unittest


WORKFLOW = (
    Path(__file__).resolve().parents[1]
    / "workflows"
    / "publish-android-update.yml"
)


class PublishWorkflowSafetyTests(unittest.TestCase):
    def test_android_release_is_manual_or_approved_main_push_only(self):
        source = WORKFLOW.read_text(encoding="utf-8")
        triggers = source.split("\npermissions:", maxsplit=1)[0]

        # Only reviewed production merges to main may auto-publish; local
        # feature branches and pull requests must never publish a release.
        events = re.findall(
            r"(?m)^  ([A-Za-z_]+):[ \\t]*(?:#.*)?$",
            triggers,
        )
        self.assertEqual(events, ["push", "workflow_dispatch"])
        self.assertNotIn("\n  pull_request:", triggers)

        push = triggers.split("\n  push:\n", maxsplit=1)[1].split(
            "\n  workflow_dispatch:", maxsplit=1
        )[0]
        self.assertRegex(push, r"(?m)^    branches: \\[main\\]$")
        for path in (
            "apps/barber/pubspec.yaml",
            "apps/customer/pubspec.yaml",
            "packages/barberly_core/lib/**",
            ".github/workflows/publish-android-update.yml",
        ):
            self.assertIn(f"      - '{path}'", push)


if __name__ == "__main__":
    unittest.main()
