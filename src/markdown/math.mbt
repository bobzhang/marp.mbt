// marp-core's inline math rule (`parseInlineMath` in src/math/math.ts) on
// top of cmark.
//
// markdown-it visits inline content left to right; at a `$` that is not
// inside an escape, code span, autolink or raw HTML tag, marp-core's rule
// takes everything up to the next unescaped `$`. cmark's own `$` math pairs
// delimiters differently, so inline content containing `$` is rescanned here
// with marp-core's algorithm: math spans are replaced by a placeholder and
// every other reachable `$` is escaped, the result is parsed again by cmark,
// and the placeholders are swapped for `marp_math_inline` tokens.

///|
let math_placeholder : String = "\u{E000}"

///|
/// The placeholder of the `i`th math span: U+E000, the index as U+E010 +
/// digit, U+E002.
fn placeholder(i : Int32) -> String {
  let buf = StringBuilder()
  buf.write_string(math_placeholder)
  for c in i.to_string() {
    buf.write_char((0xE010 + (c.to_int() - '0'.to_int())).unsafe_to_char())
  }
  buf.write_char('\u{E002}')
  buf.to_string()
}

///|
let html_tag_re : Ref[@jsregex.Regex?] = Ref(None)

///|
fn get_html_tag_re() -> @jsregex.Regex {
  match html_tag_re.val {
    Some(r) => r
    None => {
      let attr_name = "[a-zA-Z_:][a-zA-Z0-9:._-]*"
      let attr_value = "(?:[^\"'=<>`\\x00-\\x20]+|'[^']*'|\"[^\"]*\")"
      let attribute = "(?:\\s+" +
        attr_name +
        "(?:\\s*=\\s*" +
        attr_value +
        ")?)"
      let open_tag = "<[A-Za-z][A-Za-z0-9\\-]*" + attribute + "*\\s*\\/?>"
      let close_tag = "<\\/[A-Za-z][A-Za-z0-9\\-]*\\s*>"
      let comment = "<!---?>|<!--(?:[^-]|-[^-]|--[^>])*-->"
      let processing = "<[?][\\s\\S]*?[?]>"
      let declaration = "<![A-Za-z][^>]*>"
      let cdata = "<!\\[CDATA\\[[\\s\\S]*?\\]\\]>"
      let r = @jsregex.Regex::new(
        "^(?:" +
        [open_tag, close_tag, comment, processing, declaration, cdata].join("|") +
        ")",
      ) catch {
        e => abort("html tag regex: \{e}")
      }
      html_tag_re.val = Some(r)
      r
    }
  }
}

///|
let autolink_res : Ref[(@jsregex.Regex, @jsregex.Regex)?] = Ref(None)

///|
fn get_autolink_res() -> (@jsregex.Regex, @jsregex.Regex) {
  match autolink_res.val {
    Some(r) => r
    None => {
      let r = (
        @jsregex.Regex::new(
          "^([a-zA-Z][a-zA-Z0-9+.-]{1,31}):([^<>\\x00-\\x20]*)$",
        ) catch {
          e => abort("\{e}")
        },
        @jsregex.Regex::new(
          "^([a-zA-Z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(?:\\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*)$",
        ) catch {
          e => abort("\{e}")
        },
      )
      autolink_res.val = Some(r)
      r
    }
  }
}

///|
fn is_ascii_punct(c : UInt16) -> Bool {
  (c >= 0x21 && c <= 0x2f) ||
  (c >= 0x3a && c <= 0x40) ||
  (c >= 0x5b && c <= 0x60) ||
  (c >= 0x7b && c <= 0x7e)
}

