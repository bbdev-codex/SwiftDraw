# Test Fonts

## Original split fonts

The fork supplies two tiny TrueType fixtures under the project's
[zlib license](../../../LICENSE.txt). The [generator](../../../Tools/Corpus/font-subsets.py)
creates both fonts from rectangles without using any third-party font.
Each font uses the PostScript name `SwiftDrawSplit-Regular` and one
visible glyph with ID 1. The shared names and IDs are intentional.

| File | Character | Ink at 40 pt | Advance |
| --- | --- | --- | --- |
| SplitA.ttf | A (U+0041) | 8 × 28 pt | 16 pt |
| SplitB.ttf | B (U+0042) | 24 × 8 pt | 32 pt |

## Third-party test fonts

The fonts below are used for WOFF/WOFF2 parsing and rendering. They are
licensed under the [SIL Open Font License](OFL.txt).

| Filename | Font | Author | Description |
|----------|------|--------|-------------|
| Inter-Regular.woff2 | [Inter](https://rsms.me/inter/) | Rasmus Andersson | Modern sans-serif designed for screens, similar to San Francisco |
| Roboto-Regular.woff2 | [Roboto](https://fonts.google.com/specimen/Roboto) | Christian Robertson | Google's signature font family featuring friendly and open curves |
| Roboto-Regular.woff | [Roboto](https://fonts.google.com/specimen/Roboto) | Christian Robertson | WOFF version for testing |
| Roboto-Regular.ttf | [Roboto](https://fonts.google.com/specimen/Roboto) | Christian Robertson | TTF version for testing |
| Roboto-Medium-Latin.woff2 | [Roboto](https://fonts.google.com/specimen/Roboto) | Christian Robertson | Medium weight, Latin subset |
| Lato-Regular.woff2 | [Lato](https://fonts.google.com/specimen/Lato) | Łukasz Dziedzic | Sans-serif with classical proportions and semi-rounded details |
| EBGaramond-Regular.woff2 | [EB Garamond](https://github.com/georgd/EB-Garamond) | Georg Duffner | Revival of Claude Garamond's classic 16th century typeface |
| Barrio-Regular.woff2 | [Barrio](https://github.com/Omnibus-Type/Barrio) | Omnibus-Type | Playful display font with a hand-drawn, urban aesthetic |
| PlaywriteUSTradGuides-Regular.woff2 | [Playwrite US Trad Guides](https://fonts.google.com/specimen/Playwrite+US+Trad+Guides) | TypeTogether | Handwriting font with guide lines for learning cursive |
| SourceCodePro-Regular.woff2 | [Source Code Pro](https://fonts.google.com/specimen/Source+Code+Pro) | Paul D. Hunt / Adobe | Monospaced font designed for coding environments |
| SourceCodePro-Regular.otf | [Source Code Pro](https://fonts.google.com/specimen/Source+Code+Pro) | Paul D. Hunt / Adobe | OTF version for testing |
| Silkscreen-Regular.woff2 | [Silkscreen](https://kottke.org/plus/type/silkscreen/) | Jason Kottke | Bitmap-style pixel font inspired by classic computer interfaces |
| VT323-Regular.woff2 | [VT323](https://github.com/phoikoi/VT323) | Peter Hull | Monospace font inspired by 1980s terminal screens |
