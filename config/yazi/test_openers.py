import json
import os
import shlex
import subprocess
import tempfile
import tomllib
import unittest
from pathlib import Path


class TerminalTabTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        config = Path(__file__).resolve().parent
        (self.home / ".config").mkdir()
        (self.home / ".config/yazi").symlink_to(config)
        with (config / "keymap.toml").open("rb") as stream:
            keys = tomllib.load(stream)["mgr"]["prepend_keymap"]
        (binding,) = [k["run"] for k in keys if k["on"] == "<A-t>"]
        self.command = binding.removeprefix("shell -- ")
        self.log = self.home / "calls"
        rex = self.home / "rex"
        rex.write_text(
            """#!/usr/bin/env python3
import json, os, sys
args = sys.argv[1:]
with open(os.environ["LOG"], "a") as log:
    print(json.dumps(args), file=log)
if args[:2] == ["block", "inspect"]:
    print(json.dumps({"session_id":"session:test", "block":{"owner":os.environ["OWNER"] or None}}))
elif args[:2] == ["window", "new"]:
    if os.environ.get("FAIL_NEW"):
        sys.exit(1)
    print(json.dumps({"window_id":"window:42"}))
"""
        )
        rex.chmod(0o755)

    def open_tab(self, path, **options):
        env = dict(
            os.environ,
            HOME=str(self.home),
            LOG=str(self.log),
            PATH=str(self.home) + os.pathsep + os.environ["PATH"],
            REX_BLOCK="block:source",
            OWNER="client:viewer",
        )
        env.pop("KITTY_WINDOW_ID", None)
        return subprocess.run(
            ["sh", "-c", self.command.replace("%h", shlex.quote(str(path)))],
            env=env | options,
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )

    def calls(self):
        return [json.loads(line) for line in self.log.read_text().splitlines()]

    def test_opens_hovered_directory_or_parent_on_source_client(self):
        folder = self.home / "a user's $(false) folder"
        folder.mkdir()
        file = folder / "notes.md"
        file.touch()
        for path in (folder, file):
            with self.subTest(path=path):
                result = self.open_tab(path)
                self.assertEqual(result.returncode, 0, result.stderr)
                inspect, create, show = self.calls()[-3:]
                self.assertIn("block:source", inspect)
                self.assertEqual(create[:2], ["window", "new"])
                self.assertEqual(create[create.index("-s") + 1], "session:test")
                self.assertEqual(create[create.index("-c") + 1], str(folder))
                self.assertEqual(
                    show,
                    [
                        "-C",
                        "client:viewer",
                        "do",
                        "session.select",
                        "session_id=session:test",
                        "window_id=window:42",
                    ],
                )

    def test_no_viewer_does_not_create_an_unreachable_tab(self):
        self.assertNotEqual(self.open_tab(self.home, OWNER="").returncode, 0)
        self.assertEqual(len(self.calls()), 1)

    def test_failed_create_never_selects_a_different_tab(self):
        self.assertNotEqual(self.open_tab(self.home, FAIL_NEW="1").returncode, 0)
        self.assertEqual(len(self.calls()), 2)


class ImageOpenerTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.bin = Path(self.directory.name)
        for name, body in {
            "mpv": 'printf "%s\\0" "$@"',
            "rsvg-convert": "exit 0",
        }.items():
            script = self.bin / name
            script.write_text("#!/bin/sh\n" + body + "\n")
            script.chmod(0o755)

    def test_transfer_mode_and_arguments(self):
        with Path(__file__).with_name("yazi.toml").open("rb") as stream:
            config = tomllib.load(stream)
        cases = [
            ("local", {}, "yes"),
            ("empty_ssh_variables", {"SSH_CONNECTION": "", "SSH_TTY": ""}, "yes"),
            ("ssh_connection", {"SSH_CONNECTION": "client 1 server 22"}, "no"),
            ("ssh_tty", {"SSH_TTY": "/dev/pts/1"}, "no"),
            (
                "both_ssh_variables",
                {"SSH_CONNECTION": "client 1 server 22", "SSH_TTY": "/dev/pts/1"},
                "no",
            ),
        ]
        # Fake only external processes; execute the configured shell command.
        for opener in ("image", "svg"):
            filename = f"a diagram's image.{opener}"
            command = config["opener"][opener][0]["run"]
            command = command.replace("%s1", shlex.quote(filename)).replace(
                "%s", shlex.quote(filename)
            )
            for name, ssh, mode in cases:
                with self.subTest(opener=opener, connection=name):
                    env = {
                        key: value
                        for key, value in os.environ.items()
                        if key not in ("SSH_CONNECTION", "SSH_TTY")
                    }
                    env["PATH"] = str(self.bin) + os.pathsep + env["PATH"]
                    result = subprocess.run(
                        ["/bin/sh", "-c", command],
                        env=env | ssh,
                        capture_output=True,
                        check=True,
                        timeout=5,
                    )
                    actual = result.stdout.decode().rstrip("\0").split("\0")
                    expected = [
                        "--vo=kitty",
                        f"--vo-kitty-use-shm={mode}",
                        "--really-quiet",
                        "--image-display-duration=inf",
                    ]
                    if opener == "image":
                        expected.append("--loop-playlist=inf")
                    expected.extend(
                        [
                            f"--input-conf={Path.home()}/.config/yazi/mpv-image.conf",
                            filename if opener == "image" else "-",
                        ]
                    )
                    self.assertEqual(actual, expected)


if __name__ == "__main__":
    unittest.main()
