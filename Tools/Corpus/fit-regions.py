#!/usr/bin/env python3
"""Map a region manifest to a separate, automatically sized single-file PDF run."""
import argparse
import json
from pathlib import Path


def fit(fixture, size):
    """Round both edges to the nearest point, taking exact ties toward the higher coordinate."""
    width, height = fixture["size"]
    target_width, target_height = size
    if min(width, height, target_width, target_height) <= 0:
        raise ValueError("Expected positive source and target dimensions")

    def edge(value, source, target):
        if not 0 <= value <= source:
            raise ValueError("Region outside its original viewport")
        return (2 * value * target + source) // (2 * source)

    checks = []
    for check in fixture["checks"]:
        x, y, w, h = check["rect"]
        left, right = (edge(v, width, target_width) for v in (x, x + w))
        top, bottom = (edge(v, height, target_height) for v in (y, y + h))
        if left >= right or top >= bottom:
            raise ValueError(f"Region collapsed at the fitted size: {check['label']}")
        checks.append({**check, "rect": [left, top, right - left, bottom - top]})
    return {**fixture, "size": size, "checks": checks}


def mapped(manifest, key, report):
    rows = report["results"]
    scale = report["scale"]
    if len(rows) != 1 or scale not in (1, 2, 3):
        raise ValueError("Expected one PDF result with a supported scale")
    row = rows[0]
    name = row["name"]
    if name not in (key, Path(key).name) or "error" in row:
        raise ValueError("Expected a successful render of the requested file")
    pixels = [row["pixels"][k] for k in ("width", "height")]
    if any(v <= 0 or v % scale for v in pixels):
        raise ValueError("The fitted image must map to whole points at the report scale")
    return {name: fit(manifest[key], [v // scale for v in pixels])}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path, help="original region manifest")
    parser.add_argument("key", help="full drawing name in the original manifest")
    parser.add_argument("report", type=Path, help="separate fitted PDF report directory")
    parser.add_argument("output", type=Path, help="new region manifest for swiftdraw-diff check")
    args = parser.parse_args()
    source = json.loads(args.manifest.read_text(encoding="utf-8"))
    scores = json.loads((args.report / "pdf-scores.json").read_text(encoding="utf-8"))
    result = mapped(source, args.key, scores)
    with args.output.open("x", encoding="utf-8") as file:
        file.write(json.dumps(result, indent=2) + "\n")
