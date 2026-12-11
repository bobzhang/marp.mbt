// Port of markdown-it's `Renderer` (lib/renderer.mjs).

///|
pub(all) struct RenderOptions {
  xhtml_out : Bool
  breaks : Bool
  lang_prefix : String
  /// `(code, lang, attrs) -> html`; an empty result falls back to escaping.
  highlight : ((String, String, String) -> String)?
}

///|
pub fn RenderOptions::default() -> RenderOptions {
  {
    xhtml_out: false,
    breaks: false,
    lang_prefix: "language-",
    highlight: None,
  }
}

///|
pub(all) struct Renderer {
  rules : Map[String, (Array[Token], Int32, Renderer) -> String]
  mut options : RenderOptions
}

///|
pub fn Renderer::new(
  options~ : RenderOptions = RenderOptions::default(),
) -> Renderer {
  let r = { rules: {}, options, }
  r.rules["code_inline"] = fn(tokens, idx, slf) {
    let t = tokens[idx]
    "<code\{slf.render_attrs(t)}>\{escape_html(t.content)}</code>"
  }
  r.rules["code_block"] = fn(tokens, idx, slf) {
    let t = tokens[idx]
    "<pre\{slf.render_attrs(t)}><code>\{escape_html(t.content)}</code></pre>\n"
  }
  r.rules["fence"] = fn(tokens, idx, slf) { slf.default_fence(tokens[idx]) }
  r.rules["image"] = fn(tokens, idx, slf) {
    let t = tokens[idx]
    t.attr_set("alt", render_inline_as_text(t.children.unwrap_or([])))
    slf.render_token(tokens, idx)
  }
  r.rules["hardbreak"] = fn(_, _, slf) {
    if slf.options.xhtml_out {
      "<br />\n"
    } else {
      "<br>\n"
    }
  }
  r.rules["softbreak"] = fn(_, _, slf) {
    if slf.options.breaks {
      if slf.options.xhtml_out {
        "<br />\n"
      } else {
        "<br>\n"
      }
    } else {
      "\n"
    }
  }
  r.rules["text"] = fn(tokens, idx, _) { escape_html(tokens[idx].content) }
  r.rules["html_block"] = fn(tokens, idx, _) { tokens[idx].content }
  r.rules["html_inline"] = fn(tokens, idx, _) { tokens[idx].content }
  r
}

///|
/// markdown-it's `unescapeAll` for backslash escapes (entities are left to
/// cmark, which already decoded them in info strings).
fn unescape_md(s : String) -> String {
  let b = StringBuilder()
  let len = s.length()
  let mut i = 0
  while i < len {
    let c = s.code_unit_at(i)
    if c == '\\' && i + 1 < len {
      let d = s.code_unit_at(i + 1).to_int()
      if d < 0x80 &&
        "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~".contains_char(d.unsafe_to_char()) {
        b.write_char(d.unsafe_to_char())
        i += 2
        continue
      }
    }
    b.write_char(c.to_int().unsafe_to_char())
    i += 1
  }
  b.to_string()
}

///|
pub fn Renderer::default_fence(self : Renderer, t : Token) -> String {
  let info = if t.info == "" {
    ""
  } else {
    unescape_md(t.info).trim().to_owned()
  }
  let mut lang_name = ""
  let mut lang_attrs = ""
  if info != "" {
    // info.split(/(\s+)/g): name, separator, rest...
    let mut i = 0
    while i < info.length() && !is_space_code(info.code_unit_at(i).to_int()) {
      i += 1
    }
    lang_name = info[:i].to_owned()
    let mut j = i
    while j < info.length() && is_space_code(info.code_unit_at(j).to_int()) {
      j += 1
    }
    lang_attrs = info[j:].to_owned()
  }
  let highlighted = match self.options.highlight {
    Some(h) =>
      match h(t.content, lang_name, lang_attrs) {
        "" => escape_html(t.content)
        s => s
      }
    None => escape_html(t.content)
  }
  if highlighted.has_prefix("<pre") {
    return highlighted + "\n"
  }
  if info != "" {
    let tmp = Token::new("", "", 0)
    tmp.attrs = t.attrs.copy()
    tmp.attr_join("class", self.options.lang_prefix + lang_name)
    return "<pre><code\{self.render_attrs(tmp)}>\{highlighted}</code></pre>\n"
  }
  "<pre><code\{self.render_attrs(t)}>\{highlighted}</code></pre>\n"
}

///|
pub fn Renderer::render_attrs(self : Renderer, t : Token) -> String {
  ignore(self)
  let b = StringBuilder()
  for a in t.attrs {
    b.write_string(" \{escape_html(a.0)}=\"\{escape_html(a.1)}\"")
  }
  b.to_string()
}

///|
pub fn Renderer::render_token(
  self : Renderer,
  tokens : Array[Token],
  idx : Int32,
) -> String {
  let t = tokens[idx]
  if t.hidden {
    return ""
  }
  let b = StringBuilder()
  if t.block && t.nesting != -1 && idx > 0 && tokens[idx - 1].hidden {
    b.write_char('\n')
  }
  b.write_string(if t.nesting == -1 { "</" } else { "<" })
  b.write_string(t.tag)
  b.write_string(self.render_attrs(t))
  if t.nesting == 0 && self.options.xhtml_out {
    b.write_string(" /")
  }
  let mut need_lf = false
  if t.block {
    need_lf = true
    if t.nesting == 1 && idx + 1 < tokens.length() {
      let next = tokens[idx + 1]
      if next.type_ == "inline" || next.hidden {
        need_lf = false
      } else if next.nesting == -1 && next.tag == t.tag {
        need_lf = false
      }
    }
  }
  b.write_string(if need_lf { ">\n" } else { ">" })
  b.to_string()
}

///|
pub fn Renderer::render_inline(
  self : Renderer,
  tokens : Array[Token],
) -> String {
  let b = StringBuilder()
  for i, t in tokens {
    match self.rules.get(t.type_) {
      Some(rule) => b.write_string(rule(tokens, i, self))
      None => b.write_string(self.render_token(tokens, i))
    }
  }
  b.to_string()
}

///|
pub fn Renderer::render(self : Renderer, tokens : Array[Token]) -> String {
  let b = StringBuilder()
  for i, t in tokens {
    if t.type_ == "inline" {
      b.write_string(self.render_inline(t.children.unwrap_or([])))
    } else {
      match self.rules.get(t.type_) {
        Some(rule) => b.write_string(rule(tokens, i, self))
        None => b.write_string(self.render_token(tokens, i))
      }
    }
  }
  b.to_string()
}
