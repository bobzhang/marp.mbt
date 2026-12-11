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
pub fn normalize_link(url : String) -> String {
  mdurl_encode(url)
}

///|
pub fn normalize_link_text(url : String) -> String {
  mdurl_decode(url, exclude=";/?:@&=+$,#%")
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
