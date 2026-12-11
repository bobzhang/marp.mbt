# marp.mbt

A port of [Marp CLI](https://github.com/marp-team/marp-cli) to
[MoonBit](https://www.moonbitlang.com/), together with the engines it is built
on: [Marpit](https://github.com/marp-team/marpit) and
[Marp Core](https://github.com/marp-team/marp-core). It converts Markdown slide
decks into HTML (bare and bespoke templates) and speaker notes, on the native
and Wasm backends.

```bash
moonx bobzhang/marp.mbt slides.md            # => slides.html (bespoke template)
moonx bobzhang/marp.mbt --notes slides.md    # => slides.txt
moonx bobzhang/marp.mbt --template bare -o - slides.md
```

Or from a checkout:

```bash
moon run src -- --help
moon build --target native --release src     # _build/native/release/build/bobzhang/marp.mbt/marp.mbt.exe
```

## Status

Ported from marp-cli v4.5.1, marp-core v4.4.0 and Marpit v3.2.3.

| Area | State |
| --- | --- |
| Marpit: directives (global, local, spot), front matter, slides, heading divider, pagination, header/footer, image syntax, backgrounds (incl. split/inline SVG), fragments, scoped styles, theme packing | done |
| Marp Core: built-in themes (default, gaia, uncover), `size`, slugs, auto-scaling markup, HTML allowlist (js-xss port), custom elements CSS, CSS minify, inline browser script | done |
| Marp CLI: HTML output (bare, bespoke + transitions), notes, metadata options, `--theme`, `--theme-set`, `-I`, `-o`, config files (`.marprc*`, `package.json`) | done |
| Emoji (twemoji), math (MathJax/KaTeX), syntax highlighting (highlight.js) | not yet: shortcodes, `$...$` and code are left as text |
| PDF / PNG / JPEG / PPTX, watch, server, preview, JavaScript config files | not yet |

## Layout

| Package | Replaces |
| --- | --- |
| `markdown` | markdown-it (token stream and renderer, built on `moonbit-community/cmark`) |
| `css` | PostCSS, postcss-nesting, @csstools/postcss-minify |
| `yaml` | js-yaml (adapter over `moonbit-community/yaml`) |
| `marpit` | @marp-team/marpit |
| `core` | @marp-team/marp-core, xss |
| `cli` | @marp-team/marp-cli |

`src/core/assets.mbt` and `src/cli/assets.mbt` are generated from the published
npm packages by `scripts/extract_assets.py` (compiled theme CSS, the browser
script and the bespoke template assets).

## License

MIT. Marp, Marpit and Marp Core are © Marp team; see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for the embedded assets.
