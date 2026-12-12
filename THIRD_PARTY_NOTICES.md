# Third-party notices

marp.mbt is a port of the following projects and embeds assets generated from
their published packages (`src/core/assets.mbt`, `src/cli/assets.mbt`).

## Marp CLI, Marp Core and Marpit

- https://github.com/marp-team/marp-cli (v4.5.1)
- https://github.com/marp-team/marp-core (v4.4.0): built-in themes, browser script
- https://github.com/marp-team/marpit (v3.2.3)

```
MIT License

Copyright (c) 2018 Marp team (marp-team@marp.app)

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

The default theme of Marp Core includes styles from
[github-markdown-css](https://github.com/sindresorhus/github-markdown-css)
(MIT, Copyright (c) Sindre Sorhus).

## Bespoke template script (`bespoke.js`)

```
Name: bespoke
Version: 1.2.0-dev
License: (MIT)
Private: false
Description: DIY Presentation Micro-Framework
Repository: git://github.com/bespokejs/bespoke.git
Author: Mark Dalgleish (http://markdalgleish.com)
License Text:
===

Copyright (c) 2014 Mark Dalgleish

Permission is hereby granted, free of charge, to any person
obtaining a copy of this software and associated documentation
files (the "Software"), to deal in the Software without
restriction, including without limitation the rights to use,
copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the
Software is furnished to do so, subject to the following
conditions:

The above copyright notice and this permission notice shall be
included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
OTHER DEALINGS IN THE SOFTWARE.

---

Name: vhtml
Version: 2.2.0
License: MIT
Private: false
Description: Hyperscript reviver that constructs a sanitized HTML string.
Repository: git+https://github.com/developit/vhtml.git
Homepage: https://github.com/developit/vhtml
Author: Jason Miller <jason@developit.ca>
License Text:
===

The MIT License (MIT)

Copyright (c) 2015 Jason Miller

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Generated data from other packages

The following files are generated from published npm packages by the scripts
in `scripts/` and embed data or styles from them.

| File | Source | License |
| --- | --- | --- |
| `src/core/emoji_data.mbt` | [markdown-it-emoji](https://github.com/markdown-it/markdown-it-emoji) (shortcodes), [emoji-regex](https://github.com/mathiasbynens/emoji-regex), [@twemoji/api](https://github.com/jdecked/twemoji) (code point and URL rules) | MIT |
| `src/markdown/linkify_data.mbt` | [linkify-it](https://github.com/markdown-it/linkify-it) 5.0.2, Copyright (c) 2015 Vitaly Puzrin | MIT |
| `src/markdown/url.mbt` | ports of [markdown-it](https://github.com/markdown-it/markdown-it) link helpers and [mdurl](https://github.com/markdown-it/mdurl), Copyright (c) 2014-2015 Vitaly Puzrin, Alex Kocharin | MIT |
| `src/hljs/languages_data.mbt`, `src/hljs/*` | [highlight.js](https://github.com/highlightjs/highlight.js) 11.12.0 (language definitions and engine port), Copyright (c) 2006, Ivan Sagalaev | BSD-3-Clause |
| `src/math/css_data.mbt` | [KaTeX](https://github.com/KaTeX/KaTeX) 0.17 stylesheet, Copyright (c) 2013-2020 Khan Academy and other contributors | MIT |
| `src/math/css_data.mbt` | [MathJax](https://github.com/mathjax/MathJax-src) 3.2.2 SVG output stylesheet, Copyright (c) 2018-2022 The MathJax Consortium | Apache-2.0 |
| `src/cli/server_assets.mbt` | Marp CLI server index page and watch script | MIT (see above) |

Twemoji graphics (referenced from the jsDelivr CDN, not embedded) are
Copyright Twitter Inc. and other contributors, licensed under CC-BY 4.0.

The MIT license text is given above. The Apache License 2.0 is available at
https://www.apache.org/licenses/LICENSE-2.0.

### highlight.js (BSD-3-Clause)

```
BSD 3-Clause License

Copyright (c) 2006, Ivan Sagalaev.
All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

* Redistributions of source code must retain the above copyright notice, this
  list of conditions and the following disclaimer.

* Redistributions in binary form must reproduce the above copyright notice,
  this list of conditions and the following disclaimer in the documentation
  and/or other materials provided with the distribution.

* Neither the name of the copyright holder nor the names of its
  contributors may be used to endorse or promote products derived from
  this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```
