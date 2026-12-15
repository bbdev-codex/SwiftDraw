"""Offline checks for optional corpus sources. Never use the real download cache."""
import hashlib
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import fetch


class FetchTests(unittest.TestCase):
    def test_changed_workflow_status_never_enters_the_cache(self):
        def changed_response(command, **kwargs):
            self.assertIn(fetch.WORKFLOW_BADGE[0], command)
            Path(command[command.index("--output") + 1]).write_bytes(b"<svg><title>failed</title></svg>")

        with (tempfile.TemporaryDirectory() as folder,
              patch.object(fetch, "CACHE", Path(folder) / "cache") as cache,
              patch.object(fetch.subprocess, "run", side_effect=changed_response)):
            out = Path(folder) / "badge"
            with self.assertRaisesRegex(RuntimeError, "Unexpected SHA-256.*workflow status") as error:
                fetch.main(["--workflow-badge", "--output", str(out)])
            self.assertIn(fetch.WORKFLOW_BADGE[1], str(error.exception))
            self.assertFalse(out.exists())
            self.assertEqual(list(cache.iterdir()), [])

    def test_workflow_badge_is_separate_and_verified_even_offline(self):
        data = b"<svg><title>build - passing</title></svg>"
        url = fetch.WORKFLOW_BADGE[0]
        digest = hashlib.sha256(data).hexdigest()
        with (tempfile.TemporaryDirectory() as folder,
              patch.object(fetch, "ROOT", Path(folder)),
              patch.object(fetch, "CACHE", Path(folder) / "cache") as cache,
              patch.object(fetch, "WORKFLOW_BADGE", (url, digest)),
              patch.object(fetch.subprocess, "run", side_effect=AssertionError("Unexpected download")),
              patch("sys.stderr"), patch("sys.stdout")):
            args = ["--offline", "--workflow-badge"]
            out = Path(folder) / "corpus-workflow-badge"
            for option in (["--specification"], ["--project", "lowRISC/ibex"]):
                with self.assertRaises(SystemExit):
                    fetch.main(args + option)
            with self.assertRaisesRegex(RuntimeError, "Not cached"):
                fetch.main(args)
            (cache / digest).write_bytes(b"edited")
            with self.assertRaisesRegex(RuntimeError, "does not match"):
                fetch.main(args)
            self.assertFalse(out.exists())
            (cache / digest).write_bytes(data)
            fetch.main(args)
            self.assertEqual({p.name for p in out.iterdir()}, {"github-actions.svg", "NOTICE.txt"})
            self.assertEqual((out / "github-actions.svg").read_bytes(), data)
            notice = (out / "NOTICE.txt").read_text()
            self.assertIn(url, notice)
            self.assertIn(digest, notice)
            self.assertIn("https://brand.github.com/foundations/logo", notice)
            with self.assertRaises(SystemExit):
                fetch.main(args)

    def test_ibex_includes_the_upstream_notice_and_license(self):
        revision, files = fetch.PROJECTS["lowRISC/ibex"]
        self.assertEqual(len(revision), 40)
        self.assertEqual(set(files), {"NOTICE", "LICENSE", "doc/03_reference/images/blockdiagram.svg"})
        self.assertEqual(files["NOTICE"], "21b2cb02046e122bfb3671adb532f1a237110864ac060ae434b8228fd3f13d9d")

    def test_fetch_one_project_from_verified_cache(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            cache, out = root / "cache", root / "fresh"
            cache.mkdir()
            sample = {"LICENSE": b"license", "NOTICE": b"notice", "pictures/example.svg": b"<svg/>"}
            hashes = {path: hashlib.sha256(data).hexdigest() for path, data in sample.items()}
            projects = {"one/demo": ("a" * 40, hashes), "other/demo": ("b" * 40, {"other": "not cached"})}
            args = ["--offline", "--project", "one/demo", "--output", str(out)]
            with (patch.object(fetch, "CACHE", cache), patch.object(fetch, "PROJECTS", projects),
                  patch.object(fetch.subprocess, "run", side_effect=AssertionError("Unexpected download")),
                  patch("sys.stderr"), patch("sys.stdout")):
                with self.assertRaisesRegex(RuntimeError, "Not cached"):
                    fetch.main(args)
                self.assertFalse(out.exists())
                for name, data in sample.items():
                    (cache / hashes[name]).write_bytes(data)
                (cache / hashes["NOTICE"]).write_bytes(b"edited")
                with self.assertRaisesRegex(RuntimeError, "does not match"):
                    fetch.main(args)
                self.assertFalse(out.exists())
                (cache / hashes["NOTICE"]).write_bytes(sample["NOTICE"])
                for invalid in (["--specification", *args], ["--project", "../elsewhere", "--offline", "--output", str(out)]):
                    with self.assertRaises(SystemExit):
                        fetch.main(invalid)
                    self.assertFalse(out.exists())
                fetch.main(args)
                with self.assertRaises(SystemExit):
                    fetch.main(args)
                expected = {out / "field" / "one/demo" / key: value for key, value in sample.items()}
                self.assertEqual({p: p.read_bytes() for p in out.rglob("*") if p.is_file()}, expected)
