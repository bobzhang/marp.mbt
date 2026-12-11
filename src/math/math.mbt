// Math rendering for Marp Core's math plugin (src/math/{katex,mathjax}.ts).
//
// KaTeX output comes from kokic/katex-parser's port of KaTeX's HTML builder.
// MathJax output is approximated with katex-parser's SVG renderer, which
// draws MathJax NewCM outlines, wrapped in the markup MathJax's SVG output
// produces (`<mjx-container class="MathJax" jax="SVG">`).

///|
/// katex-parser prefixes some of KaTeX's class names with `katex-`; KaTeX's
/// stylesheet expects the originals.
let renamed_classes : Array[String] = [
  "accent", "base", "fix", "hdashline", "hline", "inner", "newline", "overlay", "overline",
  "root", "rule", "sizing", "smash", "sout", "stretchy", "strut", "tag", "thinbox",
  "underline", "vbox",
]

///|
fn restore_katex_classes(html : String) -> String {
  let out = StringBuilder()
  let marker = "class=\""
  let mut rest = html
  while rest.find(marker) is Some(i) {
    let after = i + marker.length()
    out.write_string(rest.unsafe_substring(start=0, end=after))
    let tail = rest.unsafe_substring(start=after, end=rest.length())
    let close = tail.find("\"").unwrap_or(tail.length())
    let classes = tail.unsafe_substring(start=0, end=close).split(" ")
    let mapped = classes.map(c => {
      let c = c.to_owned()
      if c.has_prefix("katex-") {
        let base = c.unsafe_substring(start=6, end=c.length())
        if renamed_classes.contains(base) {
          return base
        }
      }
      c
    })
    out.write_string(mapped.collect().join(" "))
    rest = tail.unsafe_substring(start=close, end=tail.length())
  }
  out.write_string(rest)
  out.to_string()
}

