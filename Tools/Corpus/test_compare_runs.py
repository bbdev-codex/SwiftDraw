"""Offline regression checks for the saved-report comparator."""
import json
from pathlib import Path
import runpy
import tempfile
import unittest


comparator = runpy.run_path(str(Path(__file__).with_name("compare-runs.py")))
paired = comparator["paired"]


class CompareRunsTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.base, self.head = (Path(scratch.name) / side for side in ("base", "head"))
        for folder in (self.base, self.head):
            for file in ("svg/icon.svg", "webkit/icon.png", "resvg/icon.png"):
                path = folder / file
                path.parent.mkdir(parents=True)
                path.write_bytes(b"identical")
            self.save(folder, self.report())

    def report(self, **settings):
        row = dict(name="icon", size=dict(width=16, height=16), status="scored",
                   resvgSource="cli", score=0.02, resvg=0.03, webkitResvg=0)
        return dict(os="macOS", engine="WebKit", resvg="resvg", textReference="resvg",
                    fontSmoothing=False, scale=2, match=1, results=[row], **settings)

    def save(self, folder, report):
        (folder / "scores.json").write_text(json.dumps(report), encoding="utf-8")

    def test_thresholds(self):
        for threshold in (32, 8, 0):
            self.save(self.head, self.report(channelThreshold=threshold))
            if threshold == 32:
                paired(self.base, self.head)  # Historical reports implicitly used 32.
            else:
                with self.assertRaisesRegex(ValueError, "channelThreshold"):
                    paired(self.base, self.head)
            self.save(self.base, self.report(channelThreshold=threshold))
            paired(self.base, self.head)

    def test_mixed_settings(self):
        for key, value in (("channelThreshold", 8), ("scale", 3), ("match", 2), ("fontSmoothing", True),
                           ("engine", "different"), ("futureSetting", "strict")):
            with self.subTest(key=key, value=value), self.assertRaisesRegex(ValueError, key):
                self.save(self.head, {**self.report(), key: value})
                paired(self.base, self.head)

    def test_matching_invalid_settings(self):
        for key, value in (("channelThreshold", None), ("channelThreshold", -1), ("channelThreshold", 8.0),
                           ("channelThreshold", 33), ("channelThreshold", False), ("scale", 0),
                           ("fontSmoothing", 0), ("match", True), ("match", float("inf"))):
            with self.subTest(key=key, value=value), self.assertRaisesRegex(ValueError, key):
                for folder in (self.base, self.head):
                    self.save(folder, {**self.report(), key: value})
                paired(self.base, self.head)
        report = self.report()
        del report["scale"]
        for folder in (self.base, self.head):
            self.save(folder, report)
        with self.assertRaisesRegex(ValueError, "scale"):
            paired(self.base, self.head)

    def test_duplicate_keys_and_file_names(self):
        path = self.head / "scores.json"
        path.write_text('{"match": 9, ' + path.read_text()[1:])
        with self.assertRaisesRegex(ValueError, "[Dd]uplicate"):
            paired(self.base, self.head)
        for name in ("icon", "./icon", "a/../icon", ""):
            report = self.report()
            report["results"].append(dict(report["results"][0], name=name))
            for folder in (self.base, self.head):
                self.save(folder, report)
            with self.subTest(name=name), self.assertRaises(ValueError):
                paired(self.base, self.head)

    def test_score_and_reference_drift(self):
        for key, value in (("score", False), ("resvg", float("nan")), ("score", 1.1),
                           ("webkitResvg", 0.1), ("resvgSource", "png"), ("status", "unknown")):
            with self.subTest(key=key), self.assertRaises(ValueError):
                report = self.report()
                report["results"][0][key] = value
                self.save(self.head, report)
                paired(self.base, self.head)
        self.save(self.head, self.report())
        for file in ("svg/icon.svg", "webkit/icon.png", "resvg/icon.png"):
            path = self.head / file
            path.write_bytes(b"different")
            with self.subTest(file=file), self.assertRaises(ValueError):
                paired(self.base, self.head)
            path.write_bytes(b"identical")

    def test_reference_coverage_survives_render_failure(self):
        report = self.report()
        row = report["results"][0]
        del row["score"], row["resvg"]
        row["status"] = "swiftdraw-failed"
        self.save(self.head, report)
        paired(self.base, self.head)  # The independent references still agree.
        self.assertEqual(comparator["classify"](row, .01), "no output")
        report = self.report()
        row = report["results"][0]
        del row["webkitResvg"], row["resvg"]
        for folder in (self.base, self.head):
            self.save(folder, report)
        with self.assertRaises(ValueError):
            paired(self.base, self.head)
        for folder in (self.base, self.head):
            (folder / "resvg/icon.png").unlink()
        paired(self.base, self.head)
        for folder in (self.base, self.head):
            (folder / "webkit/icon.png").unlink()
        with self.assertRaises(ValueError):
            paired(self.base, self.head)
        del row["score"]
        row["status"] = "no-reference"
        for folder in (self.base, self.head):
            self.save(folder, report)
        paired(self.base, self.head)
        self.assertEqual(comparator["classify"](row, .01), "no reference")


if __name__ == "__main__":
    unittest.main()
