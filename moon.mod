name = "bobzhang/marp.mbt"

version = "0.2.1"

readme = "README.md"

repository = "https://github.com/bobzhang/marp.mbt"

license = "MIT"

keywords = [ "marp", "markdown", "slide", "presentation" ]

description = "A port of Marp CLI (with Marpit and Marp Core) to MoonBit."

source = "src"

preferred_target = "native"

import {
  "moonbit-community/cmark@0.4.20",
  "moonbit-community/yaml@0.0.10",
  "moonbitlang/regexp@0.3.7",
  "moonbit-community/unicode-data@0.9.0",
  "moonbit-community/punycode@0.9.0",
  "kokic/katex-parser@0.8.0",
  "moonbitlang/pdflite@0.4.11",
  "moonbitlang/pptx@0.4.2",
}
