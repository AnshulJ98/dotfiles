"""D2 previews; run with python3 -m unittest discover -s config/mddog."""

import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent / "bin/mdd-d2"
D2 = shutil.which("d2")
MAC = sys.platform == "darwin"
FONTS = Path.home() / ".local/share/fonts"
STYLE = Path.home() / ".agents/skills/html-docs-microsite/assets/d2-styles"


class PreviewTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name) / "home with spaces"
        self.home.mkdir()
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("D2_FONT_")}
        self.env.update(HOME=str(self.home), XDG_CACHE_HOME=str(self.home / "cache"))

    def run_preview(self, *args, env=None):
        return subprocess.run(
            [str(SCRIPT), *map(str, args)],
            env=self.env if env is None else env,
            capture_output=True,
            text=True,
            timeout=30,
            check=False,
        )

    def page(self, name, text):
        path = self.home / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        return path

    def fake_mdd(self):
        bin_dir = self.home / "bin"
        bin_dir.mkdir()
        mdd = bin_dir / "mdd"
        mdd.write_text('#!/bin/sh\nprintf "mdd: %s\\n" "$1"\n')
        mdd.chmod(0o755)
        return bin_dir

    def test_missing_d2_opens_original_and_print_does_not_open_mdd(self):
        page = self.page("plain.md", "```d2\na -> b\n```\n")
        bin_dir = self.fake_mdd()
        (bin_dir / "bash").symlink_to(shutil.which("bash"))
        env = self.env | {"PATH": str(bin_dir)}
        result = self.run_preview(page, env=env)
        self.assertEqual((result.returncode, result.stdout), (0, f"mdd: {page}\n"))
        result = self.run_preview("--print", page, env=env)
        self.assertEqual((result.returncode, result.stdout), (0, f"{page}\n"))

    @unittest.skipUnless(D2, "d2 is not installed")
    def test_no_d2_fences_opens_original_and_prints_original_path(self):
        page = self.page("plain.md", "# Plain\n")
        bin_dir = self.fake_mdd()
        env = self.env | {"PATH": str(bin_dir) + os.pathsep + os.environ["PATH"]}
        result = self.run_preview("--print", page, env=env)
        self.assertEqual((result.returncode, result.stdout), (0, f"{page}\n"))
        result = self.run_preview(page, env=env)
        self.assertEqual((result.returncode, result.stdout), (0, f"mdd: {page}\n"))

    @unittest.skipUnless(D2, "d2 is not installed")
    def test_two_fences_render_with_installed_fonts_and_style(self):
        if not (STYLE / "slate-dark.d2").is_file():
            self.skipTest("slate-dark style is not installed")
        # macOS uses the system Arial files; Linux reads Iosevka from HOME.
        family = "Arial"
        if not MAC:
            if not (FONTS / "IosevkaNerdFont-Regular.ttf").is_file():
                self.skipTest("Iosevka Nerd Font is not installed")
            family = "Iosevka Nerd Font"
            fonts = self.home / ".local/share/fonts"
            fonts.mkdir(parents=True)
            for name in ("IosevkaNerdFont-Regular.ttf", "IosevkaNerdFont-Bold.ttf"):
                if (FONTS / name).is_file():
                    shutil.copyfile(FONTS / name, fonts / name)
        styles = self.home / ".agents/skills/html-docs-microsite/assets/d2-styles"
        styles.mkdir(parents=True)
        for name in ("slate-dark.d2", "vocabulary-dark.d2"):
            shutil.copyfile(STYLE / name, styles / name)
        page = self.page(
            "notes.md",
            "# Diagrams\n\n```d2\na -> b\n```\n\n~~~d2\nc -> d\n~~~\n",
        )
        result = self.run_preview("--print", page)
        self.assertEqual(result.returncode, 0, result.stderr)
        preview = Path(result.stdout.strip())
        self.assertTrue(preview.is_relative_to(self.home / "cache/mdd-d2"))
        self.assertEqual(
            re.findall(r"!\[diagram [0-9]+\]\((d[0-9]+\.svg)\)", preview.read_text()),
            ["d1.svg", "d2.svg"],
        )
        svgs = sorted(preview.parent.glob("*.svg"))
        self.assertEqual(len(svgs), 2)
        for svg in svgs:
            text = svg.read_text()
            self.assertIn(f"font-family:'{family}'", text)
            self.assertNotRegex(text, r"d2-\d+-font-")

    @unittest.skipUnless(D2, "d2 is not installed")
    def test_cache_is_per_real_path_and_removes_old_diagrams_without_fonts_or_style(
        self,
    ):
        two_fences = "```d2\na -> b\n```\n\n```d2\nc -> d\n```\n"
        page = self.page("one/notes.md", two_fences)
        result = self.run_preview("--print", page)
        self.assertEqual(result.returncode, 0, result.stderr)
        preview = Path(result.stdout.strip())
        self.assertEqual(len(list(preview.parent.glob("*.svg"))), 2)
        (preview.parent / "d2.d2.themed").touch()

        alias = self.home / "alias.md"
        alias.symlink_to(page)
        page.write_text("```d2\na -> b\n```\n")
        result = self.run_preview("--print", alias)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(Path(result.stdout.strip()), preview)
        self.assertIn("![diagram 1](d1.svg)", preview.read_text())
        self.assertEqual([p.name for p in preview.parent.glob("*.svg")], ["d1.svg"])
        self.assertFalse((preview.parent / "d2.d2").exists())
        self.assertFalse((preview.parent / "d2.d2.themed").exists())

        other = self.page("two/notes.md", two_fences)
        result = self.run_preview("--print", other)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotEqual(Path(result.stdout.strip()).parent, preview.parent)

    @unittest.skipUnless(D2, "d2 is not installed")
    def test_bad_diagram_reports_error_and_still_renders_the_next(self):
        page = self.page("bad.md", "```d2\na ->\n```\n\n```d2\nc -> d\n```\n")
        result = self.run_preview("--print", page)
        self.assertEqual(result.returncode, 0, result.stderr)
        preview = Path(result.stdout.strip())
        self.assertEqual([p.name for p in preview.parent.glob("*.svg")], ["d2.svg"])
        self.assertIn(f"mdd-d2: d2 failed: {preview.parent / 'd1.d2'}\n", result.stderr)
        self.assertIn("err:", result.stderr)
        bin_dir = self.fake_mdd()
        env = self.env | {"PATH": str(bin_dir) + os.pathsep + os.environ["PATH"]}
        result = self.run_preview(page, env=env)
        self.assertEqual((result.returncode, result.stdout), (0, f"mdd: {preview}\n"))
        self.assertIn("mdd-d2: d2 failed:", result.stderr)


if __name__ == "__main__":
    unittest.main()
