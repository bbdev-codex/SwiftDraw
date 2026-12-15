#!/usr/bin/env python3
"""Check font choice against the same renderer's five reference labels."""
import argparse
import base64
import hashlib
import json
from pathlib import Path


def cases():
    fixture = Path(__file__).resolve().parents[2] / "SwiftDraw/Tests/Test.bundle/Silkscreen-Regular.woff2"
    family = fixture.read_bytes()
    encoded = base64.b64encode(family).decode("ascii")
    embedded = f"url('data:font/woff2;base64,{encoded}') format('woff2')"

    def face(alias, source):
        return f"<style>@font-face {{ font-family: '{alias}'; src: {source}; }}</style>"

    generic_face = face("serif", embedded)
    local = face("MyLabel", "local('Courier-Bold')")
    custom = face("ScreenType", embedded)
    german = face("Straße", embedded)
    accent = face("Résumé", embedded)
    # Each entry supplies a family list, font declaration and the expected matching drawing.
    return {
        "plain": ("Helvetica", "", "plain"),
        "generic": ("serif, Helvetica", "", "generic"),
        "generic-unquoted": ("SERIF, Helvetica", generic_face, "generic"),
        "generic-quoted": ("'SERIF', Helvetica", generic_face, "embedded"),
        "installed": ("Courier, Helvetica", "", "installed"),
        "installed-folded": ("cOuRiEr, Helvetica", "", "installed"),
        "installed-missing": ("NoSuchProbe, Helvetica", "", "plain"),
        "local": ("MyLabel, Helvetica", local, "local"),
        "local-alias": ("mYlAbEl, Helvetica", local, "local"),
        "local-source": ("MyLabel, Helvetica", face("MyLabel", "local('cOuRiEr-BoLd')"), "local"),
        "local-missing": ("MyLabel, Helvetica", face("MyLabel", "local('NoSuchProbe')"), "plain"),
        "embedded": ("ScreenType, Helvetica", custom, "embedded"),
        "embedded-folded": ("sCrEeNtYpE, Helvetica", custom, "embedded"),
        "embedded-missing": ("AnotherScreen, Helvetica", custom, "plain"),
        "embedded-german": ("Straße, Helvetica", german, "embedded"),
        "embedded-german-folded": ("STRASSE, Helvetica", german, "embedded"),
        "embedded-accent": ("RÉSUMÉ, Helvetica", accent, "embedded"),
        "embedded-decomposed": ("Re\u0301sume\u0301, Helvetica", accent, "plain"),
        "embedded-no-accent": ("Resume, Helvetica", accent, "plain"),
    }


def generate(out):
    out.mkdir(parents=True)
    images = out / "svg"
    images.mkdir()
    fixtures = cases()
    for name, (family, defines, _) in fixtures.items():
        svg = (
            '<svg xmlns="http://www.w3.org/2000/svg" width="640" height="80">'
            f'{defines}<text x="14" y="52" font-size="32" font-family="{family}" fill="#183245">'
            'Every leaf 111 WWW</text></svg>\n'
        )
        (images / f"{name}.svg").write_bytes(svg.encode("utf-8"))
    (out / "regions.json").write_text(json.dumps(manifest(fixtures), indent=2) + "\n", encoding="utf-8")


def manifest(fixtures):
    checks = [
        {"label": "Visible label", "rect": [10, 5, 620, 67], "color": "#183245",
         "tolerance": 42, "coverage": [1, 40]},
    ]
    for edge, rect in [("left", [0, 0, 8, 80]), ("right", [632, 0, 8, 80]),
                       ("top", [0, 0, 640, 5]), ("bottom", [0, 72, 640, 8])]:
        checks.append({"label": f"Clear {edge} margin", "rect": rect, "color": "#ffffff",
                       "tolerance": 0, "coverage": [100, 100]})
    checks.append({"label": "Transparent upper edge", "rect": [0, 0, 640, 5], "color": "#000000",
                   "tolerance": 0, "coverage": [100, 100], "matte": "black"})
    return {name: {"size": [640, 80], "checks": checks} for name in fixtures}


def identify(folder, fixtures):
    """Retain every match when an engine renders more than one reference identically."""
    hashes = {
        name: hashlib.sha256((folder / f"{name}.png").read_bytes()).digest()
        for name in fixtures
    }
    references = {}
    for name, (_, _, expected) in fixtures.items():
        if name == expected:
            references.setdefault(hashes[name], []).append(name)
    return {
        name: "+".join(sorted(references.get(digest, ["other"])))
        for name, digest in hashes.items()
    }


def check(report, roles):
    fixtures = cases()
    variants = {name: want for name, (_, _, want) in fixtures.items() if name != want}
    passed = True
    for role in roles:
        labels = identify(report / role, fixtures)
        distinct = all(labels[k] == k for k in fixtures if k not in variants)
        if not distinct:
            print(f"{role} rendered some reference families identically")
        matches = 0
        for name, expected in variants.items():
            if labels[name] == expected:
                matches += 1
            else:
                print(f"{role} {name} matched {labels[name]}, expected {expected}")
        print(f"{role} matched {matches}/{len(variants)} variants")
        passed = passed and distinct and matches == len(variants)
    return passed


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    make = commands.add_parser("generate", help="write the SVGs and region manifest into a new directory")
    make.add_argument("directory", type=Path)
    compare = commands.add_parser("check", help="compare font selections in saved PNGs")
    compare.add_argument("report", type=Path)
    compare.add_argument("roles", nargs="+", choices=["direct", "pdf", "swiftdraw", "webkit", "resvg"])
    args = parser.parse_args()
    if args.action == "generate":
        generate(args.directory)
    elif not check(args.report, args.roles):
        raise SystemExit(1)
