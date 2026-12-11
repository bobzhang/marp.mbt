// Port of the `xss` package (js-xss 1.x: lib/parser.js and lib/xss.js) as
// used by marp-core's HTML plugin. CSS filtering is not ported: marp-core
// always passes its own `safeAttrValue` handler.

///|
pub(all) struct XssOptions {
  /// Allowed tags and their allowed attributes.
  allow_list : Map[String, Array[String]]
  /// `onIgnoreTag(tag, html)`: a replacement for a tag not in the list.
  on_ignore_tag : (String, String, Bool) -> String?
  /// `onIgnoreTagAttr(tag, name, value)`.
  on_ignore_tag_attr : (String, String, String) -> String?
  /// `safeAttrValue(tag, name, value)`.
  safe_attr_value : (String, String, String) -> String
  escape_html : (String) -> String
  allow_comment_tag : Bool
}

///|
pub fn XssOptions::new(
  allow_list~ : Map[String, Array[String]] = Map([]),
  on_ignore_tag~ : (String, String, Bool) -> String? = fn(_, _, _) { None },
  on_ignore_tag_attr~ : (String, String, String) -> String? = fn(_, _, _) {
    None
  },
  safe_attr_value~ : (String, String, String) -> String = fn(_, _, v) { v },
  escape_html~ : (String) -> String = xss_escape_html,
  allow_comment_tag~ : Bool = false,
) -> XssOptions {
  {
    allow_list,
    on_ignore_tag,
    on_ignore_tag_attr,
    safe_attr_value,
    escape_html,
    allow_comment_tag,
  }
}

///|
/// `DEFAULT.escapeHtml`.
pub fn xss_escape_html(html : String) -> String {
  html.replace_all(old="<", new="&lt;").replace_all(old=">", new="&gt;")
}

///|
/// `escapeAttrValue` (escapeQuote).
pub fn escape_attr_value(s : String) -> String {
  s.replace_all(old="\"", new="&quot;")
}

///|
fn is_js_space(c : Int32) -> Bool {
  // /\s/ in JavaScript
  c == 0x20 ||
  (c >= 0x09 && c <= 0x0D) ||
  c == 0xA0 ||
  c == 0x1680 ||
  (c >= 0x2000 && c <= 0x200A) ||
  c == 0x2028 ||
  c == 0x2029 ||
  c == 0x202F ||
  c == 0x205F ||
  c == 0x3000 ||
  c == 0xFEFF
}

///|
fn js_trim(s : String) -> String {
  let mut a = 0
  let mut b = s.length()
  while a < b && is_js_space(s.code_unit_at(a).to_int()) {
    a += 1
  }
  while b > a && is_js_space(s.code_unit_at(b - 1).to_int()) {
    b -= 1
  }
  s[a:b].to_owned()
}

///|
fn cu(s : String, i : Int32) -> Int32 {
  if i >= 0 && i < s.length() {
    s.code_unit_at(i).to_int()
  } else {
    -1
  }
}

///|
fn slice(s : String, a : Int32, b? : Int32) -> String {
  let len = s.length()
  let norm = fn(i : Int32) {
    if i < 0 {
      if len + i < 0 {
        0
      } else {
        len + i
      }
    } else if i > len {
      len
    } else {
      i
    }
  }
  let a = norm(a)
  let b = match b {
    Some(b) => norm(b)
    None => len
  }
  if a >= b {
    ""
  } else {
    s[a:b].to_owned()
  }
}

///|
fn space_index(s : String) -> Int32 {
  for i in 0..<s.length() {
    if is_js_space(cu(s, i)) {
      return i
    }
  }
  -1
}

///|
fn get_tag_name(html : String) -> String {
  let i = space_index(html)
  let name = if i == -1 {
    slice(html, 1, b=-1)
  } else {
    slice(html, 1, b=i + 1)
  }
  let mut name = js_trim(name).to_lower()
  if name.has_prefix("/") {
    name = slice(name, 1)
  }
  if name.has_suffix("/") {
    name = slice(name, 0, b=-1)
  }
  name
}

///|
fn is_closing_tag(html : String) -> Bool {
  html.has_prefix("</")
}

///|
/// `parseTag(html, onTag, escapeHtml)`.
fn parse_tag(
  html : String,
  on_tag : (String, String, Bool) -> String,
  escape_html : (String) -> String,
) -> String {
  let ret = StringBuilder()
  let mut last_pos = 0
  let mut tag_start = -1
  let mut quote_start = -1
  let len = html.length()
  let mut pos = 0
  while pos < len {
    let c = cu(html, pos)
    if tag_start < 0 {
      if c == '<' {
        tag_start = pos
      }
    } else if quote_start < 0 {
      if c == '<' {
        ret.write_string(escape_html(slice(html, last_pos, b=pos)))
        tag_start = pos
        last_pos = pos
      } else if c == '>' || pos == len - 1 {
        ret.write_string(escape_html(slice(html, last_pos, b=tag_start)))
        let current = slice(html, tag_start, b=pos + 1)
        ret.write_string(
          on_tag(get_tag_name(current), current, is_closing_tag(current)),
        )
        last_pos = pos + 1
        tag_start = -1
      } else if c == '"' || c == '\'' {
        let mut i = 1
        let mut ic = cu(html, pos - i)
        while ic == ' ' || ic == '=' || (ic >= 0 && is_js_space(ic)) {
          if ic == '=' {
            quote_start = c
            break
          }
          i += 1
          ic = cu(html, pos - i)
        }
      }
    } else if c == quote_start {
      quote_start = -1
    }
    pos += 1
  }
  if last_pos < len {
    ret.write_string(escape_html(slice(html, last_pos)))
  }
  ret.to_string()
}

