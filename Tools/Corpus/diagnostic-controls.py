#!/usr/bin/env python3
"""Generate the isolated reference, label and filter controls in RESULTS.md."""
import argparse
import base64
import json
from pathlib import Path


FRAME = (
    '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" '
    'id="root" width="100" height="60">'
)
MARK = '<rect x="30" y="10" width="40" height="40" fill="blue"/>'

# Match EmbeddedSVGTests. The child owns its styles and the parent sets the fit.
CHILD = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10" preserveAspectRatio="xMinYMin slice">
  <style>.ink { fill: blue }</style>
  <rect class="ink" width="10" height="10"/>
</svg>"""


def filtered(child, fit):
    payload = base64.b64encode(child.encode()).decode()
    return f"""<svg width="100" height="60">
  <style>.ink {{ fill: red }}</style>
  <filter id="f" filterUnits="userSpaceOnUse" x="0" y="0" width="100" height="60">
    <feImage x="10" y="10" width="80" height="40" preserveAspectRatio="{fit}"
        href="data:image/svg+xml;base64,{payload}"/>
  </filter>
  <rect width="100" height="60" fill="red" filter="url(#f)"/>
</svg>"""


def references():
    alias = '<use id="target" href="#mark"/>'
    use = '<use href="#target"/>'
    definition = f'<g id="mark">{MARK}</g>'
    target = f'<g id="target">{MARK}</g>'
    return {
        "local-siblings": f'<defs>{alias}{definition}</defs>{use}',
        "local-forward": f'{use}<defs>{definition}{alias}</defs>',
        "local-nested-group": f'<defs><g>{alias}{definition}</g></defs>{use}',
        "local-nested-svg": (
            '<defs><svg id="target" viewBox="0 0 100 60" width="100" height="60">'
            f'{MARK}</svg></defs>{use}'
        ),
        "local-nested-svg-child": f'<svg width="0" height="0">{target}</svg>{use}',
        "local-symbol": f'<symbol id="target" viewBox="0 0 100 60">{MARK}</symbol>{use}',
        "local-symbol-alias": f'<symbol id="target"><use href="#mark"/></symbol><defs>{definition}</defs>{use}',
        "local-subgroup": f'<g display="none">{target}</g>{use}',
        "local-fragment-escape": f'<defs>{target}</defs><use href="#targ%65t"/>',
        "local-xlink": f'<defs>{target}</defs><use xlink:href="#target"/>',
        "local-switch": f'<switch>{MARK}<use href="#missing"/></switch>',
        "local-recursive-self": MARK + '<use id="cycle" href="#cycle"/>',
        "local-recursive-pair": MARK + '<defs><use id="a" href="#b"/><use id="b" href="#a"/></defs><use href="#a"/>',
        "local-recursive-group": MARK + '<g id="ancestor"><use href="#ancestor"/></g>',
        "local-recursive-svg": MARK + '<svg id="ancestor"><use href="#ancestor"/></svg>',
        "local-recursive-root": MARK + '<use href="#root"/>',
        "missing-use": MARK + use,
        "hidden-use": MARK + '<use visibility="hidden" href="#missing"/>',
        "external-use": MARK + '<use href="other.svg#target"/>',
        "missing-text": MARK + '<text><textPath>Unused</textPath><tref href="#lost"/></text>',
        "hidden-text": MARK + '<text display="none"><textPath>Unused</textPath><tref href="#lost"/></text>',
        "unused-text": MARK + '<defs><text id="inactive"><textPath>Unused</textPath><tref href="#lost"/></text></defs>',
        "inactive-switch-text": f'<switch>{MARK}<text><tref href="#lost"/></text></switch>',
    }


def check(x, y, color, label):
    return {"label": label, "rect": [x - 2, y - 2, 4, 4], "color": color, "tolerance": 1, "coverage": [100, 100]}


def blue(x, y):
    return [check(x, y, "#0000ff", f"Blue at {x}, {y}")]


def clear(x, y):
    white = check(x, y, "#ffffff", f"Clear at {x}, {y} over white")
    black = check(x, y, "#000000", f"Clear at {x}, {y} over black")
    black["matte"] = "black"
    return [white, black]


def generate(directory):
    directory.mkdir(parents=True)
    images = directory / "svg"
    images.mkdir()
    regions = {}

    def save(name, svg, checks):
        (images / f"{name}.svg").write_bytes((svg + "\n").encode())
        regions[name] = {"size": [100, 60], "checks": checks}

    for fit, name, flank in [("xMidYMid meet", "meet", clear), ("none", "stretch", blue)]:
        checks = flank(20, 30) + blue(50, 30) + flank(80, 30) + clear(95, 30) + clear(50, 5)
        save(f"filter-{name}", filtered(CHILD, fit), checks)
    save("filter-malformed", filtered("<svg", "none"), clear(50, 30))
    for name, body in references().items():
        save(name, FRAME + body + "</svg>", clear(20, 30) + blue(50, 30) + clear(80, 30))
    (directory / "regions.json").write_text(json.dumps(regions, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="new folder for the SVGs and region manifest")
    generate(parser.parse_args().directory)
