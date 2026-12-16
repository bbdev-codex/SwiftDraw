#!/usr/bin/env python3
# SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.
"""Package existing CSS checks. Never invoke a renderer or modify an input."""
import argparse
from hashlib import sha256
import io
import json
from pathlib import Path
import re
import runpy
import subprocess
import tempfile

review = runpy.run_path(str(Path(__file__).with_name("compare-css.py")))
require, digest = review["require"], review["digest"]
names, tools = review["NAMES"], review["TOOLS"]


def source_pins(repo, revision):
    def git(*args, data=None):
        return subprocess.check_output(["git", "-C", str(repo), *args], input=data)
    require(re.fullmatch("[0-9a-f]{40}", revision), "supply a full commit ID")
    inputs = ("Package.swift", "DOM/Sources", "SwiftDraw/Sources", "WOFF/Sources")
    paths = git("ls-tree", "-r", "--name-only", revision, "--", *inputs).decode().splitlines()
    batch = "".join(f"{revision}:{path}\n" for path in paths).encode()
    blobs = io.BytesIO(git("cat-file", "--batch", data=batch))
    result = {}
    for path in paths:
        _, kind, size = blobs.readline().split()
        require(kind == b"blob", "expected source blob")
        result[path] = sha256(blobs.read(int(size))).hexdigest()
        require(blobs.read(1) == b"\n", "invalid Git response")
    return result


def pins(path, basenames=False):
    rows = []
    for line in path.read_text(encoding="utf-8").splitlines():
        value, name = line.split("  ", 1)
        require(re.fullmatch("[0-9a-f]{64}", value), "malformed SHA-256")
        rows.append((Path(name).name if basenames else name, value))
    return review["unique"](rows)


def capture(args, out):
    before, after = args.tools / "source-before", args.tools / "source-after"
    require(before.read_bytes() == after.read_bytes() and pins(before) == source_pins(args.repo, args.revision),
            "the recorded library sources do not match the requested commit")
    (out / "sources.sha256").write_bytes(before.read_bytes())
    regions = args.inputs / "regions.json"
    (out / "regions.json").write_bytes(regions.read_bytes())
    scale = str(args.scale)
    meta = {"revision": args.revision, "scale": args.scale}
    for group, source, run in (("probes", "probes", args.probes), ("controls", "expected", args.controls)):
        recorded = pins(run / "hashes", basenames=True)
        expected = {name + ".svg": digest(args.inputs / source / (name + ".svg")) for name in names}
        expected["regions.json"] = digest(regions)
        require(recorded.keys() == tools | expected.keys() and all(recorded[k] == v for k, v in expected.items()),
                f"{run}: source or manifest drift")
        binaries = {key: recorded[key] for key in tools}
        require(binaries == meta.setdefault("tools", binaries), "inconsistent tool pins")
        for tool in ("swiftdrawcli", "swiftdraw-pdf-diff"):
            require(binaries[tool] == digest(args.tools / tool), f"{tool} changed")
        for suffix, roles in (("", ("svg", "swiftdraw", "webkit", "resvg")), ("-pdf", ("pages", "direct", "pdf"))):
            src, dst = run / (scale + suffix), out / (group + suffix)
            dst.mkdir()
            (dst / "checks.json").write_bytes((src / "checks.json").read_bytes())
            if suffix:
                (dst / "pdf-scores.json").write_bytes((src / "pdf-scores.json").read_bytes())
            else:
                scores = review["read"](src / "scores.json")
                require(Path(scores["swiftdraw"]).name == "swiftdrawcli", "unexpected CLI identifier")
                scores["swiftdraw"] = "swiftdrawcli"
                (dst / "scores.json").write_bytes((json.dumps(scores, indent=2, sort_keys=True) + "\n").encode())
            for role in roles:
                ext = {"svg": ".svg", "pages": ".pdf"}.get(role, ".png")
                (dst / role).mkdir()
                for name in names:
                    path = Path(role) / (name + ext)
                    data = (src / path).read_bytes()
                    if role == "svg":
                        require(sha256(data).hexdigest() == expected[path.name], f"{path}: SVG changed")
                    (dst / path).write_bytes(data)
    (out / "capture.json").write_bytes((json.dumps(meta, indent=2, sort_keys=True) + "\n").encode())
    (out / "SHA256SUMS").write_bytes(review["inventory"](out))
    review["inspect"](out)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    parser.add_argument("--repo", type=Path, default=Path.cwd())
    parser.add_argument("--revision", required=True)
    parser.add_argument("--scale", type=int, choices=(1, 2, 3), default=2)
    for name in ("inputs", "probes", "controls", "tools"):
        parser.add_argument("--" + name, type=Path, required=True)
    args = parser.parse_args()
    if args.out.exists():
        parser.error("use a new output directory")
    try:
        with tempfile.TemporaryDirectory(dir=args.out.parent) as tmp:
            out = Path(tmp) / "capture"
            out.mkdir()
            capture(args, out)
            out.rename(args.out)
    except (OSError, ValueError, KeyError, TypeError, subprocess.CalledProcessError) as error:
        parser.error(str(error))
