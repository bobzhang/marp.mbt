// Port of `@csstools/postcss-minify` (v3).

///|
fn is_css_ws(c : Int32) -> Bool {
  c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == 0x0C
}

///|
fn is_name_start_code(c : Int32) -> Bool {
  (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_' || c >= 0x80
}

///|
fn is_name_code(c : Int32) -> Bool {
  is_name_start_code(c) || (c >= '0' && c <= '9') || c == '-'
}

///|
/// Whether a valid escape starts at `i` (`\` not followed by newline/EOF).
fn valid_escape_at(s : String, i : Int32) -> Bool {
  i + 1 < s.length() &&
  s.at(i).to_int() == '\\' &&
  s.at(i + 1).to_int() != '\n' &&
  s.at(i + 1).to_int() != '\r' &&
  s.at(i + 1).to_int() != 0x0C
}

///|
/// Consume an escape starting at `i` (a backslash). Returns the end index.
fn consume_escape(s : String, i : Int32) -> Int32 {
  let n = s.length()
  let mut j = i + 1
  if j < n && is_hex_code(s.at(j).to_int()) {
    let mut k = 0
    while j < n && k < 6 && is_hex_code(s.at(j).to_int()) {
      j += 1
      k += 1
    }
    if j < n &&
      s.at(j).to_int() == '\r' &&
      j + 1 < n &&
      s.at(j + 1).to_int() == '\n' {
      j += 2
    } else if j < n && is_css_ws(s.at(j).to_int()) {
      j += 1
    }
    j
  } else if j < n {
    // one code point
    let c = s.at(j).to_int()
    if c >= 0xD800 && c <= 0xDBFF && j + 1 < n {
      j + 2
    } else {
      j + 1
    }
  } else {
    j
  }
}

///|
/// Consume a name (ident chars and escapes) starting at `i`.
fn consume_name(s : String, i : Int32) -> Int32 {
  let n = s.length()
  let mut j = i
  while j < n {
    let c = s.at(j).to_int()
    if is_name_code(c) {
      j += 1
    } else if valid_escape_at(s, j) {
      j = consume_escape(s, j)
    } else {
      break
    }
  }
  j
}

///|
/// Whether the value needs whitespace/comment minification (`/\s|\/\*/`).
fn needs_minify(s : String) -> Bool {
  for c in s {
    if is_js_space(c.to_int()) {
      return true
    }
  }
  s.contains("/*")
}

///|
/// Collapse whitespace and comments in a value like `@csstools/postcss-minify`
/// does (using CSS tokenization so that strings and `url()` are preserved).
pub fn minify_value(value : String) -> String {
  let a = js_trim(value)
  if a == "" {
    return ""
  }
  if !needs_minify(a) {
    return a
  }
  let out = StringBuilder()
  let n = a.length()
  let mut prev_ws = false
  let mut prev_comment = false
  let mut i = 0
  let emit = fn(start : Int32, end : Int32) {
    out.write_string(a.unsafe_substring(start~, end~))
  }
  while i < n {
    let c = a.at(i).to_int()
    if c == '/' && i + 1 < n && a.at(i + 1).to_int() == '*' {
      let end = match a.clamped_view(start=i + 2).find("*/") {
        Some(k) => i + 2 + k + 2
        None => n
      }
      if !prev_comment {
        out.write_string("/**/")
      }
      prev_ws = false
      prev_comment = true
      i = end
      continue
    }
    if is_css_ws(c) {
      let mut j = i
      while j < n && is_css_ws(a.at(j).to_int()) {
        j += 1
      }
      if !prev_ws {
        out.write_char(' ')
      }
      prev_ws = true
      prev_comment = false
      i = j
      continue
    }
    prev_ws = false
    prev_comment = false
    if c == '"' || c == '\'' {
      let mut j = i + 1
      while j < n {
        let d = a.at(j).to_int()
        if d == c {
          j += 1
          break
        } else if d == '\n' || d == '\r' || d == 0x0C {
          break
        } else if d == '\\' && j + 1 < n {
          j += 2
        } else {
          j += 1
        }
      }
      emit(i, j)
      i = j
    } else if c == '#' || c == '@' {
      let j = consume_name(a, i + 1)
      let j = if j == i + 1 { i + 1 } else { j }
      emit(i, j)
      i = j
    } else if is_name_start_code(c) ||
      valid_escape_at(a, i) ||
      (c == '-' && i + 1 < n) {
      let j = consume_name(a, i)
      let j = if j == i { i + 1 } else { j }
      let name = a.unsafe_substring(start=i, end=j)
      if name.to_lower() == "url" && j < n && a.at(j).to_int() == '(' {
        // url token unless a quote follows (after whitespace)
        let mut k = j + 1
        while k < n && is_css_ws(a.at(k).to_int()) {
          k += 1
        }
        if k < n && (a.at(k).to_int() == '"' || a.at(k).to_int() == '\'') {
          emit(i, j + 1)
          i = j + 1
        } else {
          let mut m = j + 1
          while m < n {
            let d = a.at(m).to_int()
            if d == ')' {
              m += 1
              break
            } else if valid_escape_at(a, m) {
              m = consume_escape(a, m)
            } else {
              m += 1
            }
          }
          emit(i, m)
          i = m
        }
      } else {
        emit(i, j)
        i = j
      }
    } else if (c >= '0' && c <= '9') || c == '.' || c == '+' || c == '-' {
      // number (possibly followed by a unit, handled by the name branch)
      let mut j = i + 1
      while j < n {
        let d = a.at(j).to_int()
        if (d >= '0' && d <= '9') || d == '.' {
          j += 1
        } else {
          break
        }
      }
      emit(i, j)
      i = j
    } else {
      let j = if c >= 0xD800 && c <= 0xDBFF && i + 1 < n {
        i + 2
      } else {
        i + 1
      }
      emit(i, j)
      i = j
    }
  }
  out.to_string()
}

///|
fn remove_empty_nodes(node : Node) -> Bool {
  let empty = match node.nodes {
    Some(ns) => ns.length() == 0
    None => false
  }
  if (node.kind == Rule && empty) ||
    (node.kind == AtRule && empty && node.name.to_lower() != "layer") {
    match node.parent {
      Some(p) => {
        node.remove()
        let _ = remove_empty_nodes(p)
        true
      }
      None => false
    }
  } else {
    false
  }
}

///|
fn is_variable_decl(n : Node) -> Bool {
  n.kind == Decl && (n.prop.has_prefix("--") || n.prop.has_prefix("$"))
}

///|
fn set_minified_semicolon(node : Node) -> Unit {
  if node.raws.semicolon != Some(true) {
    return
  }
  match node.last() {
    Some(l) if is_variable_decl(l) => ()
    _ => node.raws.semicolon = Some(false)
  }
}

///|
fn is_license_comment(text : String) -> Bool {
  if text.has_prefix("!") {
    return true
  }
  let lower = text.to_lower()
  lower.contains("license") ||
  lower.contains("copyright") ||
  lower.contains("sourcemappingurl")
}

///|
/// Apply `@csstools/postcss-minify` to the tree in place.
pub fn minify_in_place(root : Node) -> Unit {
  root.raws.before = Some("")
  root.raws.after = Some("\n")
  root.walk(n => {
    match n.kind {
      AtRule => {
        if remove_empty_nodes(n) {
          return
        }
        n.raws.after = Some("")
        n.raws.after_name = Some(" ")
        n.raws.before = Some("")
        n.raws.between = Some("")
        n.raws.params = None
        set_minified_semicolon(n)
        n.params = minify_value(n.params)
      }
      Rule => {
        if remove_empty_nodes(n) {
          return
        }
        n.raws.after = Some("")
        n.raws.before = Some("")
        n.raws.between = Some("")
        n.raws.selector = None
        set_minified_semicolon(n)
        n.selector = minify_value(n.selector)
      }
      Decl =>
        if n.prop.has_prefix("--") {
          n.raws.before = Some("")
        } else {
          n.raws.before = Some("")
          n.raws.between = Some(":")
          n.raws.important = Some(if n.important { "!important" } else { "" })
          n.raws.value = None
          n.value = minify_value(n.value)
        }
      Comment =>
        if is_license_comment(n.text) {
          n.raws.before = Some("")
        } else {
          n.remove()
        }
      Root => ()
    }
  })
}

///|
/// Minify the CSS tree (without modifying it) and return the CSS string,
/// equivalent to running `@csstools/postcss-minify` and stringifying.
pub fn minify(node : Node) -> String {
  let c = node.clone()
  minify_in_place(c)
  stringify(c)
}
