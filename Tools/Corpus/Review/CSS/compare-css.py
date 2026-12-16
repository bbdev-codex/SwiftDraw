#!/usr/bin/env python3
# SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.
"""Compare archived CSS probes and fixed controls without rendering or sampling pixels.

One archive reports that capture. Two require identical inputs and references, and
only the second capture gates success. Exit 1 for a candidate failure, 2 for invalid evidence.
"""
import argparse
import csv
from hashlib import sha256
import json
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
import tempfile

NAMES = ("css-geometry", "css-scope", "css-screen", "css-series")
ROLES = ("swiftdraw", "direct", "pdf", "webkit", "resvg")
GROUPS = ("probes", "controls")
TOOLS = {"swiftdrawcli", "swiftdraw-pdf-diff", "swiftdraw-diff", "webkit-render"}


def require(test, message):
    if not test:
        raise ValueError(message)


def unique(pairs):
    result = dict(pairs)
    require(len(result) == len(pairs), "duplicate JSON key or result")
    return result


def read(path):
    return json.loads(path.read_bytes(), object_pairs_hook=unique)


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def inventory(root):
    files = sorted(p for p in root.rglob("*") if p.is_file() and p != root / "SHA256SUMS")
    return "".join(f"{digest(p)}  {p.relative_to(root).as_posix()}\n" for p in files).encode()


def report_rows(report, names):
    rows = unique([(row["name"], row) for row in report["results"]])
    require(rows.keys() == set(names), "unexpected set of drawings")
    return rows


def checks(folder, roles, scale, spec):
    report = read(folder / "checks.json")
    require(report["candidate"] == roles[0] and report["scale"] == scale and report["expectations"] == spec,
            f"{folder}: inconsistent renderer, scale or expectations")
    rows = unique([((row["file"], row["renderer"]), row) for row in report["results"]])
    require(rows.keys() == {(n, r) for n in NAMES for r in roles}, f"{folder}: missing or extra images")
    for (name, renderer), row in rows.items():
        path = folder / renderer / (name + ".png")
        header = path.read_bytes()[:24]
        require(header == b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR" + struct.pack(">II", 120 * scale, 48 * scale),
                f"{path}: wrong PNG dimensions")
        expected, observed = spec[name]["checks"], row["measurements"]
        require("error" not in row and len(observed) == len(expected) == 3, f"{path}: incomplete observations")
        for rule, item in zip(expected, observed):
            lo, hi = rule["coverage"]
            value = item["coverage"]
            require(item["label"] == rule["label"] and type(value) in (float, int) and 0 <= value <= 100
                    and item["passed"] is (lo <= value <= hi), f"{path}: inconsistent observation")
        yield (name, renderer), (sum(m["passed"] for m in observed),
                                 ",".join(str(m["coverage"]) for m in observed), digest(path))


def recheck(root, tool):
    """Let the existing scorer check disposable copies of the PNG reports."""
    with tempfile.TemporaryDirectory() as work:
        for group in GROUPS:
            for suffix in ("", "-pdf"):
                source = root / (group + suffix)
                copy = shutil.copytree(source, Path(work) / source.name, ignore=shutil.ignore_patterns("checks.json"))
                code = subprocess.run([tool.resolve(), "check", root / "regions.json", copy],
                                      stdout=subprocess.DEVNULL, timeout=30).returncode
                require(code in (0, 1) and read(copy / "checks.json") == read(source / "checks.json"),
                        f"{source}: saved measurements do not reproduce")


