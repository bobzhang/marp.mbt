# marp.mbt

A port of [Marp CLI](https://github.com/marp-team/marp-cli) to
[MoonBit](https://www.moonbitlang.com/), together with the engines it is built
on: [Marpit](https://github.com/marp-team/marpit) and
[Marp Core](https://github.com/marp-team/marp-core). It converts Markdown slide
decks into HTML (bare and bespoke templates), speaker notes, PDF, PowerPoint
and images, on the native and Wasm backends.

```bash
moonx bobzhang/marp.mbt slides.md            # => slides.html (bespoke template)
moonx bobzhang/marp.mbt --pdf slides.md      # => slides.pdf (needs Chrome or Edge)
moonx bobzhang/marp.mbt --pptx slides.md     # => slides.pptx
moonx bobzhang/marp.mbt --images png slides.md   # => slides.001.png, slides.002.png, ...
moonx bobzhang/marp.mbt --notes slides.md    # => slides.txt
moonx bobzhang/marp.mbt -w slides.md         # watch and live-reload the HTML
moonx bobzhang/marp.mbt -s ./slides          # serve a directory: http://localhost:8080/
cat slides.md | moonx bobzhang/marp.mbt -o - # read stdin, write stdout
```

Or from a checkout:

```bash
moon run src -- --help
moon build --target native --release src     # _build/native/release/build/bobzhang/marp.mbt/marp.mbt.exe
```

## Status

Ported from marp-cli v4.5.1, marp-core v4.4.0 and Marpit v3.2.3. The HTML
output is compared byte by byte with the reference implementation
(`scripts/compare.sh`), and PNG/JPEG output pixel by pixel.

| Area | State |
| --- | --- |
| Marpit: directives (global, local, spot), front matter, slides, heading divider, pagination, header/footer, image syntax, backgrounds (incl. split/inline SVG), fragments, scoped styles, theme packing | done |
| Marp Core: built-in themes (default, gaia, uncover), `size`, slugs, auto-scaling markup, HTML allowlist (js-xss port), custom elements CSS, CSS minify, inline browser script | done |
| Marp Core: emoji (shortcodes and Twemoji), linkify, syntax highlighting (highlight.js port, all languages Marp Core registers), math (MathJax and KaTeX, `math` directive) | done |
| Marp CLI: HTML output (bare, bespoke + transitions), notes, metadata options, `--theme`, `--theme-set`, `-I`, `-o`, config files (`.marprc*`, `package.json`) | done |
| Marp CLI: stdin, `--watch` (with live reload), `--server`, `--preview` | done |
| Marp CLI: `--pdf` (incl. `--pdf-notes`, `--pdf-outlines`), `--pptx`, `--image(s)` png/jpeg, `--image-scale`, `--jpeg-quality`, `--allow-local-files`, `--browser`, `--browser-path`, `--browser-timeout` | done (Chrome/Edge over CDP) |
| `--pptx-editable` (LibreOffice), Firefox and WebDriver BiDi, JavaScript config files and engines, `--parallel` | not supported |

### PDF, PPTX and images

Like Marp CLI, these conversions render the slides in a headless browser.
marp.mbt finds Google Chrome, Chromium or Microsoft Edge in the usual install
locations; set `CHROME_PATH` or pass `--browser-path` to use another
Chromium-based browser. It drives the browser through the Chrome DevTools
Protocol with the same flags as Puppeteer, so images are pixel-identical to
Marp CLI's. PDF metadata, outlines and notes annotations are written with
[`moonbitlang/pdflite`](https://mooncakes.io/docs/moonbitlang/pdflite), and
PowerPoint files with [`moonbitlang/pptx`](https://mooncakes.io/docs/moonbitlang/pptx).
The environment variables `CHROME_NO_SANDBOX`, `CHROME_DISABLE_GPU` and
`PUPPETEER_HEADLESS_MODE` work as in Marp CLI.

### Known differences

- MathJax: formulas are drawn by [`kokic/katex-parser`](https://mooncakes.io/docs/kokic/katex-parser)
  as SVG in MathJax's markup, so the glyph outlines differ from MathJax's.
  KaTeX output matches KaTeX's visible HTML; the hidden MathML differs.
- An unclosed `$$` block ends at the next blank line (Marp Core continues to
  the end of the document).
- `__http://example.com/strong__` is emphasized text containing a link
  (markdown-it links it first and keeps the underscores in the URL).
- `--preview` opens the system's default browser instead of a Chrome window.
- PPTX slides hold the rendered image as a full-slide picture rather than as
  the slide background, and slides without notes get no notes page.
- PDFs are written by pdflite rather than pdf-lib: the structure is the same,
  the files are somewhat larger.

## Layout

| Package | Replaces |
| --- | --- |
| `markdown` | markdown-it (token stream and renderer, built on `moonbit-community/cmark`), linkify-it, mdurl |
| `css` | PostCSS, postcss-nesting, @csstools/postcss-minify |
| `yaml` | js-yaml (adapter over `moonbit-community/yaml`) |
| `jsregex` | JavaScript regular expressions (for highlight.js grammars) |
| `hljs` | highlight.js |
| `math` | KaTeX and MathJax (rendering by `kokic/katex-parser`) |
| `marpit` | @marp-team/marpit |
| `core` | @marp-team/marp-core, xss, markdown-it-emoji, twemoji |
| `cli` | @marp-team/marp-cli, Puppeteer (CDP client), pdf-lib, pptxgenjs |

Generated files (`src/core/assets.mbt`, `src/cli/assets.mbt`,
`src/cli/server_assets.mbt`, `src/core/emoji_data.mbt`,
`src/hljs/languages_data.mbt`, `src/math/css_data.mbt`, ...) are extracted from
the published npm packages by the scripts in `scripts/`.

## License

MIT. Marp, Marpit and Marp Core are © Marp team; see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for the embedded assets and
data.
