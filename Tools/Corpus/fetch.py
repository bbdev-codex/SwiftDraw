#!/usr/bin/env python3
"""Acquire pinned, optional SVG suites under .build. Never used in a package or application."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import tarfile
import tempfile


ROOT = Path(__file__).resolve().parents[2] / ".build"
CACHE = ROOT / "corpus-downloads"
OUTPUT = ROOT / "corpus-inputs"
RESVG = (
    "https://codeload.github.com/linebender/resvg/tar.gz/refs/tags/v0.51.0",
    "ea1217acbbc07a5260ebf824503cb75d4080493485235cbe67f97e7921b076ba",
)
W3C = (
    "https://www.w3.org/Graphics/SVG/Test/20110816/archives/W3C_SVG_11_TestSuite.tar.gz",
    "b5f46cca1ad79b670f9179770b2366c57efd5c671d084144090feab4b7ff1030",
)
# The build result in the upstream README can change independently of a release.
WORKFLOW_BADGE = (
    "https://github.com/swhitty/SwiftDraw/actions/workflows/build.yml/badge.svg",
    "052bc9eaea1744e860f382f618f1146be38e27dfd499bb29c253bcd1827fad60",
)
# Static SVG 1.1 tests only. The W3C test harness, scripts and animation tests aren't needed here.
STATIC_CASES = """
    color-prop-01-b coords-coord-01-t coords-trans-01-b coords-units-01-b coords-viewattr-01-b
    filters-blend-01-b filters-comptran-01-b filters-gauss-01-b filters-offset-01-b
    masking-mask-01-b masking-opacity-01-b masking-path-01-b
    painting-fill-01-t painting-render-01-b painting-stroke-01-t
    paths-data-01-t pservers-grad-01-b pservers-pattern-01-b render-elems-01-t render-groups-01-b
    shapes-circle-01-t shapes-ellipse-01-t shapes-line-01-t shapes-polygon-01-t shapes-polyline-01-t shapes-rect-01-t
    struct-defs-01-t struct-group-01-t struct-symbol-01-b struct-use-01-t
    styling-css-01-b styling-elem-01-b styling-inherit-01-b styling-pres-01-t
    text-align-01-b text-bidi-01-t text-fonts-01-t text-path-01-b text-spacing-01-b text-tspan-01-b text-ws-01-t
