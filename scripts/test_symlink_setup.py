#!/usr/bin/env python3
"""Test GNU Stow setup and sync in isolated directories."""

import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

SOURCE = Path(__file__).resolve().parent.parent


class StowSetupTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        root = Path(self.temp.name)
        self.repo = root / "repo"
        self.home = root / "home"
        self.home.mkdir()
        for directory in ("scripts", "config/npm", "config/extensions/pi-rtk-optimizer", "extensions/example", "skills/example", "skills/shared", "manifests"):
            (self.repo / directory).mkdir(parents=True, exist_ok=True)
        for script in ("bootstrap.sh", "sync.sh"):
            shutil.copy2(SOURCE / script, self.repo / script)
        checker = self.repo / "scripts/sync-aperture-models.py"
        checker.write_text("#!/bin/sh\nexit 0\n")
        checker.chmod(0o755)
        for name in ("settings.json", "models.json", "mcp.json", "AGENTS.md", "pi-fff.json"):
            (self.repo / "config" / name).write_text("{}\n" if name.endswith(".json") else "# Instructions\n")
        for name in ("package.json", "package-lock.json"):
            (self.repo / "config/npm" / name).write_text("{}\n")
        (self.repo / "config/extensions/pi-rtk-optimizer/config.json").write_text("{}\n")
        (self.repo / "extensions/example/index.ts").write_text(
            'export default function example(pi) { pi.registerCommand("fixture-ext", '
            '{description: "Fixture", handler: async () => {}}); }\n'
        )
        (self.repo / "extensions/example/example.test.ts").write_text("// Test file\n")
        (self.repo / "extensions/example/package.json").write_text("{}\n")
        (self.repo / "extensions/example/node_modules/private").mkdir(parents=True)
        (self.repo / "extensions/example/node_modules/private/index.js").write_text("// local dependency\n")
        for name in ("example", "shared"):
            (self.repo / "skills" / name / "SKILL.md").write_text("---\nname: " + name + "\ndescription: Example skill.\n---\n")
        (self.repo / "manifests/my-skills.txt").write_text("example\nshared:shared\n")
        self.agent = self.home / ".pi/agent"
        (self.agent / "npm").mkdir(parents=True)
        (self.agent / "extensions").mkdir()
        for name in ("package.json", "package-lock.json"):
            (self.agent / "npm" / name).write_text('{"live":true}\n')
        self.env = {**os.environ, "HOME": str(self.home)}

    def run_script(self, script, *args, success=True):
        result = subprocess.run(["/bin/bash", str(self.repo / script), *args], env=self.env, text=True, capture_output=True)
        if success:
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        else:
            self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        return result

    def test_fresh_links_are_created_by_stow_and_idempotent(self):
        self.run_script("bootstrap.sh", "--links-only")
        self.assertTrue((self.agent / "settings.json").is_symlink())
        self.assertEqual((self.agent / "settings.json").resolve(), (self.repo / "config/settings.json").resolve())
        self.assertTrue((self.agent / "extensions/example/index.ts").is_symlink())
        self.assertFalse((self.agent / "extensions/example/example.test.ts").exists())
        self.assertFalse((self.agent / "extensions/example/package.json").exists())
        self.assertFalse((self.agent / "extensions/example/node_modules").exists())
        self.assertEqual((self.agent / "skills/example").resolve(), (self.repo / "skills/example").resolve())
        self.assertEqual((self.home / ".agents/skills/shared").resolve(), (self.repo / "skills/shared").resolve())
        self.assertEqual((self.agent / "npm/package.json").read_text(), '{"live":true}\n')
        self.run_script("bootstrap.sh", "--links-only")
        self.assertFalse((self.agent / "settings.json.pre-bootstrap").exists())

    def test_moved_repo_requires_force_for_stale_links(self):
        self.run_script("bootstrap.sh", "--links-only")
        moved = self.repo.parent / "moved-repo"
        self.repo.rename(moved)
        self.repo = moved
        self.run_script("bootstrap.sh", "--links-only", success=False)
        self.run_script("bootstrap.sh", "--links-only", "--force")
        self.assertEqual((self.agent / "settings.json").resolve(), (moved / "config/settings.json").resolve())
        self.assertEqual((self.agent / "skills/example").resolve(), (moved / "skills/example").resolve())

    def test_unlisted_skills_and_unrelated_live_content_stay_untouched(self):
        unlisted = self.repo / "skills/unlisted"
        unlisted.mkdir()
        (unlisted / "SKILL.md").write_text("unlisted")
        other = self.agent / "skills/other"
        other.mkdir(parents=True)
        (other / "SKILL.md").write_text("keep this")
        self.run_script("bootstrap.sh", "--links-only")
        self.assertFalse((self.agent / "skills/unlisted").exists())
        self.assertFalse((self.home / ".agents/skills/unlisted").exists())
        self.assertEqual((other / "SKILL.md").read_text(), "keep this")

    def test_pi_discovers_stowed_extensions_and_skills(self):
        self.run_script("bootstrap.sh", "--links-only")
        env = {**self.env, "PI_CODING_AGENT_DIR": str(self.agent)}
        result = subprocess.run(
            ["pi", "--mode", "rpc", "--no-session", "--offline", "--no-mcp", "--no-approve"],
            input='{"id":"probe","type":"get_commands"}\n', env=env, cwd=self.home,
            text=True, capture_output=True, timeout=60,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        replies = [json.loads(line) for line in result.stdout.splitlines()]
        reply = next(item for item in replies if item.get("id") == "probe")
        names = {item["name"] for item in reply["data"]["commands"]}
        self.assertIn("fixture-ext", names)
        self.assertIn("skill:example", names)
        self.assertIn("skill:shared", names)

    def test_conflict_requires_explicit_adoption(self):
        (self.agent / "settings.json").write_text('{"live":true}\n')
        self.run_script("bootstrap.sh", "--links-only", success=False)
        self.assertEqual((self.agent / "settings.json").read_text(), '{"live":true}\n')
        self.assertEqual((self.repo / "config/settings.json").read_text(), "{}\n")

    def test_adopt_preserves_live_files_and_backs_them_up(self):
        (self.agent / "settings.json").write_text('{"live":true}\n')
        (self.agent / "settings.json.pre-bootstrap").write_text("older backup")
        old_ext = self.agent / "extensions/example"
        old_ext.mkdir()
        (old_ext / "index.ts").write_text("// live extension\n")
        old_skill = self.agent / "skills/example"
        old_skill.mkdir(parents=True)
        (old_skill / "SKILL.md").write_text("live skill\n")
        (old_skill / "local-only.txt").write_text("keep local data\n")
        self.run_script("bootstrap.sh", "--links-only", "--adopt")
        self.assertTrue((self.agent / "settings.json").is_symlink())
        self.assertEqual((self.repo / "config/settings.json").read_text(), '{"live":true}\n')
        self.assertEqual((self.agent / "settings.json.pre-bootstrap").read_text(), "older backup")
        self.assertEqual((self.agent / "settings.json.pre-bootstrap.1").read_text(), '{"live":true}\n')
        self.assertTrue((old_ext / "index.ts").is_symlink())
        self.assertEqual((self.repo / "extensions/example/index.ts").read_text(), "// live extension\n")
        self.assertEqual((self.agent / "extensions-pre-bootstrap/example/index.ts").read_text(), "// live extension\n")
        self.assertEqual((self.agent / "skills-pre-bootstrap/example/SKILL.md").read_text(), "live skill\n")
        self.assertEqual((old_skill / "local-only.txt").read_text(), "keep local data\n")
        self.assertFalse((self.repo / "skills/example/local-only.txt").exists())
        self.run_script("bootstrap.sh", "--links-only", "--adopt")
        self.assertFalse((self.agent / "settings.json.pre-bootstrap.2").exists())

    def test_adopt_folds_an_identical_skill_directory(self):
        dest = self.agent / "skills/example"
        dest.mkdir(parents=True)
        shutil.copy2(self.repo / "skills/example/SKILL.md", dest / "SKILL.md")
        self.run_script("bootstrap.sh", "--links-only", "--adopt")
        self.assertTrue(dest.is_symlink())
        self.assertEqual(dest.resolve(), (self.repo / "skills/example").resolve())
        self.assertTrue((self.agent / "skills-pre-bootstrap/example/SKILL.md").exists())

    def test_adopt_does_not_replace_an_unexpected_symlink(self):
        external = self.home / "external.json"
        external.write_text("keep me")
        destination = self.agent / "settings.json"
        destination.symlink_to(external)
        self.run_script("bootstrap.sh", "--links-only", "--adopt", success=False)
        self.assertEqual(external.read_text(), "keep me")
        self.assertEqual((self.repo / "config/settings.json").read_text(), "{}\n")
        self.assertTrue(destination.is_symlink())

    def test_force_removes_only_the_link_not_its_target(self):
        external = self.home / "external.json"
        external.write_text("keep me")
        (self.agent / "settings.json").symlink_to(external)
        self.run_script("bootstrap.sh", "--links-only", "--force")
        self.assertEqual(external.read_text(), "keep me")
        self.assertEqual((self.agent / "settings.json").resolve(), (self.repo / "config/settings.json").resolve())

    def test_sync_preserves_repo_source_after_stow_adoption(self):
        old = self.agent / "skills/example"
        old.mkdir(parents=True)
        (old / "SKILL.md").write_text("live skill\n")
        self.run_script("bootstrap.sh", "--links-only", "--adopt")
        dirty = self.repo / "skills/example/unsaved.txt"
        dirty.write_text("keep my work")
        self.run_script("sync.sh")
        self.assertEqual(dirty.read_text(), "keep my work")
        self.assertTrue((self.repo / "extensions/example/example.test.ts").exists())
        self.assertTrue((self.agent / "settings.json").is_symlink())

    def test_sync_skips_unexpected_skill_symlinks(self):
        external = self.home / "external-skill"
        external.mkdir()
        (external / "SKILL.md").write_text("external skill")
        (self.agent / "skills").mkdir(parents=True)
        (self.agent / "skills/example").symlink_to(external, target_is_directory=True)
        original = (self.repo / "skills/example/SKILL.md").read_text()
        result = self.run_script("sync.sh")
        self.assertIn("skip", result.stdout + result.stderr)
        self.assertEqual((self.repo / "skills/example/SKILL.md").read_text(), original)
        self.assertEqual((external / "SKILL.md").read_text(), "external skill")

    def test_config_restore_stows_owned_paths_but_copies_npm_files(self):
        self.run_script("bootstrap.sh", "--config")
        self.assertTrue((self.agent / "models.json").is_symlink())
        self.assertTrue((self.agent / "extensions/example/index.ts").is_symlink())
        self.assertFalse((self.agent / "npm/package.json").is_symlink())
        self.assertEqual(json.loads((self.agent / "npm/package.json").read_text()), {})


class GuidelinesConfigTests(unittest.TestCase):
    def test_global_instructions_use_the_coding_guidelines_heading(self):
        instructions = (SOURCE / "config/AGENTS.md").read_text()
        self.assertIn("## Coding Guidelines\n", instructions)
        self.assertNotIn("## Karpathy Coding Guidelines\n", instructions)


class BrowserConfigTests(unittest.TestCase):
    def test_agent_browser_replaces_chrome_cdp_discovery(self):
        settings = json.loads((SOURCE / "config/settings.json").read_text())
        self.assertFalse(any("chrome-cdp-skill" in str(item) for item in settings["packages"]))
        self.assertIn("+skills/agent-browser/SKILL.md", settings["skills"])
        self.assertIn("-skills/chrome-cdp-drive-sync/SKILL.md", settings["skills"])
        manifest = (SOURCE / "manifests/my-skills.txt").read_text().splitlines()
        self.assertIn("agent-browser", manifest)
        self.assertNotIn("chrome-cdp-drive-sync", manifest)
        self.assertTrue((SOURCE / "skills/agent-browser/SKILL.md").is_file())


if __name__ == "__main__":
    unittest.main()
