#!/usr/bin/env python3
"""Build a temporary macOS client using the Swift examples from the two guides."""

import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile


HERE = Path(__file__).resolve().parent
DOCS = HERE.parents[1] / "Documentation"


def examples(name):
    text = (DOCS / name).read_text(encoding="utf-8")
    return re.findall(r"^```swift\n(.*?)^```$", text, re.MULTILINE | re.DOTALL)


def check(directory):
    package, product, page, paint, replay = examples("NativeRendering.md")
    (icon,) = examples("ResourceLimits.md")
    revision = re.search(r'revision: "([0-9a-f]{40})"', package)
    if not revision:
        raise ValueError("The installation guide must name the full tested commit")
    manifest = f"""// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "Examples",
    platforms: [.macOS(.v14)],
    dependencies: [{package.strip()}],
    targets: [.executableTarget(name: "Examples", dependencies: [{product.strip()}])]
)
"""
    (directory / "Package.swift").write_text(manifest, encoding="utf-8")
    source = directory / "Sources/Examples"
    source.mkdir(parents=True)
    shutil.copyfile(HERE / "main.swift", source / "main.swift")
    function = "func replay(_ svg: SVG, _ page: CGPDFPage, into context: CGContext) {\n" + replay + "}\n"
    (source / "Examples.swift").write_text("\n".join([page, paint, icon, function]), encoding="utf-8")

    subprocess.run(["swift", "run", "-j", "1", "Examples"], cwd=directory, check=True)
    (pin,) = json.loads((directory / "Package.resolved").read_text(encoding="utf-8"))["pins"]
    if pin["identity"] != "swiftdraw" or pin["state"]["revision"] != revision.group(1):
        raise ValueError("The example did not use the documented SwiftDraw revision")
    print("Checked SwiftDraw", revision.group(1))


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="swiftdraw-examples-") as scratch:
        check(Path(scratch))