""".split()
W3C_FILES = {
    "images/copyright-documents-19990405.html",
    "images/20x20.png", "images/inline2.png", "images/sign.png", "images/struct-symbol-01.png",
    "resources/FreeSerif.svg", "resources/FreeSerifBold.svg", "resources/FreeSerifBoldItalic.svg",
    "resources/FreeSerifItalic.svg", "resources/SVGFreeSans.svg",
}
W3C_FILES.update(f"{kind}/{name}.{kind}" for kind in ("svg", "png") for name in STATIC_CASES)

# Preserve relative paths, linked images and the respective license in each source tree.
PROJECTS = {
    "lowRISC/ibex": ("9e035cd6f950fd7481bffec9ddc61727295c1fdf", {
        "LICENSE": "cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30",
        "NOTICE": "21b2cb02046e122bfb3671adb532f1a237110864ac060ae434b8228fd3f13d9d",
        "doc/03_reference/images/blockdiagram.svg": "bb73fd3a06ea9a230a228795cae3d34ed1adfc351931f37c6e75c0c10476cf86",
    }),
    "d2l-ai/d2l-en": ("23d7a5aecceee57d1292c56e90cce307f183bb0a", {
        "LICENSE": "a39a4b3d0f411a8217b7c6dd35dc8b06003784ce32d3593d0d2d780a7e9c2f8c",
        "chapter_preliminaries/calculus.md": "a325c626fd77f5be37d32579cd0a5cf4a75c9179c995bce08baa487e05026419",
        "chapter_recurrent-neural-networks/sequence.md":
            "081422a2ae56a90198f75a0798b1f61b2a71ab2a8c7d36902dc87872f0320cac",
        "img/polygon-circle.svg": "12d64e24aecbdf958cd54dadd6a2595c1d3a5528db6fc42ea33f5e2311d9f822",
        "img/sequence-model.svg": "5b092f566f246d8caeb29f68f25b7105fa1fe4cb439422a88a439ec01ac3c0ac",
        "img/ftse100.png": "fd1d81ababf6aabc6bbc280ac1a9f059744412ab78395884403c48a163f547e5",
    }),
}


def download(url, digest, offline, *, section=None, mismatch_hint=""):
    cached = CACHE / digest
    if not cached.is_file():
        if offline:
            raise RuntimeError(f"Not cached: {url}")
        with tempfile.TemporaryDirectory(dir=CACHE) as tmp:
            target = Path(tmp) / "source"
            subprocess.run([
                "curl", "--fail", "--silent", "--show-error", "--location", "--proto", "=https",
                "--retry", "2", "--max-time", "180", "--max-filesize", "24000000", url, "--output", target,
            ], check=True)
            if section:
                # Pin the complete notice rather than W3C's changing site navigation and footer.
                data = target.read_bytes()
                start = data.index(section[0])
                target.write_bytes(data[start:data.index(section[1], start)])
            observed = hashlib.sha256(target.read_bytes()).hexdigest()
            if observed != digest:
                raise RuntimeError(f"Unexpected SHA-256 for {url}. Expected {digest}, got {observed}.{mismatch_hint}")
            target.replace(cached)
    if hashlib.sha256(cached.read_bytes()).hexdigest() != digest:
        raise RuntimeError(f"Cached file does not match {url}: {cached}")
    return cached


def acquire_workflow_badge(destination, offline):
    url, digest = WORKFLOW_BADGE
    source = download(
        url, digest, offline,
        mismatch_hint=" The workflow status or template may have changed. Try --offline with a verified cache.",
    )
    destination.mkdir()
    (destination / "github-actions.svg").write_bytes(source.read_bytes())
    (destination / "NOTICE.txt").write_text(
        "GitHub Actions workflow badge for swhitty/SwiftDraw, build - passing, 2026-12-15\n"
        f"Source {url}\nSHA-256 {digest}\n"
        "Unmodified GitHub artwork for local verification. No license is granted by SwiftDraw.\n"
        "https://docs.github.com/en/actions/how-tos/monitor-workflows/add-a-status-badge\n"
        "https://brand.github.com/foundations/logo\n",
        encoding="utf-8",
    )


def acquire_specification(destination, offline):
    """Keep the SVG 2 worked example and its W3C notice separate from the SVG 1.1 test suite."""
    source = "https://www.w3.org/TR/2026/CR-SVG2-20261006/images/coords/PreserveAspectRatio.svg"
    notice = download(
        "https://www.w3.org/Consortium/Legal/2023/copyright-software-short-notice.html",
        "567facafa2445a00381d523ea42d030a36a96e5971fb0ccb47528294082fc8a1", offline,
        section=(b"<h1>$name_of_software", b"</body>"),
    ).read_text(encoding="utf-8")
    terms = download(
        "https://www.w3.org/copyright/software-license-2023/",
        "d895a1cdfd6125c1884c34b841f0c9b278afadac5c1ff24e8bd640d8e29c4457", offline,
        section=(b"<p>This work is being provided", b'<h2 id="versions">'),
    ).read_text(encoding="utf-8")
    notice = (notice.replace("$name_of_software", "SVG 2, Example PreserveAspectRatio")
              .replace("$distribution_URI", source).replace("[$year-of-software]", "2026"))
    destination.mkdir()
    (destination / "NOTICE.html").write_text(
        '<!doctype html><meta charset="utf-8"><base href="https://www.w3.org/"><title>W3C notice</title>\n'
        + notice + "<p>The SVG is unchanged. The short notice and license are collected here.</p>\n" + terms,
        encoding="utf-8",
    )
    svg = download(source, "f6d8bcb14165dde0389c46b347c7fcfe9d816e9b22f62cfc3944eb938b5421c6", offline)
    (destination / "PreserveAspectRatio.svg").write_bytes(svg.read_bytes())


def resvg_path(path):
    prefix = "resvg-0.51.0/crates/resvg/"
    if not path.startswith(prefix):
        return None
    name = path[len(prefix):]
    if name.startswith(("tests/tests/", "tests/resources/", "tests/fonts/")):
        return name[len("tests/"):]
    if name in {"LICENSE-APACHE", "LICENSE-MIT", "tests/README.md"}:
        return Path(name).name
    return None


def extract(archive, select, destination):
    # Read only selected regular files. Don't restore permissions or follow archive links.
    remaining = 32 * 1024 * 1024
    with tarfile.open(archive, "r:gz") as stream:
        for member in stream:
            relative = select(member.name) if member.isfile() else None
            if not relative:
                continue
            path = Path(relative)
            remaining -= member.size
            if path.is_absolute() or ".." in path.parts or remaining < 0:
                raise ValueError(f"Unexpected archive member {member.name}")
            output = destination / path
            output.parent.mkdir(parents=True, exist_ok=True)
            with stream.extractfile(member) as source, output.open("xb") as target:
                target.write(source.read())


def copy_probes(destination, manifest, folder):
    # Copy the named, self-contained resvg probes into a small tree with the same relative paths.
    # This permits fast reruns without executing every single test on each edit.
    probes = json.loads(Path(__file__).with_name(manifest).read_text(encoding="utf-8"))
    for name in probes:
        if Path(name).is_absolute() or ".." in Path(name).parts:
            raise ValueError(name)
        for suffix in (".svg", ".png"):
            source = destination / "resvg" / "tests" / (name + suffix)
            target = destination / "resvg" / folder / (name + suffix)
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(source.read_bytes())


def acquire_project(destination, project, offline):
    revision, files = PROJECTS[project]
    for path, digest in files.items():
        url = f"https://raw.githubusercontent.com/{project}/{revision}/{path}"
        source = download(url, digest, offline)
        output = destination / "field" / project / path
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_bytes(source.read_bytes())


def acquire(destination, offline):
    extract(download(*RESVG, offline), resvg_path, destination / "resvg")
    extract(download(*W3C, offline), lambda name: name if name in W3C_FILES else None, destination / "w3c")
    copy_probes(destination, "resvg-regions.json", "selected")
    copy_probes(destination, "review-regions.json", "review")
    for name in W3C_FILES:
        if not (destination / "w3c" / name).is_file():
            raise FileNotFoundError(name)
    for project in PROJECTS:
        acquire_project(destination, project, offline)
    for path, expected in [("resvg/tests", 1820), ("w3c/svg", len(STATIC_CASES)), ("field", 3)]:
        count = len(list((destination / path).rglob("*.svg")))
        if count != expected:
            raise RuntimeError(f"Unexpected SVG count for {path}: expected {expected}, got {count}")
        print(path, count, "SVGs")


def main(arguments=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--offline", action="store_true", help="only use verified local downloads")
    subset = parser.add_mutually_exclusive_group()
    subset.add_argument("--specification", action="store_true", help="only fetch the SVG 2 viewport example")
    subset.add_argument("--workflow-badge", action="store_true", help="only fetch the pinned GitHub Actions badge")
    subset.add_argument("--project", choices=PROJECTS, help="only fetch the pinned files for one field project")
    parser.add_argument("--output", type=Path, help="new directory to create")
    args = parser.parse_args(arguments)
    if args.output is None:
        if args.project:
            args.output = ROOT / ("corpus-" + args.project.replace("/", "-"))
        elif args.workflow_badge:
            args.output = ROOT / "corpus-workflow-badge"
        else:
            args.output = ROOT / "corpus-specification" if args.specification else OUTPUT
    CACHE.mkdir(parents=True, exist_ok=True)
    if args.output.exists():
        parser.error(f"{args.output} already exists. Use --output for a fresh directory.")
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=args.output.parent) as tmp:
        folder = Path(tmp) / "inputs"
        if args.specification:
            acquire_specification(folder, args.offline)
        elif args.workflow_badge:
            acquire_workflow_badge(folder, args.offline)
        elif args.project:
            acquire_project(folder, args.project, args.offline)
        else:
            acquire(folder, args.offline)
        folder.rename(args.output)
    print("Extracted to", args.output)


if __name__ == "__main__":
    main()