///|
/// Length of a construct starting at `pos` that markdown-it would consume
/// before reaching a `$` inside it (escape, code span, autolink, HTML tag),
/// or 0.
fn skip_construct(src : String, pos : Int32, html : Bool) -> Int32 {
  let c = src.code_unit_at(pos)
  let len = src.length()
  if c == '\\' {
    if pos + 1 < len {
      let n = src.code_unit_at(pos + 1)
      if is_ascii_punct(n) || n == '\n' {
        return 2
      }
    }
    return 1
  }
  if c == '`' {
    let mut run = 1
    while pos + run < len && src.code_unit_at(pos + run) == '`' {
      run += 1
    }
    // look for a closing run of exactly the same length
    let mut i = pos + run
    while i < len {
      if src.code_unit_at(i) == '`' {
        let mut r = 1
        while i + r < len && src.code_unit_at(i + r) == '`' {
          r += 1
        }
        if r == run {
          return i + r - pos
        }
        i += r
      } else {
        i += 1
      }
    }
    return run
  }
  if c == '<' {
    let rest = src.unsafe_substring(start=pos, end=len)
    // autolink: `<` ... `>` with no `<` in between
    let mut i = 1
    while i < rest.length() {
      let ch = rest.code_unit_at(i)
      if ch == '<' {
        break
      }
      if ch == '>' {
        let url = rest.unsafe_substring(start=1, end=i)
        let (auto_re, email_re) = get_autolink_res()
        if auto_re.is_match(url) || email_re.is_match(url) {
          return i + 1
        }
        break
      }
      i += 1
    }
    if html {
      match get_html_tag_re().exec(rest) {
        Some(m) if m.index == 0 => return m.end
        _ => ()
      }
    }
  }
  0
}

///|
/// marp-core `isValidDelim`.
fn valid_delim(src : String, pos : Int32) -> (Bool, Bool) {
  let max = src.length()
  let prev = if pos > 0 { src.code_unit_at(pos - 1).to_int() } else { -1 }
  let next = if pos + 1 < max { src.code_unit_at(pos + 1).to_int() } else { -1 }
  let openable = !(next == 0x20 || next == 0x09)
  let closable = !(prev == 0x20 ||
    prev == 0x09 ||
    (next >= 0x30 && next <= 0x39))
  (openable, closable)
}

///|
/// Scans `src` like markdown-it with marp-core's inline math rule. Returns
/// the rewritten source and the math contents, or None when no `$` is
/// reached.
fn scan_inline_math(src : String, html : Bool) -> (String, Array[String])? {
  let out = StringBuilder()
  let maths = []
  let mut reached = false
  let mut pos = 0
  let len = src.length()
  let mut last = 0
  while pos < len {
    let c = src.code_unit_at(pos)
    if c != '$' {
      let n = skip_construct(src, pos, html)
      pos += if n > 0 { n } else { 1 }
      continue
    }
    reached = true
    out.write_string(src.unsafe_substring(start=last, end=pos))
    let start = pos + 1
    let (openable, _) = valid_delim(src, pos)
    // literal `$` (or `$$`) keeps its text through an escape
    let literal = (n : Int32) => {
      for _ in 0..<n {
        out.write_string("\\$")
      }
    }
    if !openable {
      literal(1)
      pos = start
      last = pos
      continue
    }
    let mut m = start
    let mut found = -1
    while m < len {
      match src.unsafe_substring(start=m, end=len).find("$") {
        None => break
        Some(k) => {
          let at = m + k
          let mut d = at - 1
          while d >= 0 && src.code_unit_at(d) == '\\' {
            d -= 1
          }
          if (at - d) % 2 == 1 {
            found = at
            break
          }
          m = at + 1
        }
      }
    }
    if found == -1 {
      literal(1)
      pos = start
    } else if found == start {
      literal(2)
      pos = start + 1
    } else if !valid_delim(src, found).1 {
      literal(1)
      pos = start
    } else {
      out.write_string(placeholder(maths.length()))
      maths.push(src.unsafe_substring(start~, end=found))
      pos = found + 1
    }
    last = pos
  }
  guard reached else { return None }
  out.write_string(src.unsafe_substring(start=last, end=len))
  Some((out.to_string(), maths))
}