def inspect(root, tool=None):
    require((root / "SHA256SUMS").read_bytes() == inventory(root), f"{root}: file inventory or digest changed")
    require((root / "sources.sha256").is_file(), f"{root}: missing source pins")
    meta, spec = read(root / "capture.json"), read(root / "regions.json")
    require(set(spec) == set(NAMES) and all(v["size"] == [120, 48] for v in spec.values()), "wrong manifest")
    require(re.fullmatch("[0-9a-f]{40}", meta["revision"]) and set(meta["tools"]) == TOOLS
            and all(re.fullmatch("[0-9a-f]{64}", h) for h in meta["tools"].values()), "invalid revision or tool pins")
    scale = meta["scale"]
    require(type(scale) is int and scale in (1, 2, 3), "expected scale 1, 2 or 3")
    fixed = {"spec": spec, "scale": scale}
    rows, ok = {}, True
    for group in GROUPS:
        cli, pdf = root / group, root / (group + "-pdf")
        a, b = read(cli / "scores.json"), read(pdf / "pdf-scores.json")
        config = {key: a[key] for key in ("os", "engine", "resvg", "fontSmoothing", "textReference", "channelThreshold")}
        require(config == fixed.setdefault("settings", config) and a["fontSmoothing"] is False
                and a["textReference"] == "resvg" and a["channelThreshold"] == 32 and a["scale"] == b["scale"] == scale
                and a["match"] == b["match"] == 1 and b["filterDownsampling"] == 4, f"{group}: unexpected settings")
        scores, pages = report_rows(a, NAMES), report_rows(b, NAMES)
        images = dict(checks(cli, ("swiftdraw", "webkit", "resvg"), scale, spec))
        images.update(checks(pdf, ("pdf", "direct"), scale, spec))
        for name in NAMES:
            x, y = scores[name], pages[name]
            fixed[group, name] = (digest(cli / "svg" / (name + ".svg")), images[name, "webkit"], images[name, "resvg"],
                                  x["webkitResvg"])
            require(x["status"] == "scored" and not x.get("errors") and x["resvgSource"] == "cli"
                    and x["size"] == {"width": 120, "height": 48}
                    and all(type(x[k]) in (int, float) and 0 <= x[k] <= 1 for k in ("score", "resvg", "webkitResvg")),
                    f"{group}/{name}: missing reference or invalid score")
            page = pdf / "pages" / (name + ".pdf")
            require(y["pageSize"] == [240, 96] and y["pixels"] == {"width": 120 * scale, "height": 48 * scale}
                    and "error" not in y and 0 < y["pdfBytes"] == page.stat().st_size
                    and all(type(y[k]) in (int, float) and 0 <= y[k] <= 100 for k in ("white", "black")),
                    f"{group}/{name}: incomplete PDF report")
            ok &= all(y[k] is False for k in ("missingContent", "directTransparent", "pdfTransparent"))
            ok &= max(y["white"], y["black"]) < b["match"]
            for role in ROLES:
                count, coverage, png = images[name, role]
                if role not in ("webkit", "resvg"):
                    ok &= count == 3
                scores_pct = (f"{100*x['score']:.4f}", f"{100*x['resvg']:.4f}") if role == "swiftdraw" else ("-", "-")
                rows[name, group, role] = (f"{count}/3", coverage, *scores_pct, png)
    for name in NAMES:
        require(fixed["probes", name][0] != fixed["controls", name][0], f"{name}: self-comparison")
    if tool:
        recheck(root, tool)
    return meta["revision"], fixed, rows, ok


def report(before, after=None, tool=None):
    base, reference, left, ok = inspect(before, tool)
    columns = ("checks", "coverage_pct", "vs_webkit_pct", "vs_resvg_pct", "png_sha256")
    data = [(base[:7], left)]
    if after:
        head, candidate, right, ok = inspect(after, tool)
        require(reference == candidate, "source, scale, settings, region or reference drift")
        data = [("before_" + base[:7], left), ("after_" + head[:7], right)]
    writer = csv.writer(sys.stdout, delimiter="\t", lineterminator="\n")
    writer.writerow(["sample", "set", "renderer", *(f"{rev}_{key}" for rev, _ in data for key in columns)])
    for key in sorted(left):
        writer.writerow([*key, *(value for _, table in data for value in table[key])])
    return 0 if ok else 1


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("before", type=Path)
    parser.add_argument("after", type=Path, nargs="?")
    parser.add_argument("--check-tool", type=Path, help="also replay the existing swiftdraw-diff check on copies")
    args = parser.parse_args()
    try:
        sys.exit(report(args.before, args.after, args.check_tool))
    except (OSError, ValueError, KeyError, TypeError, AttributeError, subprocess.SubprocessError) as error:
        parser.error(str(error))
