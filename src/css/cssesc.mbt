// Port of the npm `cssesc` package (v3) with `{ isIdentifier: true }`.

///|
fn hex_upper(n : Int32) -> String {
  let digits = "0123456789ABCDEF"
  if n == 0 {
    return "0"
  }
  let sb = []
  let mut v = n
  while v > 0 {
    sb.push(digits.at(v % 16))
    v = v / 16
  }
  let out = StringBuilder()
  for i = sb.length() - 1; i >= 0; i = i - 1 {
    out.write_char(sb[i].to_int().unsafe_to_char())
  }
  out.to_string()
}

///|
/// regexSingleEscape = /[ -,\.\/:-@\[\]\^`\{-~]/
fn is_single_escape(c : Int32) -> Bool {
  (c >= 0x20 && c <= 0x2C) ||
  c == '.' ||
  c == '/' ||
  (c >= ':' && c <= '@') ||
  c == '[' ||
  c == ']' ||
  c == '^' ||
  c == '`' ||
  (c >= '{' && c <= '~')
}

///|
fn is_upper_hex(c : Int32) -> Bool {
  (c >= '0' && c <= '9') || (c >= 'A' && c <= 'F')
}

///|
/// Escape a string as a CSS identifier, like
/// `cssesc(string, { isIdentifier: true })`.
pub fn cssesc_identifier(s : String) -> String {
  let output = StringBuilder()
  let length = s.length()
  let mut counter = 0
  while counter < length {
    let mut code = s.at(counter).to_int()
    counter += 1
    if code < 0x20 || code > 0x7E {
      if code >= 0xD800 && code <= 0xDBFF && counter < length {
        let extra = s.at(counter).to_int()
        counter += 1
        if (extra & 0xFC00) == 0xDC00 {
          code = ((code & 0x3FF) << 10) + (extra & 0x3FF) + 0x10000
        } else {
          counter -= 1
        }
      }
      output.write_string("\\" + hex_upper(code) + " ")
    } else if code == '\t' ||
      code == '\n' ||
      code == 0x0C ||
      code == '\r' ||
      code == 0x0B {
      output.write_string("\\" + hex_upper(code) + " ")
    } else if code == '\\' || is_single_escape(code) {
      output.write_char('\\')
      output.write_char(code.unsafe_to_char())
    } else {
      output.write_char(code.unsafe_to_char())
    }
  }
  let mut out = output.to_string()
  if out.length() >= 2 &&
    out.at(0).to_int() == '-' &&
    (
      out.at(1).to_int() == '-' ||
      (out.at(1).to_int() >= '0' && out.at(1).to_int() <= '9')
    ) {
    out = "\\-" + out.unsafe_substring(start=1, end=out.length())
  } else if length > 0 && s.at(0).to_int() >= '0' && s.at(0).to_int() <= '9' {
    out = "\\3" +
      s.unsafe_substring(start=0, end=1) +
      " " +
      out.unsafe_substring(start=1, end=out.length())
  }
  remove_excessive_spaces(out)
}

///|
/// output.replace(/(^|\\+)?(\\[A-F0-9]{1,6})\x20(?![a-fA-F0-9\x20])/g, ...)
fn remove_excessive_spaces(s : String) -> String {
  let out = StringBuilder()
  let n = s.length()
  let code = fn(i : Int32) -> Int32 {
    if i < n {
      s.at(i).to_int()
    } else {
      -1
    }
  }
  let mut p = 0
  while p < n {
    if code(p) != '\\' {
      out.write_char(code(p).unsafe_to_char())
      p += 1
      continue
    }
    let mut r = 0
    while code(p + r) == '\\' {
      r += 1
    }
    let g1_len = if r >= 2 { r - 1 } else { 0 }
    let g2 = p + g1_len
    // g2 points at a backslash
    let mut q = g2 + 1
    let mut hex = 0
    while hex < 6 && is_upper_hex(code(q)) {
      q += 1
      hex += 1
    }
    let next = code(q + 1)
    if hex >= 1 && code(q) == ' ' && !(is_hex_code(next) || next == ' ') {
      if g1_len % 2 == 1 {
        out.write_string(s.unsafe_substring(start=p, end=q + 1))
      } else {
        out.write_string(s.unsafe_substring(start=p, end=q))
      }
      p = q + 1
    } else {
      out.write_char('\\')
      p += 1
    }
  }
  out.to_string()
}
