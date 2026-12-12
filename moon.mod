name = "bobzhang/marp.mbt"

version = "0.2.0"

readme = "README.md"

repository = "https://github.com/bobzhang/marp.mbt"

license = "MIT"

keywords = [ "marp", "markdown", "slide", "presentation" ]

description = "A port of Marp CLI (with Marpit and Marp Core) to MoonBit."

source = "src"

preferred_target = "native"

import {
  "moonbit-community/cmark@0.4.19",
  "moonbit-community/yaml@0.0.10",
  "moonbitlang/regexp@0.3.7",
  "moonbit-community/unicode-data@0.7.1",
  "moonbit-community/punycode@0.7.1",
  "kokic/katex-parser@0.7.5",
  "moonbitlang/pdflite@0.4.5",
  "moonbitlang/pptx@0.2.0",
}
