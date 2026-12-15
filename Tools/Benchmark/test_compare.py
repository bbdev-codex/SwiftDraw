"""Replay the library benchmarks offline, including damaged copies of a real capture."""
from contextlib import redirect_stdout
import io
import json
from pathlib import Path
import runpy
import tempfile
import unittest

HERE = Path(__file__).resolve().parent
report = runpy.run_path(str(HERE / "compare.py"))["report"]
CAPTURE = (HERE / "measurements-c94a862.json").read_text()


class BenchmarkReplayTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.path = Path(scratch.name) / "results.json"

    def rejected(self, content):
        self.path.write_text(content)
        output = io.StringIO()
        with redirect_stdout(output), self.assertRaises(ValueError):
            report(self.path)
        self.assertEqual(output.getvalue(), "")

    def test_archives(self):
        for path in sorted(HERE.glob("measurements-*.json")):
            with self.subTest(path=path.name), redirect_stdout(io.StringIO()) as output:
                report(path)
                self.assertEqual(len(output.getvalue().splitlines()), 14)

    def test_smoke_run(self):
        data = json.loads(CAPTURE)
        data.update(launches=1, repeats=2)
        for group in data["samples"].values():
            for side in ("base", "head"):
                del group[side][1:]
                for key in ("parseMS", "drawMS", "repeatMS", "pdfMS"):
                    group[side][0][key] = [0, 1.25]
        self.path.write_text(json.dumps(data))
        with redirect_stdout(io.StringIO()) as output:
            report(self.path)
        self.assertIn("| chart.svg | 0.000 → 0.000 | 1.250 → 1.250 |", output.getvalue())

    def test_truncated_or_duplicate_json(self):
        self.rejected(CAPTURE[:-20])
        self.rejected(CAPTURE.replace('"launches":', '"launches":1,"launches":', 1))

    def test_capture_settings(self):
        for field, value in (("launches", True), ("launches", 0), ("repeats", 16.0),
                             ("repeats", 1), ("base", ""), ("clientSHA256", "0" * 64)):
            with self.subTest(field=field, value=value):
                data = json.loads(CAPTURE)
                data[field] = value
                self.rejected(json.dumps(data))

    def test_missing_or_extra_drawing(self):
        data = json.loads(CAPTURE)
        data["samples"]["extra.svg"] = data["samples"]["Samples.bundle/chart.svg"]
        self.rejected(json.dumps(data))
        del data["samples"]["extra.svg"], data["samples"]["Samples.bundle/chart.svg"]
        self.rejected(json.dumps(data))

    def test_missing_launch_and_modified_fixture(self):
        for side in ("base", "head"):
            with self.subTest(side=side):
                data = json.loads(CAPTURE)
                data["samples"]["Samples.bundle/chart.svg"][side].pop()
                self.rejected(json.dumps(data))
        data = json.loads(CAPTURE)
        data["samples"]["Samples.bundle/chart.svg"]["sha256"] = "0" * 64
        self.rejected(json.dumps(data))

    def test_damaged_last_trial(self):
        for field, value in (("inputBytes", 1), ("sample", "other.svg"), ("peakResidentBytes", True),
                             ("pdfBytes", 0), ("height", 1), ("width", 1.0), ("drawMS", None),
                             ("parseMS", [1] * 15), ("repeatMS", [False] * 16), ("pdfMS", [-1] * 16),
                             ("parseMS", [float("nan")] * 16), ("drawMS", [float("inf")] * 16),
                             ("repeatMS", [10**400] * 16)):
            with self.subTest(field=field, value=value):
                data = json.loads(CAPTURE)
                trial = data["samples"]["Tools/Corpus/Fixtures/visual/filters.svg"]["head"][-1]
                trial[field] = value
                self.rejected(json.dumps(data))


if __name__ == "__main__":
    unittest.main()
