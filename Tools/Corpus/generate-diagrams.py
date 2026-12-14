#!/usr/bin/env python3
"""Regenerate original diagrams with pinned browser builds. Not needed to run the tests."""
import hashlib
import html
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import xml.etree.ElementTree as ET


ROOT = Path(__file__).resolve().parent
OUTPUT = ROOT / "Fixtures" / "diagrams"
CHROME = os.environ.get("CHROME", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
MERMAID = {
    "10.9.5": "616a109f19cd186842e11d45b35ac07456b3a75513310f6ea075351aa430b1e2",
    "11.17.2": "581ed7d74bd9048d0e3a91363927d72ef22942d7722546b27f7cc29e35390eb8",
    "12.4.1": "9b5293fd4b93ee841010d1089147c585d2a29a7f9605070d2a0d8d3c32f90820",
}
DRAWIO = (
    "https://raw.githubusercontent.com/jgraph/drawio/v32.8.3/src/main/webapp/js/viewer-static.min.js",
    "8fbdeefb7db580854ccb0815ad102e4d4e4c21cb00114dbd21d62e402663228c",
)
VIZ = (
    "https://cdn.jsdelivr.net/npm/@viz-js/viz@3.32.0/dist/viz-global.js",
    "b38fbaae1712eb5bf52e3e34da8f85d0b8cedff55f81bd4e2905f8e1ec77eb96",
)
EXCALIDRAW = [
    ("https://cdn.jsdelivr.net/npm/react@18.3.1/umd/react.production.min.js",
     "d949f1c3687aedadcedac85261865f29b17cd273997e7f6b2bfc53b2f9d4c4dd"),
    ("https://cdn.jsdelivr.net/npm/react-dom@18.3.1/umd/react-dom.production.min.js",
     "35f4f974f4b2bcd44da73963347f8952e341f83909e4498227d4e26b98f66f0d"),
    ("https://cdn.jsdelivr.net/npm/@excalidraw/excalidraw@0.17.6/dist/excalidraw.production.min.js",
     "27b133f845543f091aa518924b5b2fdd7eb52a9e490de100b9bc3bfd2ae2f314"),
]

# Only process local, fixed inputs inside a disposable offline profile.
PAGE = """<!doctype html><meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline' 'wasm-unsafe-eval' file:; style-src 'unsafe-inline'; img-src data:">
<body><div id="host" style="width: 1200px; height: 600px"></div><pre id="result"></pre>
LIBRARIES
<script>
(async () => {
  const output = document.getElementById("result");
  try {
    const svg = await (async () => { SCRIPT })();
    output.textContent = JSON.stringify(svg);
  } catch (err) { output.textContent = String(err) + " " + err.stack; }
})();
</script>"""

FLOW = """
mermaid.initialize({
  startOnLoad: false, securityLevel: "strict",
  deterministicIds: true, deterministicIDSeed: "topology", fontFamily: "Helvetica",
  flowchart: {htmlLabels: true, useMaxWidth: false},
});
const source = `flowchart LR
    A[Read] -->|input| B{Valid?}
    B -->|Yes| C[Store]
    B -->|No| D[Retry]`;
return (await mermaid.render("topology", source)).svg;
"""

# Draw.io's browser exporter with XHTML and switch fallbacks.
GRAPH = """
const graph = new Graph(document.getElementById("host"));
const parent = graph.getDefaultParent();
const style = "rounded=1;whiteSpace=wrap;html=1;fontSize=15;strokeColor=#131f34;fillColor=#eaf3ff;";
graph.getModel().beginUpdate();
try {
  const start = graph.insertVertex(parent, "1", "<b>Gateway</b><br/>port 80", 10, 10, 128, 80, style);
  const end = graph.insertVertex(parent, "2", "<b>Worker</b><br/>port 90", 215, 10, 128, 80, style);
  graph.insertEdge(parent, "3", "", start, end, "strokeColor=#131f34;endArrow=block;strokeWidth=2;");
} finally {
  graph.getModel().endUpdate();
}
const svg = graph.getSvg(null, 1, 8);
// Draw.io assigns a new random CSS selector to every export.
return new XMLSerializer().serializeToString(svg).replaceAll(svg.id, "ge-svg-gateway");
"""

DOT = """
const viz = await Viz.instance();
return viz.renderString(`digraph Clock {
    rankdir=LR;
    node [fontname="Helvetica", shape=box, style="filled,rounded", fillcolor="#dcefeb"];
    Scheduler -> Tick -> { Audio Video };
}`, { format: "svg" });
"""

SKETCH = """
const api = ExcalidrawLib;
const elements = api.convertToExcalidrawElements([
    { type: "ellipse", x: 10, y: 10, width: 80, height: 80, backgroundColor: "#f3d9fa" },
    { type: "arrow", x: 100, y: 50, points: [[0,0],[76,0]], endArrowhead: "arrow" },
    { type: "rectangle", x: 188, y: 10, width: 128, height: 80, backgroundColor: "#d3f9d8" }
]);
elements.forEach((el, i) => { el.seed = 777 + i; el.id = "node" + i; });
const svg = await api.exportToSvg({elements, appState: {exportBackground: false}, files: {}});
// The drawing has no text. Delete the unused external font declarations.
svg.querySelectorAll("style").forEach(node => node.remove());
return new XMLSerializer().serializeToString(svg);
"""


def export(name, libraries, script):
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        tags = []
        for i, (url, digest) in enumerate(libraries):
            library = tmp / f"library-{i}.js"
            subprocess.run(["curl", "--fail", "--silent", "--show-error", "--location",
                            "--proto", "=https", "--max-time", "120", url, "--output", library], check=True)
            if hashlib.sha256(library.read_bytes()).hexdigest() != digest:
                raise RuntimeError(f"Unexpected digest for {url}")
            tags.append(f'<script src="{library.name}"></script>')
        host = tmp / "index.html"
        host.write_text(PAGE.replace("LIBRARIES", "\n".join(tags)).replace("SCRIPT", script), encoding="utf-8")
        command = [
            CHROME, "--headless", "--no-first-run", "--disable-gpu", "--no-default-browser-check",
            "--disable-background-networking", "--disable-sync", "--disable-component-update",
            "--host-resolver-rules=MAP * ~NOTFOUND", "--proxy-server=127.0.0.1:9",
            "--proxy-bypass-list=<-loopback>", f"--user-data-dir={tmp}/profile",
            "--window-size=1440,900", "--virtual-time-budget=30000", "--dump-dom", host.as_uri(),
        ]
        result = subprocess.run(command, check=True, capture_output=True, text=True, timeout=120)
        match = re.search('<pre id="result">(.*?)</pre>', result.stdout, flags=re.DOTALL)
        payload = html.unescape(match.group(1)) if match else ""
        if not payload.startswith('"'):
            raise RuntimeError(payload[:1200] or result.stderr[:1200])
        svg = json.loads(payload)
        if ET.fromstring(svg).tag != "{http://www.w3.org/2000/svg}svg" or "file://" in svg:
            raise RuntimeError(f"Invalid export {name}")
        normalized = "\n".join(line.rstrip() for line in svg.strip().splitlines())
        (OUTPUT / f"{name}.svg").write_text(normalized + "\n", encoding="utf-8")
        print(name, len(normalized.encode("utf-8")) + 1, "bytes")


if __name__ == "__main__":
    for version, digest in MERMAID.items():
        url = f"https://cdn.jsdelivr.net/npm/mermaid@{version}/dist/mermaid.min.js"
        export("mermaid-" + version, [(url, digest)], FLOW)
    export("drawio-32.8.3", [DRAWIO], GRAPH)
    export("graphviz", [VIZ], DOT)
    export("excalidraw-0.17.6", EXCALIDRAW, SKETCH)
