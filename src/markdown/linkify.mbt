// Port of markdown-it's `linkify` core rule and linkify-it, as configured by
// Marp Core (`fuzzyLink: false`): links with an explicit scheme (`http:`,
// `https:`, `ftp:`, `//`, `mailto:`) and fuzzy e-mail addresses. The
// regular expressions are generated from linkify-it by
// scripts/extract_linkify.mjs (see linkify_data.mbt).

///|
priv struct LinkifyRe {
  schema_test : @jsregex.Regex
  schema_search : @jsregex.Regex
  email_fuzzy : @jsregex.Regex
  http : @jsregex.Regex
  no_http : @jsregex.Regex
  mailto : @jsregex.Regex
  link_open : @jsregex.Regex
  link_close : @jsregex.Regex
  mailto_prefix : @jsregex.Regex
}

///|
let linkify_re_cache : Ref[LinkifyRe?] = Ref(None)

///|
fn linkify_re() -> LinkifyRe {
  match linkify_re_cache.val {
    Some(r) => r
    None => {
      let r : LinkifyRe = {
        schema_test: @jsregex.Regex::new(
          linkify_schema_test_source,
          flags=linkify_schema_test_flags,
        ),
        schema_search: @jsregex.Regex::new(
          linkify_schema_search_source,
          flags=linkify_schema_search_flags,
        ),
        email_fuzzy: @jsregex.Regex::new(
          linkify_email_fuzzy_source,
          flags=linkify_email_fuzzy_flags,
        ),
        http: @jsregex.Regex::new(linkify_http_source, flags=linkify_http_flags),
        no_http: @jsregex.Regex::new(
          linkify_no_http_source,
          flags=linkify_no_http_flags,
        ),
        mailto: @jsregex.Regex::new(
          linkify_mailto_source,
          flags=linkify_mailto_flags,
        ),
        link_open: @jsregex.Regex::new("^<a[>\\s]", flags="i"),
        link_close: @jsregex.Regex::new("^<\\/a\\s*>", flags="i"),
        mailto_prefix: @jsregex.Regex::new("^mailto:", flags="i"),
      } catch {
        e => abort("linkify: \{e}")
      }
      linkify_re_cache.val = Some(r)
      r
    }
  }
}

///|
priv struct LinkMatch {
  schema : String
  index : Int32
  last_index : Int32
}

///|
fn anchored_len(re : @jsregex.Regex, tail : String) -> Int32 {
  match re.exec(tail) {
    Some(m) => m.end - m.index
    None => 0
  }
}

///|
/// linkify-it `testSchemaAt`.
fn test_schema_at(text : String, schema : String, pos : Int32) -> Int32 {
  let re = linkify_re()
  let tail = text.unsafe_substring(start=pos, end=text.length())
  match schema.to_lower() {
    "http:" | "https:" | "ftp:" => anchored_len(re.http, tail)
    "//" => {
      let len = anchored_len(re.no_http, tail)
      if len == 0 {
        return 0
      }
      if pos >= 3 &&
        (text.code_unit_at(pos - 3) == ':' || text.code_unit_at(pos - 3) == '/') {
        return 0
      }
      len
    }
    "mailto:" => anchored_len(re.mailto, tail)
    _ => 0
  }
}

///|
/// linkify-it `test`.
fn linkify_test(text : String) -> Bool {
  if text.length() == 0 {
    return false
  }
  let re = linkify_re()
  if re.schema_test.is_match(text) {
    let mut last = 0
    while re.schema_search.exec(text, start=last) is Some(m) {
      last = m.end
      if test_schema_at(text, m.group(2).unwrap_or(""), m.end) > 0 {
        return true
      }
    }
  }
  text.contains("@") && re.email_fuzzy.is_match(text)
}

