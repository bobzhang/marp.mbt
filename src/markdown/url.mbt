// Ports of markdown-it's link helpers (normalizeLink, normalizeLinkText,
// validateLink) built on mdurl's encode/decode.

///|
fn hex_upper(n : Int32) -> Char {
  (if n < 10 { n + 0x30 } else { n + 0x37 }).unsafe_to_char()
}

///|
fn is_hex(c : Int32) -> Bool {
  (c >= 0x30 && c <= 0x39) ||
  (c >= 0x41 && c <= 0x46) ||
  (c >= 0x61 && c <= 0x66)
}

///|
fn hex_val(c : Int32) -> Int32 {
  if c <= 0x39 {
    c - 0x30
  } else if c <= 0x46 {
    c - 0x37
  } else {
    c - 0x57
  }
}

///|
fn write_pct_utf8(b : StringBuilder, cp : Int32) -> Unit {
  let bytes : Array[Int32] = if cp < 0x80 {
    [cp]
  } else if cp < 0x800 {
    [0xC0 | (cp >> 6), 0x80 | (cp & 0x3F)]
  } else if cp < 0x10000 {
    [0xE0 | (cp >> 12), 0x80 | ((cp >> 6) & 0x3F), 0x80 | (cp & 0x3F)]
  } else {
    [
      0xF0 | (cp >> 18),
      0x80 | ((cp >> 12) & 0x3F),
      0x80 | ((cp >> 6) & 0x3F),
      0x80 | (cp & 0x3F),
    ]
  }
  for byte in bytes {
    b.write_char('%')
    b.write_char(hex_upper((byte >> 4) & 0xF))
    b.write_char(hex_upper(byte & 0xF))
  }
}

///|
/// `mdurl.encode(str)` with the default exclude set and `keepEscaped`.
pub fn mdurl_encode(s : String) -> String {
  let exclude = ";/?:@&=+$,-_.!~*'()#"
  let b = StringBuilder()
  let len = s.length()
  let mut i = 0
  while i < len {
    let c = s.code_unit_at(i).to_int()
    if c == 0x25 &&
      i + 2 < len + 0 &&
      i + 2 <= len - 1 &&
      is_hex(s.code_unit_at(i + 1).to_int()) &&
      is_hex(s.code_unit_at(i + 2).to_int()) {
      b.write_string(s[i:i + 3].to_owned())
      i += 3
      continue
    }
    if c < 0x80 {
      let ch = c.unsafe_to_char()
      if ch.is_ascii_alphabetic() ||
        ch.is_ascii_digit() ||
        exclude.contains_char(ch) {
        b.write_char(ch)
      } else {
        write_pct_utf8(b, c)
      }
      i += 1
      continue
    }
    if c >= 0xD800 && c <= 0xDBFF && i + 1 < len {
      let d = s.code_unit_at(i + 1).to_int()
      if d >= 0xDC00 && d <= 0xDFFF {
        write_pct_utf8(b, 0x10000 + ((c - 0xD800) << 10) + (d - 0xDC00))
        i += 2
        continue
      }
    }
    if c >= 0xD800 && c <= 0xDFFF {
      b.write_string("%EF%BF%BD")
    } else {
      write_pct_utf8(b, c)
    }
    i += 1
  }
  b.to_string()
}

///|
/// `mdurl.decode(str, exclude)`: decodes `%XX` sequences forming valid UTF-8,
/// except those decoding to a character in `exclude`.
pub fn mdurl_decode(s : String, exclude~ : String = ";/?:@&=+$,#") -> String {
  let b = StringBuilder()
  let len = s.length()
  let mut i = 0
  fn byte_at(i : Int32) -> Int32 {
    if i + 2 < len &&
      s.code_unit_at(i).to_int() == 0x25 &&
      is_hex(s.code_unit_at(i + 1).to_int()) &&
      is_hex(s.code_unit_at(i + 2).to_int()) {
      (hex_val(s.code_unit_at(i + 1).to_int()) << 4) |
      hex_val(s.code_unit_at(i + 2).to_int())
    } else {
      -1
    }
  }

  while i < len {
    let b0 = byte_at(i)
    if b0 < 0 {
      b.write_char(s.code_unit_at(i).to_int().unsafe_to_char())
      i += 1
      continue
    }
    let (need, init) = if b0 < 0x80 {
      (0, b0)
    } else if (b0 & 0xE0) == 0xC0 {
      (1, b0 & 0x1F)
    } else if (b0 & 0xF0) == 0xE0 {
      (2, b0 & 0x0F)
    } else if (b0 & 0xF8) == 0xF0 {
      (3, b0 & 0x07)
    } else {
      (-1, 0)
    }
    let mut cp = init
    let mut ok = need >= 0
    for k in 1..<=need {
      let bk = byte_at(i + k * 3)
      if bk < 0 || (bk & 0xC0) != 0x80 {
        ok = false
        break
      }
      cp = (cp << 6) | (bk & 0x3F)
    }
    if ok && need == 1 && cp < 0x80 {
      ok = false
    }
    if ok && need == 2 && (cp < 0x800 || (cp >= 0xD800 && cp <= 0xDFFF)) {
      ok = false
    }
    if ok && need == 3 && (cp < 0x10000 || cp > 0x10FFFF) {
      ok = false
    }
    if ok && cp < 0x80 && exclude.contains_char(cp.unsafe_to_char()) {
      ok = false
    }
    if ok {
      b.write_char(cp.unsafe_to_char())
      i += (need + 1) * 3
    } else {
      b.write_string(s[i:i + 3].to_owned())
      i += 3
    }
  }
  b.to_string()
}

