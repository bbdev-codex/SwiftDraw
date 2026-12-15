# Measuring SVG lengths with a ruler

This [original drawing](geometry.svg) uses the [project license](../../../LICENSE.txt).
Read each row from left to right. All eight arrows should match.

| Row | First | Second | Third | Fourth |
| --- | --- | --- | --- | --- |
| Top | Numeric control | `Q` and `q` | `rem` | `vw` and `vh` |
| Bottom | `vi` and `vb` | `vmin` and `vmax` | `ch` | `ic` |

At 96 pixels per inch, 25.4 quarter millimeters span 24 pixels. The root
font size sets `1rem` to 20 units. In the 32-unit group we expect a 16-unit
zero advance in Times and a 32-unit ideograph advance. Font substitutions can
affect those last two checks. The viewport is 400 × 240. The first two arrows
on the lower row use the shorter dimension for horizontal lengths and the
longer one for vertical lengths.

The [24 checks](../length-regions.json) require each shaft to cover
a 60 × 24 rectangle starting at (12, 48) inside its 100 × 120 cell.
Exactly 12% of the cell must be blue. The first measurement catches
short or displaced shafts. The area check catches excess paint. A
separate check verifies the orange tip, which can survive a missing shaft.

The [document lengths sample](../../../Samples.bundle/document-lengths.svg)
shows three rows of identical bars. In the middle row a dashed line uses
the root font size for its thickness and viewport lengths for its dashes.
In the last row, percentages refer to a nested viewBox and viewport units
refer to the outer drawing. The [11 bar checks](../document-regions.json)
verify each 48 × 16 area, the absence of exposed red guides and the total
coverage of the nine bars. Run them with the
[sample checks](../README.md#running-all-sample-checks-together).

Use the [comparison tools](../README.md) at the SwiftDraw root. Set
`revision`, `cli` and `pdf_tool` for each build. Use a fresh output path
for each run. Inspect each report even if both renderers agree.

```sh
regions=Tools/Corpus/length-regions.json
input=Tools/Corpus/LengthUnits
for scale in 1 2 3; do
  output=".build/lengths-$revision-${scale}x"
  "$diff_tool" report --swiftdraw-path "$cli" --resvg --jobs 1 \
    --scale "$scale" --out "$output" "$input"
  "$diff_tool" check "$regions" "$output"
  "$pdf_tool" --scale "$scale" --filter-downsampling 4 \
    --regions "$regions" --out "$output-pdf" "$input"
done
```
