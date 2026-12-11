// Minimal POSIX path helpers (Node.js `path` semantics for what marp-cli uses).

///|
pub fn path_is_absolute(p : String) -> Bool {
  p.has_prefix("/")
}

///|
pub fn path_normalize(p : String) -> String {
  let abs = path_is_absolute(p)
  let parts : Array[String] = []
  for seg in p.split("/") {
    let seg = seg.to_owned()
    if seg == "" || seg == "." {
      continue
    }
    if seg == ".." {
      if parts.length() > 0 && parts[parts.length() - 1] != ".." {
        parts.pop() |> ignore
      } else if !abs {
        parts.push("..")
      }
      continue
    }
    parts.push(seg)
  }
  let body = parts.join("/")
  if abs {
    "/" + body
  } else if body == "" {
    "."
  } else {
    body
  }
}

///|
pub fn path_join(a : String, b : String) -> String {
  if a == "" {
    path_normalize(b)
  } else if b == "" {
    path_normalize(a)
  } else {
    path_normalize(a + "/" + b)
  }
}

///|
pub fn path_resolve(cwd : String, p : String) -> String {
  if path_is_absolute(p) {
    path_normalize(p)
  } else {
    path_join(cwd, p)
  }
}

///|
pub fn path_dirname(p : String) -> String {
  let p = if p.length() > 1 && p.has_suffix("/") {
    p[:p.length() - 1].to_owned()
  } else {
    p
  }
  match p.rev_find("/") {
    None => "."
    Some(0) => "/"
    Some(i) => p[:i].to_owned()
  }
}

///|
pub fn path_basename(p : String) -> String {
  let p = if p.length() > 1 && p.has_suffix("/") {
    p[:p.length() - 1].to_owned()
  } else {
    p
  }
  match p.rev_find("/") {
    None => p
    Some(i) => p[i + 1:].to_owned()
  }
}

///|
/// Node's `path.extname`.
pub fn path_extname(p : String) -> String {
  let base = path_basename(p)
  match base.rev_find(".") {
    None | Some(0) => ""
    Some(i) => base[i:].to_owned()
  }
}

///|
/// Node's `path.relative(from, to)` for absolute normalized paths.
pub fn path_relative(from : String, to : String) -> String {
  let split = fn(p : String) {
    p.split("/").filter(fn(s) { s != "" }).map(fn(s) { s.to_owned() }).collect()
  }
  let f = split(from)
  let t = split(to)
  let mut i = 0
  while i < f.length() && i < t.length() && f[i] == t[i] {
    i += 1
  }
  let parts = []
  for _ in i..<f.length() {
    parts.push("..")
  }
  for j in i..<t.length() {
    parts.push(t[j])
  }
  parts.join("/")
}

///|
pub fn is_dynamic_pattern(p : String) -> Bool {
  p.contains_char('*') ||
  p.contains_char('?') ||
  p.contains_char('[') ||
  p.contains_char('{')
}

///|
/// Glob matching of one path segment: `*`, `?`, `[...]` and `{a,b}`.
fn segment_match(pattern : String, s : String) -> Bool {
  // Expand the first brace group.
  match pattern.find("{") {
    Some(open) =>
      match pattern[open:].find("}") {
        Some(len) => {
          let close = open + len
          let head = pattern[:open].to_owned()
          let tail = pattern[close + 1:].to_owned()
          for alt in pattern[open + 1:close].split(",") {
            if segment_match(head + alt.to_owned() + tail, s) {
              return true
            }
          }
          return false
        }
        None => ()
      }
    None => ()
  }
  glob_chars(pattern.to_array(), 0, s.to_array(), 0)
}

///|
fn glob_chars(p : Array[Char], pi : Int32, s : Array[Char], si : Int32) -> Bool {
  if pi == p.length() {
    return si == s.length()
  }
  match p[pi] {
    '*' => {
      for k in si..<=s.length() {
        if glob_chars(p, pi + 1, s, k) {
          return true
        }
      }
      false
    }
    '?' => si < s.length() && glob_chars(p, pi + 1, s, si + 1)
    '[' => {
      guard si < s.length() else { return false }
      let mut j = pi + 1
      let negate = j < p.length() && (p[j] == '!' || p[j] == '^')
      if negate {
        j += 1
      }
      let mut matched = false
      let start = j
      while j < p.length() && (p[j] != ']' || j == start) {
        if j + 2 < p.length() && p[j + 1] == '-' && p[j + 2] != ']' {
          if s[si] >= p[j] && s[si] <= p[j + 2] {
            matched = true
          }
          j += 3
        } else {
          if s[si] == p[j] {
            matched = true
          }
          j += 1
        }
      }
      if j >= p.length() {
        // no closing bracket: literal
        return s[si] == '[' && glob_chars(p, pi + 1, s, si + 1)
      }
      matched != negate && glob_chars(p, j + 1, s, si + 1)
    }
    c => si < s.length() && s[si] == c && glob_chars(p, pi + 1, s, si + 1)
  }
}

///|
/// Matches a relative path (with `/`) against a glob (`**` spans segments).
pub fn glob_match(pattern : String, path : String) -> Bool {
  let ps = pattern.split("/").map(fn(s) { s.to_owned() }).collect()
  let ss = path.split("/").map(fn(s) { s.to_owned() }).collect()
  glob_segments(ps, 0, ss, 0)
}

///|
fn glob_segments(
  p : Array[String],
  pi : Int32,
  s : Array[String],
  si : Int32,
) -> Bool {
  if pi == p.length() {
    return si == s.length()
  }
  if p[pi] == "**" {
    for k in si..<=s.length() {
      // `**` does not match dot directories
      if k > si && s[k - 1].has_prefix(".") {
        return false
      }
      if glob_segments(p, pi + 1, s, k) {
        return true
      }
    }
    return false
  }
  si < s.length() &&
  !(s[si].has_prefix(".") && !p[pi].has_prefix(".")) &&
  segment_match(p[pi], s[si]) &&
  glob_segments(p, pi + 1, s, si + 1)
}