///|
/// markdown-it's `normalizeLink`.
pub fn normalize_link(url : String) -> String {
  let parsed = mdurl_parse(url, true)
  if recode_hostname(parsed) {
    parsed.hostname = Some(punycode_to_ascii(parsed.hostname.unwrap_or("")))
  }
  mdurl_encode(mdurl_format(parsed))
}

///|
/// markdown-it's `normalizeLinkText`.
pub fn normalize_link_text(url : String) -> String {
  let parsed = mdurl_parse(url, true)
  if recode_hostname(parsed) {
    parsed.hostname = Some(punycode_to_unicode(parsed.hostname.unwrap_or("")))
  }
  mdurl_decode(mdurl_format(parsed), exclude=";/?:@&=+$,#%")
}

///|
/// markdown-it's `validateLink`.
pub fn validate_link(url : String) -> Bool {
  let s = url.trim(chars=" \t\n\r\u{0C}").to_owned().to_lower()
  let bad = ["vbscript:", "javascript:", "file:", "data:"]
  for p in bad {
    if s.has_prefix(p) {
      if p == "data:" {
        for
          ok in [
            "data:image/gif;", "data:image/png;", "data:image/jpeg;", "data:image/webp;",
          ] {
          if s.has_prefix(ok) {
            return true
          }
        }
      }
      return false
    }
  }
  true
}

///|
/// markdown-it's `escapeHtml`.
pub fn escape_html(s : String) -> String {
  let b = StringBuilder()
  for c in s {
    match c {
      '&' => b.write_string("&amp;")
      '<' => b.write_string("&lt;")
      '>' => b.write_string("&gt;")
      '"' => b.write_string("&quot;")
      c => b.write_char(c)
    }
  }
  b.to_string()
}

