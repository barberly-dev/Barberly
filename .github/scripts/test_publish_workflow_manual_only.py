import ast
from pathlib import Path
import re
import textwrap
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
            r"(?m)^  ([A-Za-z_]+):[ \t]*(?:#.*)?$",
            triggers,
        )
        self.assertEqual(events, ["push", "workflow_dispatch"])
        self.assertNotIn("\n  pull_request:", triggers)

        push = triggers.split("\n  push:\n", maxsplit=1)[1].split(
            "\n  workflow_dispatch:", maxsplit=1
        )[0]
        self.assertRegex(push, r"(?m)^    branches: \[main\]$")
        for path in (
            "apps/barber/**",
            "apps/customer/**",
            "apps/owner/**",
            "packages/barberly_core/**",
            ".github/scripts/**",
            ".github/workflows/publish-android-update.yml",
        ):
            self.assertIn(f"      - '{path}'", push)

    def test_release_detects_affected_apps_and_reuses_unchanged_apks(self):
        source = WORKFLOW.read_text(encoding="utf-8")
        self.assertIn("  detect-changes:", source)
        self.assertIn("fromJSON(needs.detect-changes.outputs.apps)", source)
        self.assertIn("Reuse verified APKs for unchanged applications", source)
        self.assertIn("latest verified release", source)
        self.assertIn('"changed_apps": json.dumps(sorted(changed))', source)
        self.assertIn('path.startswith(".github/scripts/") and pathlib.PurePosixPath(path).name.startswith("test_")', source)
        self.assertIn('path.startswith("packages/barberly_core/lib/")', source)
        self.assertIn('path.startswith("docs/")', source)
        self.assertIn('path in ("remote-content.json",)', source)
        self.assertIn("if unclassified:", source)
        self.assertIn("empty matrix", source)

    def test_only_changed_application_manifests_are_advanced(self):
        source = WORKFLOW.read_text(encoding="utf-8")
        self.assertIn("if app not in changed:", source)
        self.assertIn("pathlib.Path(filename).write_text(", source)
        self.assertIn("git add barber.json customer.json owner.json", source)

    def test_embedded_python_release_scripts_are_valid_python(self):
        source = WORKFLOW.read_text(encoding="utf-8")
        sections = (
            source.split("id: detect", maxsplit=1)[1].split("\n  build:", maxsplit=1)[0],
            source.split("id: release", maxsplit=1)[1].split(
                "\n      - name: Download all isolated APK artifacts", maxsplit=1
            )[0],
            source.split("name: Publish verified manifests", maxsplit=1)[1].split(
                "\n      - name: Upload APK copies as workflow artifacts", maxsplit=1
            )[0],
        )
        for section in sections:
            script = section.split("<<'PY'\n", maxsplit=1)[1].split(
                "\n          PY", maxsplit=1
            )[0]
            ast.parse(textwrap.dedent(script))


if __name__ == "__main__":
    unittest.main()