///|
fn find_next_equal(s : String, i : Int32) -> Int32 {
  for j in i..<s.length() {
    let c = cu(s, j)
    if c == ' ' {
      continue
    }
    return if c == '=' { j } else { -1 }
  }
  -1
}

///|
fn find_next_quotation_mark(s : String, i : Int32) -> Int32 {
  for j in i..<s.length() {
    let c = cu(s, j)
    if c == ' ' {
      continue
    }
    return if c == '\'' || c == '"' { j } else { -1 }
  }
  -1
}

///|
fn find_before_equal(s : String, i : Int32) -> Int32 {
  let mut j = i
  while j > 0 {
    let c = cu(s, j)
    if c == ' ' {
      j -= 1
      continue
    }
    return if c == '=' { j } else { -1 }
  }
  -1
}

///|
fn strip_quote_wrap(text : String) -> String {
  let n = text.length()
  if n >= 1 &&
    (
      (cu(text, 0) == '"' && cu(text, n - 1) == '"') ||
      (cu(text, 0) == '\'' && cu(text, n - 1) == '\'')
    ) {
    slice(text, 1, b=n - 1)
  } else {
    text
  }
}

///|
/// `/[^a-zA-Z0-9\\_:.-]/gim` removal.
fn clean_attr_name(name : String) -> String {
  let b = StringBuilder()
  for c in name {
    if (c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') ||
      (c >= '0' && c <= '9') ||
      c is ('\\' | '_' | ':' | '.' | '-') {
      b.write_char(c)
    }
  }
  b.to_string().to_lower()
}

///|
/// `parseAttr(html, onAttr)`.
fn parse_attr(html : String, on_attr : (String, String) -> String?) -> String {
  let mut html = html
  let mut last_pos = 0
  let mut last_mark_pos = 0
  let rets : Array[String] = []
  let mut tmp_name : String? = None
  let add_attr = fn(name : String, value : String) {
    let name = clean_attr_name(js_trim(name))
    if name.length() < 1 {
      return
    }
    if on_attr(name, value) is Some(r) && r != "" {
      rets.push(r)
    }
  }
  let len = html.length()
  let mut i = 0
  while i < len {
    let c = cu(html, i)
    if tmp_name is None && c == '=' {
      tmp_name = Some(slice(html, last_pos, b=i))
      last_pos = i + 1
      last_mark_pos = if cu(html, last_pos) == '"' || cu(html, last_pos) == '\'' {
        last_pos
      } else {
        find_next_quotation_mark(html, i + 1)
      }
      i += 1
      continue
    }
    if tmp_name is Some(name) && i == last_mark_pos {
      let j = match slice(html, i + 1).find(html[i:i + 1].to_owned()) {
        Some(k) => i + 1 + k
        None => -1
      }
      if j == -1 {
        break
      }
      add_attr(name, js_trim(slice(html, last_mark_pos + 1, b=j)))
      tmp_name = None
      i = j + 1
      last_pos = i
      continue
    }
    if is_js_space(c) {
      // html = html.replace(/\s|\n|\t/g, " ")
      let b = StringBuilder()
      for ch in html {
        b.write_char(if is_js_space(ch.to_int()) { ' ' } else { ch })
      }
      html = b.to_string()
      match tmp_name {
        None => {
          let j = find_next_equal(html, i)
          if j == -1 {
            add_attr(js_trim(slice(html, last_pos, b=i)), "")
            tmp_name = None
            last_pos = i + 1
            i += 1
            continue
          } else {
            i = j
            continue
          }
        }
        Some(name) => {
          let j = find_before_equal(html, i - 1)
          if j == -1 {
            add_attr(
              name,
              strip_quote_wrap(js_trim(slice(html, last_pos, b=i))),
            )
            tmp_name = None
            last_pos = i + 1
            i += 1
            continue
          }
        }
      }
    }
    i += 1
  }
  if last_pos < html.length() {
    match tmp_name {
      None => add_attr(slice(html, last_pos), "")
      Some(name) =>
        add_attr(name, strip_quote_wrap(js_trim(slice(html, last_pos))))
    }
  }
  js_trim(rets.join(" "))
}

///|
/// `DEFAULT.stripCommentTag`.
fn strip_comment_tag(html : String) -> String {
  let ret = StringBuilder()
  let mut last = 0
  while last < html.length() {
    guard slice(html, last).find("<!--") is Some(k) else {
      ret.write_string(slice(html, last))
      break
    }
    let i = last + k
    ret.write_string(slice(html, last, b=i))
    guard slice(html, i).find("-->") is Some(k2) else { break }
    last = i + k2 + 3
  }
  ret.to_string()
}

///|
/// `getAttrs(html)` of xss.js.
fn get_attrs(html : String) -> (String, Bool) {
  let i = space_index(html)
  if i == -1 {
    return ("", cu(html, html.length() - 2) == '/')
  }
  let mut h = js_trim(slice(html, i + 1, b=-1))
  let closing = h.has_suffix("/")
  if closing {
    h = js_trim(slice(h, 0, b=-1))
  }
  (h, closing)
}

///|
/// `new FilterXSS(options).process(html)`.
pub fn xss_process(opts : XssOptions, html : String) -> String {
  if html == "" {
    return ""
  }
  let html = if opts.allow_comment_tag { html } else { strip_comment_tag(html) }
  parse_tag(
    html,
    fn(tag, raw, closing) {
      match opts.allow_list.get(tag) {
        Some(allowed) => {
          if closing {
            return "</\{tag}>"
          }
          let (attrs, self_closing) = get_attrs(raw)
          let attrs_html = parse_attr(attrs, fn(name, value) {
            if allowed.contains(name) {
              let v = (opts.safe_attr_value)(tag, name, value)
              if v != "" {
                Some("\{name}=\"\{v}\"")
              } else {
                Some(name)
              }
            } else {
              (opts.on_ignore_tag_attr)(tag, name, value)
            }
          })
          let b = StringBuilder()
          b.write_string("<" + tag)
          if attrs_html != "" {
            b.write_string(" " + attrs_html)
          }
          if self_closing {
            b.write_string(" /")
          }
          b.write_string(">")
          b.to_string()
        }
        None =>
          match (opts.on_ignore_tag)(tag, raw, closing) {
            Some(r) => r
            None => (opts.escape_html)(raw)
          }
      }
    },
    opts.escape_html,
  )
}

///|
/// `friendlyAttrValue`.
pub fn friendly_attr_value(s : String) -> String {
  // unescapeQuote
  let s = s.replace_all(old="&quot;", new="\"")
  // escapeHtmlEntities: /&#([a-zA-Z0-9]*);?/gim
  let b = StringBuilder()
  let mut i = 0
  while i < s.length() {
    if cu(s, i) == '&' && cu(s, i + 1) == '#' {
      let mut j = i + 2
      while j < s.length() &&
            (
              (cu(s, j) >= 'a' && cu(s, j) <= 'z') ||
              (cu(s, j) >= 'A' && cu(s, j) <= 'Z') ||
              (cu(s, j) >= '0' && cu(s, j) <= '9')
            ) {
        j += 1
      }
      let code = s[i + 2:j].to_owned()
      let n = if code.has_prefix("x") || code.has_prefix("X") {
        parse_js_int(slice(code, 1), 16)
      } else {
        parse_js_int(code, 10)
      }
      // String.fromCharCode(NaN) === "\u0000"
      b.write_char((n.unwrap_or(0) & 0xFFFF).unsafe_to_char())
      i = if cu(s, j) == ';' { j + 1 } else { j }
      continue
    }
    b.write_char(s.code_unit_at(i).to_int().unsafe_to_char())
    i += 1
  }
  let s = b.to_string()
  // escapeDangerHtml5Entities
  let s = replace_ci_entity(s, "&colon", ":")
  let s = replace_ci_entity(s, "&newline", " ")
  // clearNonPrintableCharacter
  let b = StringBuilder()
  for c in s {
    b.write_char(if c.to_int() <= 31 { ' ' } else { c })
  }
  js_trim(b.to_string())
}

///|
/// parseInt(s, radix) on the leading valid digits.
fn parse_js_int(s : String, radix : Int32) -> Int32? {
  let mut n = 0
  let mut any = false
  for c in s {
    let d = if c >= '0' && c <= '9' {
      c.to_int() - '0'
    } else if c >= 'a' && c <= 'z' {
      c.to_int() - 'a' + 10
    } else if c >= 'A' && c <= 'Z' {
      c.to_int() - 'A' + 10
    } else {
      99
    }
    if d >= radix {
      break
    }
    any = true
    n = n * radix + d
    if n > 0x10FFFF {
      n = 0x10FFFF + 1
    }
  }
  if any {
    Some(n)
  } else {
    None
  }
}

///|
/// `str.replace(/&name;?/gim, repl)`.
fn replace_ci_entity(s : String, name : String, repl : String) -> String {
  let lower = s.to_lower()
  let b = StringBuilder()
  let mut i = 0
  while i < s.length() {
    if lower[i:].has_prefix(name) {
      b.write_string(repl)
      i += name.length()
      if cu(s, i) == ';' {
        i += 1
      }
    } else {
      b.write_char(s.code_unit_at(i).to_int().unsafe_to_char())
      i += 1
    }
  }
  b.to_string()
}
