// A small port of markdown-it's `linkify` core rule as configured by Marp
// Core (`fuzzyLink: false`): links with an explicit `http://`, `https://`,
// `ftp://` or `mailto:` scheme, and bare e-mail addresses (`fuzzyEmail`).
// linkify-it's full URL grammar is approximated.

///|
fn is_url_char(c : Char) -> Bool {
  !(c
  is (' ' | '\t' | '\n' | '\r' | '<' | '>' | '"' | '`' | '\u{0C}' | '\u{0B}') ||
  c.to_int() < 0x20)
}

///|
fn trim_url_end(s : String) -> String {
  let mut end = s.length()
  while end > 0 {
    let c = s.code_unit_at(end - 1)
    if c is ('.' | ',' | ';' | ':' | '!' | '?' | '\'' | '"' | '*' | '_' | '~') {
      end -= 1
      continue
    }
    if c == ')' {
      let body = s[:end]
      let opens = body.iter().filter(fn(c) { c == '(' }).count()
      let closes = body.iter().filter(fn(c) { c == ')' }).count()
      if closes > opens {
        end -= 1
        continue
      }
    }
    break
  }
  s[:end].to_owned()
}

///|
fn is_email_user_part(c : Char) -> Bool {
  c.is_ascii_alphabetic() ||
  c.is_ascii_digit() ||
  c is ('.' | '_' | '%' | '+' | '-')
}

///|
fn is_domain_char(c : Char) -> Bool {
  c.is_ascii_alphabetic() ||
  c.is_ascii_digit() ||
  c is ('.' | '-') ||
  c.to_int() > 0x7F
}

///|
/// Find the next link in `s` at or after `from`: (start, end, href, text).
fn find_link(s : String, from : Int32) -> (Int32, Int32, String, String)? {
  let len = s.length()
  let lower = s.to_lower()
  let mut i = from
  while i < len {
    let prev_ok = i == 0 ||
      ({
        let c = s.code_unit_at(i - 1).to_int().unsafe_to_char()
        !(c.is_ascii_alphabetic() || c.is_ascii_digit())
      })
    if prev_ok {
      for scheme in ["https://", "http://", "ftp://", "mailto:"] {
        if lower[i:].has_prefix(scheme) {
          let mut j = i + scheme.length()
          while j < len &&
                is_url_char(s.code_unit_at(j).to_int().unsafe_to_char()) {
            j += 1
          }
          let url = trim_url_end(s[i:j].to_owned())
          if url.length() > scheme.length() {
            return Some((i, i + url.length(), url, url))
          }
        }
      }
    }
    if s.code_unit_at(i) == '@' && i > from {
      let mut a = i
      while a > from &&
            is_email_user_part(s.code_unit_at(a - 1).to_int().unsafe_to_char()) {
        a -= 1
      }
      let mut b = i + 1
      while b < len &&
            is_domain_char(s.code_unit_at(b).to_int().unsafe_to_char()) {
        b += 1
      }
      let user_part = s[a:i].to_owned()
      let domain = trim_url_end(s[i + 1:b].to_owned())
      let domain = domain.trim_end(chars="-").to_owned()
      if user_part != "" &&
        !user_part.has_prefix(".") &&
        domain.contains_char('.') &&
        !domain.has_prefix(".") &&
        !domain.has_suffix(".") {
        let email = user_part + "@" + domain
        return Some((a, a + email.length(), "mailto:" + email, email))
      }
    }
    i += 1
  }
  None
}

///|
fn linkify(tokens : Array[Token]) -> Array[Token] {
  let out = []
  let mut link_level = 0
  for t in tokens {
    if t.type_ == "link_open" {
      link_level += 1
    } else if t.type_ == "link_close" {
      link_level -= 1
    }
    if t.type_ != "text" || link_level > 0 {
      out.push(t)
      continue
    }
    let s = t.content
    let mut pos = 0
    let mut changed = false
    while find_link(s, pos) is Some((a, b, href, text)) {
      let href = normalize_link(href)
      if !validate_link(href) {
        break
      }
      changed = true
      push_text(out, s[pos:a].to_owned())
      let o = Token::new("link_open", "a", 1)
      o.attrs.push(("href", href))
      o.markup = "linkify"
      o.info = "auto"
      out.push(o)
      let tx = Token::new("text", "", 0)
      tx.content = normalize_link_text(text)
      out.push(tx)
      let c = Token::new("link_close", "a", -1)
      c.markup = "linkify"
      c.info = "auto"
      out.push(c)
      pos = b
    }
    if changed {
      push_text(out, s[pos:].to_owned())
    } else {
      out.push(t)
    }
  }
  out
}
