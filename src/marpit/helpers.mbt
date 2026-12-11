// Small helpers standing in for JS semantics used throughout Marpit.

///|
/// JS truthiness of a directive value.
pub fn js_truthy(v : Json) -> Bool {
  match v {
    Null | False => false
    String(s) => s != ""
    Number(n, ..) => !(n == 0.0 || n.is_nan())
    _ => true
  }
}

///|
/// JS `String(value)`, as used when a value becomes an attribute.
pub fn js_string(v : Json) -> String {
  match v {
    Null => "null"
    True => "true"
    False => "false"
    String(s) => s
    Number(n, ..) => js_number_string(n)
    Array(a) =>
      a
      .map(fn(x) {
        match x {
          Null => ""
          x => js_string(x)
        }
      })
      .join(",")
    Object(_) => "[object Object]"
  }
}

///|
pub fn js_number_string(n : Double) -> String {
  if n.is_nan() {
    return "NaN"
  }
  let i = n.to_int64()
  if i.to_double() == n && n.abs() < 1.0e21 {
    i.to_string()
  } else {
    n.to_string()
  }
}

///|
fn is_word_code(c : Int32) -> Bool {
  (c >= 0x30 && c <= 0x39) ||
  (c >= 0x41 && c <= 0x5A) ||
  (c >= 0x61 && c <= 0x7A) ||
  c == 0x5F
}

///|
/// `[\w-]`
fn is_ident_code(c : Int32) -> Bool {
  is_word_code(c) || c == 0x2D
}

///|
fn code_at(s : String, i : Int32) -> Int32 {
  if i >= 0 && i < s.length() {
    s.code_unit_at(i).to_int()
  } else {
    -1
  }
}

///|
/// `/^<word>(?![\w-])/.test(s)`
pub fn starts_with_ident(s : String, word : String) -> Bool {
  s.has_prefix(word) && !is_ident_code(code_at(s, word.length()))
}

///|
/// `s.replace(/<word>(?![\w-])/g, repl)`
pub fn replace_ident(s : String, word : String, repl : String) -> String {
  let b = StringBuilder()
  let mut i = 0
  while i < s.length() {
    if s[i:].has_prefix(word) && !is_ident_code(code_at(s, i + word.length())) {
      b.write_string(repl)
      i += word.length()
    } else {
      b.write_char(s.code_unit_at(i).to_int().unsafe_to_char())
      i += 1
    }
  }
  b.to_string()
}

///|
/// Cache of compiled regular expressions (patterns are static literals).
let regexp_cache : Map[String, @regexp.Regexp] = Map([])

///|
pub fn re(pattern : String, flags~ : String = "") -> @regexp.Regexp {
  let key = flags + "/" + pattern
  match regexp_cache.get(key) {
    Some(r) => r
    None => {
      let r = @regexp.compile(pattern, flags~) catch {
        e => abort("invalid regexp \{pattern}: \{e}")
      }
      regexp_cache[key] = r
      r
    }
  }
}

///|
/// Captures of the first match of `pattern` in `s` (index 0 is the match).
pub fn re_match(
  pattern : String,
  s : String,
  flags~ : String = "",
) -> Array[String?]? {
  match re(pattern, flags~).match_(s) {
    Some(m) => Some(m.results().map(fn(x) { x.map(fn(v) { v.to_owned() }) }))
    None => None
  }
}

///|
pub fn re_test(pattern : String, s : String, flags~ : String = "") -> Bool {
  re(pattern, flags~).match_(s) is Some(_)
}

///|
/// `s.replace(/pattern/g, f)`.
pub fn re_replace_all(
  pattern : String,
  s : String,
  f : (Array[String?]) -> String,
  flags~ : String = "",
) -> String {
  let r = re(pattern, flags~)
  let b = StringBuilder()
  let mut rest : StringView = s
  while true {
    guard r.match_(rest) is Some(m) else { break }
    let matched = m.get(0).unwrap()
    b.write_string(m.before().to_owned())
    b.write_string(f(m.results().map(fn(x) { x.map(fn(v) { v.to_owned() }) })))
    let after = m.after()
    if matched.length() == 0 {
      // Avoid looping on empty matches.
      if after.length() == 0 {
        rest = after
        break
      }
      b.write_string(after[:1].to_owned())
      rest = after[1:]
    } else {
      rest = after
    }
  }
  b.write_string(rest.to_owned())
  b.to_string()
}

///|
/// `s.split(/(pattern)/)` with the captured separators kept.
pub fn re_split_keep(pattern : String, s : String) -> Array[String] {
  let r = re(pattern)
  let out = []
  let mut rest : StringView = s
  while rest.length() > 0 {
    guard r.match_(rest) is Some(m) else { break }
    let matched = m.get(0).unwrap()
    if matched.length() == 0 {
      break
    }
    out.push(m.before().to_owned())
    out.push(matched.to_owned())
    rest = m.after()
  }
  out.push(rest.to_owned())
  out
}

///|
/// lodash `kebabCase` for directive names.
pub fn kebab_case(s : String) -> String {
  let words : Array[String] = []
  let cur = StringBuilder()
  let flush = fn() {
    let w = cur.to_string()
    if w != "" {
      words.push(w.to_lower())
    }
    cur.reset()
  }
  let chars = s.to_array()
  for i, c in chars {
    if c.is_ascii_alphabetic() || c.is_ascii_digit() {
      if c.is_ascii_uppercase() && i > 0 {
        let prev = chars[i - 1]
        let next_lower = i + 1 < chars.length() &&
          chars[i + 1].is_ascii_lowercase()
        if prev.is_ascii_lowercase() ||
          prev.is_ascii_digit() ||
          (prev.is_ascii_uppercase() && next_lower) {
          flush()
        }
      }
      cur.write_char(c)
    } else {
      flush()
    }
  }
  flush()
  words.join("-")
}

///|
/// Port of Marpit's `split` helper.
pub fn[T] split_by(
  arr : Array[T],
  f : (T) -> Bool,
  keep_split_value~ : Bool = false,
) -> Array[Array[T]] {
  let ret : Array[Array[T]] = [[]]
  for v in arr {
    if f(v) {
      ret.push(if keep_split_value { [v] } else { [] })
    } else {
      ret[ret.length() - 1].push(v)
    }
  }
  ret
}