///|
pub fn escape_html(s : String) -> String {
  let buf = StringBuilder()
  for c in s {
    match c {
      '&' => buf.write_string("&amp;")
      '<' => buf.write_string("&lt;")
      '>' => buf.write_string("&gt;")
      '"' => buf.write_string("&quot;")
      '\'' => buf.write_string("&#x27;")
      _ => buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
/// KaTeX's `ParseError` message: the reason, then the position with the
/// offending source underlined.
fn failure_message(e : Error) -> String {
  let (msg, loc) : (String, @katex.SourceLocation?) = match e {
    @katex.UnexpectedCharacter(message~, loc~) => (message, loc)
    @katex.ExpectedToken(expected~, actual~) =>
      ("Expected '\{expected}', got '\{actual.text}'", actual.loc)
    @katex.UndefinedControlSequence(name~, loc~) =>
      ("Undefined control sequence: \{name}", loc)
    @katex.InvalidArgument(message~, loc~) => (message, loc)
    @katex.DoubleSuperscript(loc~) => ("Double superscript", loc)
    @katex.DoubleSubscript(loc~) => ("Double subscript", loc)
    @katex.ExpectedGroupAfter(symbol~, loc~) =>
      ("Expected group after '\{symbol}'", loc)
    @katex.FunctionNotAllowed(func_name~, context~, loc~) =>
      ("Can't use function '\{func_name}' in \{context}", loc)
    @katex.MissingFunctionHandler(func_name~, loc~) =>
      ("No function handler for \{func_name}", loc)
    @katex.TooManyExpansions(..) =>
      (
        "Too many expansions: infinite loop or need to increase maxExpand setting",
        None,
      )
    @katex.InternalInvariant(message~) => (message, None)
    _ => (e.to_string(), None)
  }
  let buf = StringBuilder()
  buf.write_string(msg)
  if loc is Some(l) && l.start <= l.end {
    let input = l.input
    let len = input.length()
    let start = l.start.min(len)
    let end = l.end.min(len)
    if start == len {
      buf.write_string(" at end of input: ")
    } else {
      buf.write_string(" at position \{start + 1}: ")
    }
    if start > 15 {
      buf.write_string("\u{2026}")
      buf.write_string(input.unsafe_substring(start=start - 15, end=start))
    } else {
      buf.write_string(input.unsafe_substring(start=0, end=start))
    }
    for k in start..<end {
      buf.write_char(input.code_unit_at(k).to_int().unsafe_to_char())
      buf.write_char('\u{0332}')
    }
    if end + 15 < len {
      buf.write_string(input.unsafe_substring(start=end, end=end + 15))
      buf.write_string("\u{2026}")
    } else {
      buf.write_string(input.unsafe_substring(start=end, end=len))
    }
  }
  buf.to_string()
}

///|
/// KaTeX `renderToString(tex, { throwOnError: false, macros, displayMode })`.
/// `macros` is shared by the formulas of one render, so `\gdef` persists.
pub fn katex_render(
  tex : String,
  display~ : Bool,
  macros~ : Map[String, String] = Map([]),
) -> String {
  let settings = @katex.Settings::make(
    throw_on_error=false,
    display_mode=display,
    macros~,
  )
  try {
    let nodes = @katex.parse(tex, settings~)
    let html = @khtml.render(
      nodes,
      config=@khtml.RenderConfig::make(
        display_mode=display,
        annotation=tex,
        mathml=true,
      ),
    )
    restore_katex_classes(html)
  } catch {
    e =>
      "<span class=\"katex-error\" title=\"ParseError: KaTeX parse error: " +
      escape_html(failure_message(e)) +
      "\" style=\"color:#cc0000\">" +
      escape_html(tex) +
      "</span>"
  }
}

///|
/// KaTeX stylesheet with fonts resolved against `font_path` (marp-core's
/// `katexFontPath`); `None` keeps the relative `fonts/` URLs.
pub fn katex_css(font_path? : String) -> String {
  let path = match font_path {
    Some(p) => p
    None => "https://cdn.jsdelivr.net/npm/katex@\{katex_version}/dist/fonts/"
  }
  katex_css_source
  .replace_all(old="url(fonts/", new="url('" + path)
  .replace_all(old=") format(", new="') format(")
}

///|
/// The KaTeX stylesheet with its relative font URLs (`katexFontPath: false`).
pub fn katex_css_relative() -> String {
  katex_css_source
}

///|
fn attr_value(svg : String, name : String) -> String {
  let key = name + "=\""
  match svg.find(key) {
    Some(i) => {
      let tail = svg.unsafe_substring(start=i + key.length(), end=svg.length())
      tail.unsafe_substring(start=0, end=tail.find("\"").unwrap_or(0))
    }
    None => ""
  }
}

///|
/// MathJax `document.convert(tex, { display })` with marp-core's block
/// styling. Returns None when the formula cannot be rendered.
pub fn mathjax_render(tex : String, display~ : Bool) -> String? {
  let svg = try {
    let settings = @katex.Settings::make(display_mode=display)
    @ksvg.render(@katex.parse(tex, settings~), display_mode=display)
  } catch {
    _ => return None
  }
  let width = attr_value(svg, "width")
  let height = attr_value(svg, "height")
  let view_box = attr_value(svg, "viewBox")
  let style = attr_value(svg, "style")
  let valign = match style.find("vertical-align:") {
    Some(i) => {
      let t = style.unsafe_substring(start=i + 15, end=style.length())
      t.unsafe_substring(start=0, end=t.find(";").unwrap_or(t.length()))
    }
    None => "0"
  }
  // MathJax writes a zero offset without a unit
  let valign = if valign == "0ex" || valign == "-0ex" { "0" } else { valign }
  let body_start = match svg.find("transform=\"scale(1,-1)\">") {
    Some(i) => i + 24
    None => return None
  }
  let body_end = svg.rev_find("</g></svg>").unwrap_or(svg.length())
  let body = svg.unsafe_substring(start=body_start, end=body_end)
  let svg_style = if display {
    "vertical-align: \{valign}; display: block; width: 100%; height: auto; max-height: \{height};"
  } else {
    "vertical-align: \{valign};"
  }
  let container = if display {
    "<mjx-container class=\"MathJax\" jax=\"SVG\" display=\"true\" style=\"margin: 0;\">"
  } else {
    "<mjx-container class=\"MathJax\" jax=\"SVG\">"
  }
  Some(
    container +
    "<svg style=\"\{svg_style}\" xmlns=\"http://www.w3.org/2000/svg\" width=\"\{width}\" height=\"\{height}\" role=\"img\" focusable=\"false\" viewBox=\"\{view_box}\">" +
    "<g stroke=\"currentColor\" fill=\"currentColor\" stroke-width=\"0\" transform=\"scale(1,-1)\">" +
    body +
    "</g></svg></mjx-container>",
  )
}