///|
/// JavaScript's `encodeURI`.
pub fn encode_uri(s : String) -> String {
  let keep = ";,/?:@&=+$-_.!~*'()#"
  let hex = "0123456789ABCDEF"
  let b = StringBuilder()
  for c in s {
    let code = c.to_int()
    if (c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') ||
      (c >= '0' && c <= '9') ||
      keep.contains_char(c) {
      b.write_char(c)
      continue
    }
    let bytes : Array[Int32] = if code < 0x80 {
      [code]
    } else if code < 0x800 {
      [0xC0 | (code >> 6), 0x80 | (code & 0x3F)]
    } else if code < 0x10000 {
      [0xE0 | (code >> 12), 0x80 | ((code >> 6) & 0x3F), 0x80 | (code & 0x3F)]
    } else {
      [
        0xF0 | (code >> 18),
        0x80 | ((code >> 12) & 0x3F),
        0x80 | ((code >> 6) & 0x3F),
        0x80 | (code & 0x3F),
      ]
    }
    for byte in bytes {
      b.write_char('%')
      b.write_char(hex.code_unit_at(byte >> 4).to_int().unsafe_to_char())
      b.write_char(hex.code_unit_at(byte & 0xF).to_int().unsafe_to_char())
    }
  }
  b.to_string()
}

// --- mdurl parse / format and markdown-it normalizeLink -------------------

///|
priv struct MdUrl {
  mut protocol : String?
  mut slashes : Bool
  mut auth : String?
  mut port : String?
  mut hostname : String?
  mut hash : String?
  mut search : String?
  mut pathname : String?
}

///|
priv struct MdUrlRe {
  protocol : @jsregex.Regex
  port : @jsregex.Regex
  simple_path : @jsregex.Regex
  slashes_auth : @jsregex.Regex
  hostname_part : @jsregex.Regex
  hostname_part_start : @jsregex.Regex
}

///|
let mdurl_re_cache : Ref[MdUrlRe?] = Ref(None)

///|
fn mdurl_re() -> MdUrlRe {
  match mdurl_re_cache.val {
    Some(r) => r
    None => {
      let r : MdUrlRe = {
        protocol: @jsregex.Regex::new("^([a-z0-9.+-]+:)", flags="i"),
        port: @jsregex.Regex::new(":[0-9]*$"),
        simple_path: @jsregex.Regex::new(
          "^(\\/\\/?(?!\\/)[^\\?\\s]*)(\\?[^\\s]*)?$",
        ),
        slashes_auth: @jsregex.Regex::new("^\\/\\/[^@\\/]+@[^@\\/]+"),
        hostname_part: @jsregex.Regex::new("^[+a-z0-9A-Z_-]{0,63}$"),
        hostname_part_start: @jsregex.Regex::new("^([+a-z0-9A-Z_-]{0,63})(.*)$"),
      } catch {
        e => abort("mdurl: \{e}")
      }
      mdurl_re_cache.val = Some(r)
      r
    }
  }
}

///|
fn js_index_of(s : String, sub : String) -> Int32 {
  match s.find(sub) {
    Some(i) => i
    None => -1
  }
}

///|
fn js_last_index_of(s : String, c : Int32, from : Int32) -> Int32 {
  let mut i = if from >= s.length() { s.length() - 1 } else { from }
  while i >= 0 {
    if s.code_unit_at(i).to_int() == c {
      return i
    }
    i -= 1
  }
  -1
}

///|
fn sub(s : String, a : Int32, b : Int32) -> String {
  let n = s.length()
  let a = if a < 0 { 0 } else if a > n { n } else { a }
  let b = if b < a { a } else if b > n { n } else { b }
  s.unsafe_substring(start=a, end=b)
}

///|
fn is_hostless(p : String?) -> Bool {
  p is Some("javascript" | "javascript:")
}

///|
fn is_slashed(p : String) -> Bool {
  p
  is ("http"
  | "https"
  | "ftp"
  | "gopher"
  | "file"
  | "http:"
  | "https:"
  | "ftp:"
  | "gopher:"
  | "file:")
}

///|
fn MdUrl::parse_host(self : MdUrl, host : String) -> Unit {
  let mut host = host
  if mdurl_re().port.exec(host) is Some(m) {
    let port = m.matched()
    if port != ":" {
      self.port = Some(sub(port, 1, port.length()))
    }
    host = sub(host, 0, host.length() - port.length())
  }
  if host != "" {
    self.hostname = Some(host)
  }
}

///|
/// mdurl `parse(url, slashesDenoteHost)`.
fn mdurl_parse(url : String, slashes_denote_host : Bool) -> MdUrl {
  let re = mdurl_re()
  let u : MdUrl = {
    protocol: None,
    slashes: false,
    auth: None,
    port: None,
    hostname: None,
    hash: None,
    search: None,
    pathname: None,
  }
  let mut rest = js_trim(url)
  if !slashes_denote_host && !url.contains("#") {
    if re.simple_path.exec(rest) is Some(m) {
      u.pathname = m.group(1)
      if m.group(2) is Some(s) && s != "" {
        u.search = Some(s)
      }
      return u
    }
  }
  let mut lower_proto = ""
  let mut proto : String? = None
  if re.protocol.exec(rest) is Some(m) {
    let p = m.matched()
    proto = Some(p)
    lower_proto = p.to_lower()
    u.protocol = Some(p)
    rest = sub(rest, p.length(), rest.length())
  }
  let mut slashes = false
  if slashes_denote_host || proto is Some(_) || re.slashes_auth.is_match(rest) {
    slashes = rest.has_prefix("//")
    if slashes && !(proto is Some(_) && is_hostless(proto)) {
      rest = sub(rest, 2, rest.length())
      u.slashes = true
    }
  }
  if !is_hostless(proto) && (slashes || (proto is Some(p) && !is_slashed(p))) {
    let mut host_end = -1
    for c in ["/", "?", "#"] {
      let hec = js_index_of(rest, c)
      if hec != -1 && (host_end == -1 || hec < host_end) {
        host_end = hec
      }
    }
    let at_sign = if host_end == -1 {
      js_last_index_of(rest, '@'.to_int(), rest.length())
    } else {
      js_last_index_of(rest, '@'.to_int(), host_end)
    }
    if at_sign != -1 {
      u.auth = Some(sub(rest, 0, at_sign))
      rest = sub(rest, at_sign + 1, rest.length())
    }
    host_end = -1
    for
      c in [
        "%", "/", "?", ";", "#", "'", "{", "}", "|", "\\", "^", "`", "<", ">", "\"",
        "`", " ", "\r", "\n", "\t",
      ] {
      let hec = js_index_of(rest, c)
      if hec != -1 && (host_end == -1 || hec < host_end) {
        host_end = hec
      }
    }
    if host_end == -1 {
      host_end = rest.length()
    }
    if host_end > 0 && rest.code_unit_at(host_end - 1) == ':' {
      host_end -= 1
    }
    let host = sub(rest, 0, host_end)
    rest = sub(rest, host_end, rest.length())
    u.parse_host(host)
    let hostname = u.hostname.unwrap_or("")
    u.hostname = Some(hostname)
    let ipv6 = hostname.length() > 0 &&
      hostname.code_unit_at(0) == '[' &&
      hostname.code_unit_at(hostname.length() - 1) == ']'
    if !ipv6 {
      let parts = hostname.split(".").map(p => p.to_owned()).collect()
      for i, part in parts {
        if part == "" {
          continue
        }
        if !re.hostname_part.is_match(part) {
          let newpart = StringBuilder()
          for j in 0..<part.length() {
            let c = part.code_unit_at(j)
            if c.to_int() > 127 {
              newpart.write_char('x')
            } else {
              newpart.write_char(c.unsafe_to_char())
            }
          }
          if !re.hostname_part.is_match(newpart.to_string()) {
            let valid = parts[0:i].to_owned()
            let not_host = parts[i + 1:].to_owned()
            if re.hostname_part_start.exec(part) is Some(bit) {
              valid.push(bit.group(1).unwrap_or(""))
              not_host.insert(0, bit.group(2).unwrap_or(""))
            }
            if not_host.length() > 0 {
              rest = not_host.join(".") + rest
            }
            u.hostname = Some(valid.join("."))
            break
          }
        }
      }
    }
    if u.hostname.unwrap_or("").length() > 255 {
      u.hostname = Some("")
    }
    if ipv6 {
      let h = u.hostname.unwrap_or("")
      u.hostname = Some(sub(h, 1, h.length() - 1))
    }
  }
  let hash = js_index_of(rest, "#")
  if hash != -1 {
    u.hash = Some(sub(rest, hash, rest.length()))
    rest = sub(rest, 0, hash)
  }
  let qm = js_index_of(rest, "?")
  if qm != -1 {
    u.search = Some(sub(rest, qm, rest.length()))
    rest = sub(rest, 0, qm)
  }
  if rest != "" {
    u.pathname = Some(rest)
  }
  if is_slashed(lower_proto) &&
    u.hostname.unwrap_or("") != "" &&
    u.pathname is None {
    u.pathname = Some("")
  }
  u
}

///|
fn js_trim(s : String) -> String {
  s
  .trim(
    chars=" \t\n\r\u{0B}\u{0C}\u{A0}\u{FEFF}\u{2028}\u{2029}\u{3000}\u{1680}\u{2000}\u{2001}\u{2002}\u{2003}\u{2004}\u{2005}\u{2006}\u{2007}\u{2008}\u{2009}\u{200A}\u{202F}\u{205F}",
  )
  .to_owned()
}

///|
fn mdurl_format(u : MdUrl) -> String {
  let buf = StringBuilder()
  buf.write_string(u.protocol.unwrap_or(""))
  if u.slashes {
    buf.write_string("//")
  }
  if u.auth is Some(a) && a != "" {
    buf.write_string(a + "@")
  }
  let host = u.hostname.unwrap_or("")
  if host.contains(":") {
    buf.write_string("[" + host + "]")
  } else {
    buf.write_string(host)
  }
  if u.port is Some(p) && p != "" {
    buf.write_string(":" + p)
  }
  buf.write_string(u.pathname.unwrap_or(""))
  buf.write_string(u.search.unwrap_or(""))
  buf.write_string(u.hash.unwrap_or(""))
  buf.to_string()
}

///|
/// punycode.js `mapDomain`.
fn punycode_map_domain(domain : String, f : (String) -> String) -> String {
  let parts = domain.split("@").map(p => p.to_owned()).collect()
  let (prefix, domain) = if parts.length() > 1 {
    (parts[0] + "@", parts[1])
  } else {
    ("", domain)
  }
  let normalized = domain
    .replace_all(old="\u{3002}", new=".")
    .replace_all(old="\u{FF0E}", new=".")
    .replace_all(old="\u{FF61}", new=".")
  prefix + normalized.split(".").map(l => f(l.to_owned())).collect().join(".")
}

///|
fn punycode_to_ascii(domain : String) -> String {
  punycode_map_domain(domain, fn(label) {
    if label.iter().any(c => c.to_int() > 0x7F) {
      "xn--" + (@punycode.encode(label) catch { _ => label })
    } else {
      label
    }
  })
}

///|
fn punycode_to_unicode(domain : String) -> String {
  punycode_map_domain(domain, fn(label) {
    if label.has_prefix("xn--") {
      @punycode.decode(
        label.unsafe_substring(start=4, end=label.length()).to_lower(),
      ) catch {
        _ => label
      }
    } else {
      label
    }
  })
}

///|
fn recode_hostname(u : MdUrl) -> Bool {
  u.hostname.unwrap_or("") != "" &&
  (u.protocol is None || u.protocol is Some("http:" | "https:" | "mailto:"))
}