///|
/// Splits `s` at placeholders: text pieces and math indexes.
fn split_placeholders(s : String) -> Array[Result[Int32, String]] {
  let out = []
  let buf = StringBuilder()
  let mut i = 0
  let len = s.length()
  while i < len {
    let c = s.code_unit_at(i)
    if c == 0xE000 {
      let mut j = i + 1
      let mut n = 0
      while j < len &&
            s.code_unit_at(j).to_int() >= 0xE010 &&
            s.code_unit_at(j).to_int() <= 0xE019 {
        n = n * 10 + (s.code_unit_at(j).to_int() - 0xE010)
        j += 1
      }
      if j < len && j > i + 1 && s.code_unit_at(j) == 0xE002 {
        if buf.to_string() != "" {
          out.push(Err(buf.to_string()))
          buf.reset()
        }
        out.push(Ok(n))
        i = j + 1
        continue
      }
    }
    buf.write_char(c.to_int().unsafe_to_char())
    i += 1
  }
  if buf.to_string() != "" {
    out.push(Err(buf.to_string()))
  }
  out
}

///|
/// Replaces placeholders: in text tokens with math tokens, elsewhere with the
/// original source (URLs were normalized with the placeholder in them).
fn substitute_math(
  tokens : Array[Token],
  maths : Array[String],
) -> Array[Token] {
  let restore = (s : String) => {
    if !s.contains(math_placeholder) && !s.contains("%EE%80%80") {
      return s
    }
    let mut v = s
    for i, m in maths {
      v = v
        .replace_all(
          old=mdurl_encode(placeholder(i)),
          new=mdurl_encode("$" + m + "$"),
        )
        .replace_all(old=placeholder(i), new="$" + m + "$")
    }
    v
  }
  let out = []
  for t in tokens {
    if t.type_ == "text" && t.content.contains(math_placeholder) {
      for piece in split_placeholders(t.content) {
        match piece {
          Ok(n) => {
            let m = Token::new("marp_math_inline", "math", 0)
            m.markup = "$"
            m.content = maths.get(n).unwrap_or("")
            out.push(m)
          }
          Err(text) => {
            let tx = Token::new("text", "", 0)
            tx.content = text
            out.push(tx)
          }
        }
      }
      continue
    }
    t.content = restore(t.content)
    for i, a in t.attrs {
      t.attrs[i] = (a.0, restore(a.1))
    }
    if t.children is Some(c) {
      t.children = Some(substitute_math(c, maths))
    }
    out.push(t)
  }
  out
}

// --- block math (marp-core `parseMathBlock`) -------------------------------
//
// cmark leaves `$$` lines inside paragraphs; marp-core's block rule starts a
// math block at any line beginning with `$$` (it may interrupt a paragraph)
// and ends it at the first line whose trimmed text ends with `$$`. Such
// paragraphs are split here. A block left open runs to the end of the
// paragraph (marp-core would continue past blank lines).

///|
fn Conv::line_start(self : Conv, line : Int32) -> Int32 {
  if self.line_starts.is_empty() {
    self.line_starts.push(0)
    for i in 0..<self.src.length() {
      if self.src.code_unit_at(i) == '\n' {
        self.line_starts.push(i + 1)
      }
    }
  }
  self.line_starts.get(line).unwrap_or(self.src.length())
}

///|
fn Conv::line_end(self : Conv, line : Int32) -> Int32 {
  let next = self.line_start(line + 1)
  let mut e = if next > 0 &&
    next <= self.src.length() &&
    line + 1 < self.line_starts.length() {
    next - 1
  } else {
    self.src.length()
  }
  if e > 0 && e <= self.src.length() && self.src.code_unit_at(e - 1) == '\r' {
    e -= 1
  }
  e
}

///|
/// Strips the open containers' prefixes from a continuation line.
fn Conv::strip_prefixes(self : Conv, line : String) -> String {
  let mut pos = 0
  let len = line.length()
  for c in self.containers {
    match c {
      Quote => {
        let mut p = pos
        let mut spaces = 0
        while p < len && line.code_unit_at(p) == ' ' && spaces < 3 {
          p += 1
          spaces += 1
        }
        if p < len && line.code_unit_at(p) == '>' {
          p += 1
          if p < len &&
            (line.code_unit_at(p) == ' ' || line.code_unit_at(p) == '\t') {
            p += 1
          }
          pos = p
        }
      }
      Indent(n) => {
        let mut k = 0
        while k < n && pos < len && line.code_unit_at(pos) == ' ' {
          pos += 1
          k += 1
        }
      }
    }
  }
  line.unsafe_substring(start=pos, end=len)
}