///|
/// linkify-it `match` (without fuzzy links).
fn linkify_match(text : String) -> Array[LinkMatch] {
  let re = linkify_re()
  let schemed = []
  let emails = []
  if re.schema_test.is_match(text) {
    let mut last = 0
    while re.schema_search.exec(text, start=last) is Some(m) {
      last = m.end
      let schema = m.group(2).unwrap_or("")
      let len = test_schema_at(text, schema, m.end)
      if len > 0 {
        schemed.push({
          schema,
          index: m.index + m.group(1).unwrap_or("").length(),
          last_index: m.end + len,
        })
      }
    }
  }
  let mut last = 0
  while re.email_fuzzy.exec(text, start=last) is Some(m) {
    last = if m.end == m.index { m.end + 1 } else { m.end }
    emails.push({
      schema: "mailto:",
      index: m.index + m.group(1).unwrap_or("").length(),
      last_index: m.end,
    })
  }
  let result = []
  let mut i = 0
  let mut j = 0
  let mut last_index = 0
  while i < schemed.length() || j < emails.length() {
    let use_schemed = if i >= schemed.length() {
      false
    } else if j >= emails.length() {
      true
    } else {
      let a = schemed[i]
      let b = emails[j]
      if a.index != b.index {
        a.index < b.index
      } else {
        a.last_index >= b.last_index
      }
    }
    let c = if use_schemed {
      i += 1
      schemed[i - 1]
    } else {
      j += 1
      emails[j - 1]
    }
    if c.index < last_index {
      continue
    }
    result.push({ ..c, schema: c.schema.to_lower(), })
    last_index = c.last_index
  }
  result
}

///|
fn linkify_text(t : Token) -> Array[Token]? {
  let text = t.content
  if !linkify_test(text) {
    return None
  }
  let re = linkify_re()
  let nodes = []
  let mut level = t.level
  let mut last_pos = 0
  for link in linkify_match(text) {
    let raw = text.unsafe_substring(start=link.index, end=link.last_index)
    let url = if link.schema == "mailto:" && !re.mailto_prefix.is_match(raw) {
      "mailto:" + raw
    } else {
      raw
    }
    let full_url = normalize_link(url)
    if !validate_link(full_url) {
      continue
    }
    let url_text = if link.schema == "mailto:" &&
      !re.mailto_prefix.is_match(raw) {
      let s = normalize_link_text("mailto:" + raw)
      if s.has_prefix("mailto:") {
        s.unsafe_substring(start=7, end=s.length())
      } else {
        s
      }
    } else {
      normalize_link_text(raw)
    }
    if link.index > last_pos {
      let tt = Token::new("text", "", 0)
      tt.content = text.unsafe_substring(start=last_pos, end=link.index)
      tt.level = level
      nodes.push(tt)
    }
    let o = Token::new("link_open", "a", 1)
    o.attrs = [("href", full_url)]
    o.level = level
    level += 1
    o.markup = "linkify"
    o.info = "auto"
    nodes.push(o)
    let tx = Token::new("text", "", 0)
    tx.content = url_text
    tx.level = level
    nodes.push(tx)
    let c = Token::new("link_close", "a", -1)
    level -= 1
    c.level = level
    c.markup = "linkify"
    c.info = "auto"
    nodes.push(c)
    last_pos = link.last_index
  }
  if nodes.is_empty() {
    return None
  }
  if last_pos < text.length() {
    let tt = Token::new("text", "", 0)
    tt.content = text.unsafe_substring(start=last_pos, end=text.length())
    tt.level = level
    nodes.push(tt)
  }
  Some(nodes)
}

///|
/// markdown-it core `linkify` over the children of one inline token.
fn linkify(tokens : Array[Token]) -> Array[Token] {
  let re = linkify_re()
  let replacements : Map[Int32, Array[Token]] = Map([])
  let mut html_link_level = 0
  let mut i = tokens.length() - 1
  while i >= 0 {
    let t = tokens[i]
    if t.type_ == "link_close" {
      // skip the content of markdown links
      let mut depth = 1
      i -= 1
      while i >= 0 {
        if tokens[i].type_ == "link_close" {
          depth += 1
        } else if tokens[i].type_ == "link_open" {
          depth -= 1
          if depth == 0 {
            break
          }
        }
        i -= 1
      }
      i -= 1
      continue
    }
    if t.type_ == "html_inline" {
      if re.link_open.is_match(t.content) && html_link_level > 0 {
        html_link_level -= 1
      }
      if re.link_close.is_match(t.content) {
        html_link_level += 1
      }
    }
    if html_link_level > 0 {
      i -= 1
      continue
    }
    if t.type_ == "text" {
      if linkify_text(t) is Some(nodes) {
        replacements[i] = nodes
      }
    }
    i -= 1
  }
  if replacements.is_empty() {
    return tokens
  }
  let out = []
  for idx, t in tokens {
    match replacements.get(idx) {
      Some(nodes) => out.append(nodes)
      None => out.push(t)
    }
  }
  out
}