///|
/// The paragraph's lines without container prefixes (leading whitespace
/// kept), and the first line number.
fn Conv::paragraph_lines(
  self : Conv,
  inline : @cmark.Inline,
  meta : @cmark_base.Meta,
) -> (Array[String], Int32)? {
  guard map_of(meta) is Some((first, last)) else { return None }
  guard inline_span(inline) is Some((a, b)) else { return None }
  let lines = []
  for line in first..<last {
    let ls = self.line_start(line)
    let le = self.line_end(line)
    let start = if line == first { a.max(ls) } else { ls }
    let end = if line == last - 1 { (b + 1).min(le) } else { le }
    if start > end {
      lines.push("")
      continue
    }
    let text = self.src.unsafe_substring(start~, end~)
    lines.push(if line == first { text } else { self.strip_prefixes(text) })
  }
  Some((lines, first))
}

///|
fn ends_with_dollars(s : String) -> Bool {
  s.trim().to_owned().has_suffix("$$")
}

///|
fn Conv::paragraph_with_math_blocks(
  self : Conv,
  inline : @cmark.Inline,
  meta : @cmark_base.Meta,
  hidden : Bool,
) -> Bool {
  guard self.paragraph_lines(inline, meta) is Some((lines, first)) else {
    return false
  }
  let starts_block = (l : String) => l.trim_start().to_owned().has_prefix("$$")
  guard lines.iter().any(starts_block) else { return false }
  let mut k = 0
  let mut para_start = 0
  let flush = (upto : Int32) => {
    if upto > para_start {
      let content = lines[para_start:upto]
        .to_owned()
        .join("\n")
        .trim()
        .to_owned()
      let open = self.push("paragraph_open", "p", 1)
      open.hidden = hidden
      open.map = Some((first + para_start, first + upto))
      let t = self.push("inline", "", 0)
      t.map = open.map
      t.content = content
      t.children = Some(self.content_children(content))
      self.push("paragraph_close", "p", -1).hidden = hidden
    }
  }
  while k < lines.length() {
    if !starts_block(lines[k]) {
      k += 1
      continue
    }
    flush(k)
    let line = lines[k]
    let indent = line.length() - line.trim_start().length()
    let mut first_line = line.unsafe_substring(
      start=indent + 2,
      end=line.length(),
    )
    let mut found = ends_with_dollars(first_line)
    if found {
      let t = first_line.trim().to_owned()
      first_line = t.unsafe_substring(start=0, end=t.length() - 2)
    }
    let mut next = k
    let mut last_line = ""
    while !found {
      next += 1
      if next >= lines.length() {
        break
      }
      let l = lines[next]
      if ends_with_dollars(l) {
        found = true
        let body = l.trim_start().to_owned()
        last_line = body.unsafe_substring(
          start=0,
          end=body.rev_find("$$").unwrap_or(body.length()),
        )
      }
    }
    let end_line = next.min(lines.length() - 1)
    let buf = StringBuilder()
    if first_line.trim() != "" {
      buf.write_string(first_line)
      buf.write_char('\n')
    }
    for j in (k + 1)..<next.min(lines.length()) {
      let l = lines[j]
      // getLines(start + 1, next, tShift[start], true)
      let mut cut = 0
      while cut < indent && cut < l.length() && l.code_unit_at(cut) == ' ' {
        cut += 1
      }
      buf.write_string(l.unsafe_substring(start=cut, end=l.length()))
      buf.write_char('\n')
    }
    if last_line.trim() != "" {
      buf.write_string(last_line)
    }
    let t = self.push("marp_math_block", "math", 0)
    t.markup = "$$"
    t.map = Some((first + k, first + end_line + 1))
    t.content = buf.to_string()
    k = end_line + 1
    para_start = k
  }
  flush(lines.length())
  true
}
