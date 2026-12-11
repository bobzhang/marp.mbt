// A minimal selector parser (subset of postcss-selector-parser) used by the
// CSS nesting desugaring and `:is()` expansion.

///|
priv struct PseudoSel {
  name : String
  /// Raw text inside the parentheses (`None` when there are no parentheses).
  raw : String?
  /// Parsed arguments (when they could be parsed).
  mut args : Array[Complex]?
  /// When true, `args` is serialized instead of `raw`.
  mut modified : Bool
}

///|
priv enum SelNode {
  Combinator(String)
  Tag(String)
  Universal(String)
  Id(String)
  Class(String)
  Attr(String)
  Pseudo(PseudoSel)
  Nesting
  SelComment(String)
  Other(String)
}

///|
/// A complex selector (one item of a selector list).
priv struct Complex {
  before : String
  mut nodes : Array[SelNode]
  after : String
}

///|
priv suberror SelectorError {
  SelectorError(String)
}

///|
fn sel_code(s : String, i : Int32) -> Int32 {
  if i >= 0 && i < s.length() {
    s.at(i).to_int()
  } else {
    -1
  }
}

///|
/// Skip a string starting at `i` (a quote). Returns the index after it.
fn skip_string(s : String, i : Int32) -> Int32 raise SelectorError {
  let q = sel_code(s, i)
  let mut j = i + 1
  while j < s.length() {
    let c = sel_code(s, j)
    if c == '\\' {
      j += 2
    } else if c == q {
      return j + 1
    } else {
      j += 1
    }
  }
  raise SelectorError("unclosed string")
}

///|
/// Find the index of the matching closing bracket for the opening bracket at
/// `i`. Returns the index of the closing bracket.
fn match_bracket(s : String, i : Int32) -> Int32 raise SelectorError {
  let stack = [sel_code(s, i)]
  let mut j = i + 1
  while j < s.length() {
    let c = sel_code(s, j)
    if c == '\\' {
      j += 2
      continue
    }
    if c == '"' || c == '\'' {
      j = skip_string(s, j)
      continue
    }
    if c == '/' && sel_code(s, j + 1) == '*' {
      match s.clamped_view(start=j + 2).find("*/") {
        Some(k) => j = j + 2 + k + 2
        None => raise SelectorError("unclosed comment")
      }
      continue
    }
    if c == '(' || c == '[' {
      stack.push(c)
    } else if c == ')' || c == ']' {
      let open = stack.pop().unwrap_or(-1)
      if (c == ')' && open != '(') || (c == ']' && open != '[') {
        raise SelectorError("mismatched bracket")
      }
      if stack.length() == 0 {
        return j
      }
    }
    j += 1
  }
  raise SelectorError("unclosed bracket")
}

///|
/// Split a selector list at top-level commas, keeping raw pieces.
fn split_selector_list(s : String) -> Array[String] raise SelectorError {
  let pieces = []
  let mut start = 0
  let mut j = 0
  while j < s.length() {
    let c = sel_code(s, j)
    if c == '\\' {
      j += 2
    } else if c == '"' || c == '\'' {
      j = skip_string(s, j)
    } else if c == '(' || c == '[' {
      j = match_bracket(s, j) + 1
    } else if c == '/' && sel_code(s, j + 1) == '*' {
      match s.clamped_view(start=j + 2).find("*/") {
        Some(k) => j = j + 2 + k + 2
        None => raise SelectorError("unclosed comment")
      }
    } else if c == ',' {
      pieces.push(s.unsafe_substring(start~, end=j))
      start = j + 1
      j += 1
    } else {
      j += 1
    }
  }
  pieces.push(s.unsafe_substring(start~, end=s.length()))
  pieces
}

///|
fn parse_selector_list(s : String) -> Array[Complex] raise SelectorError {
  split_selector_list(s).map(parse_complex)
}

///|
fn consume_ident(s : String, i : Int32) -> Int32 {
  let mut j = i
  while j < s.length() {
    let c = sel_code(s, j)
    if is_name_code(c) {
      j += 1
    } else if c == '\\' && j + 1 < s.length() {
      j = consume_escape(s, j)
    } else {
      break
    }
  }
  j
}

///|
fn parse_complex(piece : String) -> Complex raise SelectorError {
  let n = piece.length()
  let mut a = 0
  while a < n && is_css_ws(sel_code(piece, a)) {
    a += 1
  }
  let mut b = n
  while b > a && is_css_ws(sel_code(piece, b - 1)) {
    // keep escaped trailing whitespace
    if b - 2 >= a && sel_code(piece, b - 2) == '\\' {
      break
    }
    b -= 1
  }
  let before = piece.unsafe_substring(start=0, end=a)
  let after = piece.unsafe_substring(start=b, end=n)
  let s = piece.unsafe_substring(start=a, end=b)
  let nodes : Array[SelNode] = []
  let mut i = 0
  let len = s.length()
  while i < len {
    let c = sel_code(s, i)
    if is_css_ws(c) ||
      c == '>' ||
      c == '+' ||
      c == '~' ||
      (c == '|' && sel_code(s, i + 1) == '|') {
      // combinator
      let mut j = i
      while j < len && is_css_ws(sel_code(s, j)) {
        j += 1
      }
      let d = sel_code(s, j)
      let mut value = " "
      if d == '>' || d == '+' || d == '~' {
        let mut k = j + 1
        while k < len && sel_code(s, k) == d && d == '>' {
          k += 1
        }
        value = s.unsafe_substring(start=j, end=k)
        j = k
      } else if d == '|' && sel_code(s, j + 1) == '|' {
        value = "||"
        j += 2
      }
      while j < len && is_css_ws(sel_code(s, j)) {
        j += 1
      }
      nodes.push(Combinator(value))
      i = j
      continue
    }
    match c {
      '.' => {
        let j = consume_ident(s, i + 1)
        if j == i + 1 {
          raise SelectorError("expected class name")
        }
        nodes.push(Class(s.unsafe_substring(start=i, end=j)))
        i = j
      }
      '#' => {
        let j = consume_ident(s, i + 1)
        if j == i + 1 {
          raise SelectorError("expected id")
        }
        nodes.push(Id(s.unsafe_substring(start=i, end=j)))
        i = j
      }
      '[' => {
        let j = match_bracket(s, i) + 1
        nodes.push(Attr(s.unsafe_substring(start=i, end=j)))
        i = j
      }
      ':' => {
        let mut j = i + 1
        if sel_code(s, j) == ':' {
          j += 1
        }
        let k = consume_ident(s, j)
        if k == j {
          raise SelectorError("expected pseudo name")
        }
        let name = s.unsafe_substring(start=i, end=k)
        if sel_code(s, k) == '(' {
          let close = match_bracket(s, k)
          let raw = s.unsafe_substring(start=k + 1, end=close)
          let args = Some(parse_selector_list(raw)) catch { _ => None }
          nodes.push(Pseudo({ name, raw: Some(raw), args, modified: false, }))
          i = close + 1
        } else {
          nodes.push(Pseudo({ name, raw: None, args: None, modified: false, }))
          i = k
        }
      }
      '&' => {
        nodes.push(Nesting)
        i += 1
      }
      '*' => {
        let mut j = i + 1
        if sel_code(s, j) == '|' && sel_code(s, j + 1) != '|' {
          if sel_code(s, j + 1) == '*' {
            j += 2
            nodes.push(Universal(s.unsafe_substring(start=i, end=j)))
          } else {
            j = consume_ident(s, j + 1)
            nodes.push(Tag(s.unsafe_substring(start=i, end=j)))
          }
        } else {
          nodes.push(Universal("*"))
        }
        i = j
      }
      '/' if sel_code(s, i + 1) == '*' => {
        let end = match s.clamped_view(start=i + 2).find("*/") {
          Some(k) => i + 2 + k + 2
          None => raise SelectorError("unclosed comment")
        }
        nodes.push(SelComment(s.unsafe_substring(start=i, end~)))
        i = end
      }
      '|' => {
        // `|tag` (no namespace)
        let j = if sel_code(s, i + 1) == '*' {
          i + 2
        } else {
          consume_ident(s, i + 1)
        }
        nodes.push(Tag(s.unsafe_substring(start=i, end=j)))
        i = j
      }
      _ =>
        if is_name_code(c) || c == '\\' {
          let mut j = consume_ident(s, i)
          if j == i {
            j = i + 1
          }
          if sel_code(s, j) == '|' && sel_code(s, j + 1) != '|' {
            if sel_code(s, j + 1) == '*' {
              j += 2
              nodes.push(Universal(s.unsafe_substring(start=i, end=j)))
            } else {
              j = consume_ident(s, j + 1)
              nodes.push(Tag(s.unsafe_substring(start=i, end=j)))
            }
          } else {
            nodes.push(Tag(s.unsafe_substring(start=i, end=j)))
          }
          i = j
        } else if c == '%' {
          nodes.push(Other("%"))
          i += 1
        } else {
          raise SelectorError("unexpected character")
        }
    }
  }
  { before, nodes, after, }
}

///|
fn complex_to_string(c : Complex) -> String {
  let sb = StringBuilder()
  sb.write_string(c.before)
  for n in c.nodes {
    sb.write_string(sel_node_to_string(n))
  }
  sb.write_string(c.after)
  sb.to_string()
}

///|
fn complexes_to_string(cs : Array[Complex]) -> String {
  cs.map(complex_to_string).join(",")
}

///|
fn sel_node_to_string(n : SelNode) -> String {
  match n {
    Combinator(" ") => " "
    Combinator(v) => " " + v + " "
    Tag(v)
    | Universal(v)
    | Id(v)
    | Class(v)
    | Attr(v)
    | SelComment(v)
    | Other(v) => v
    Nesting => "&"
    Pseudo(p) =>
      match p.raw {
        None => p.name
        Some(raw) =>
          if p.modified && p.args is Some(args) {
            p.name + "(" + complexes_to_string(args) + ")"
          } else {
            p.name + "(" + raw + ")"
          }
      }
  }
}

///|
fn clone_complex(c : Complex) -> Complex {
  { before: c.before, nodes: c.nodes.map(clone_sel_node), after: c.after, }
}

///|
fn clone_sel_node(n : SelNode) -> SelNode {
  match n {
    Pseudo(p) =>
      Pseudo({
        name: p.name,
        raw: p.raw,
        args: p.args.map(a => a.map(clone_complex)),
        modified: p.modified,
      })
    other => other
  }
}

///|
fn pseudo_name_lower(p : PseudoSel) -> String {
  p.name.to_lower()
}

///|
fn is_pseudo_element(n : SelNode) -> Bool {
  match n {
    Pseudo(p) => {
      let name = pseudo_name_lower(p)
      name.has_prefix("::") ||
      name == ":before" ||
      name == ":after" ||
      name == ":first-letter" ||
      name == ":first-line"
    }
    _ => false
  }
}

///|
fn has_combinator(c : Complex) -> Bool {
  c.nodes.iter().any(n => n is Combinator(_))
}

///|
fn complex_has_nesting(c : Complex) -> Bool {
  for n in c.nodes {
    match n {
      Nesting => return true
      Pseudo(p) =>
        if p.args is Some(args) {
          for a in args {
            if complex_has_nesting(a) {
              return true
            }
          }
        } else if p.raw is Some(raw) && raw.contains("&") {
          return true
        }
      _ => ()
    }
  }
  false
}

///|
/// Rank used to sort a compound selector.
fn sel_rank(n : SelNode) -> Int32 {
  match n {
    Universal(_) => 0
    Tag(_) | Other(_) => 1
    Pseudo(_) if is_pseudo_element(n) => 2
    Nesting => 3
    Id(_) => 4
    Class(_) => 5
    Attr(_) => 6
    Pseudo(_) => 7
    SelComment(_) => 8
    Combinator(_) => 9
  }
}

///|
fn stable_sort(arr : Array[SelNode]) -> Unit {
  for i = 1; i < arr.length(); i = i + 1 {
    let x = arr[i]
    let mut j = i - 1
    while j >= 0 && sel_rank(arr[j]) > sel_rank(x) {
      arr[j + 1] = arr[j]
      j -= 1
    }
    arr[j + 1] = x
  }
}

///|
/// `sortCompoundSelectorsInsideComplexSelector`.
fn sort_compounds(c : Complex, drop_universal : Bool) -> Unit {
  let groups : Array[Array[SelNode]] = []
  let mut current : Array[SelNode] = []
  for n in c.nodes {
    if n is Combinator(_) {
      groups.push(current)
      groups.push([n])
      current = []
    } else if is_pseudo_element(n) {
      groups.push(current)
      current = [n]
    } else {
      current.push(n)
    }
  }
  groups.push(current)
  let sorted : Array[SelNode] = []
  for g in groups {
    let g = if drop_universal {
      // drop a universal selector when more specific selectors exist
      let has_specific = g
        .iter()
        .any(n => {
          match n {
            Tag(_) | Attr(_) | Class(_) | Id(_) | Pseudo(_) => true
            _ => false
          }
        })
      if has_specific {
        g.filter(n => !(n is Universal(_)))
      } else {
        g
      }
    } else {
      // remove duplicated universal selectors
      let out = []
      let mut seen = false
      for n in g {
        if n is Universal(_) {
          if seen {
            continue
          }
          seen = true
        }
        out.push(n)
      }
      out
    }
    stable_sort(g)
    for n in g {
      sorted.push(n)
    }
  }
  let out : Array[SelNode] = []
  for i, n in sorted {
    if i > 0 && n is Tag(_) && sorted[i - 1] is Tag(_) {
      out.push(
        Pseudo({
          name: ":is",
          raw: Some(sel_node_to_string(n)),
          args: Some([{ before: "", nodes: [n], after: "", }]),
          modified: true,
        }),
      )
    } else {
      out.push(n)
    }
  }
  c.nodes = out
}

// ---------------------------------------------------------------------------
// @csstools/selector-resolve-nested

///|
fn prepare_parent(parent : Array[Complex], force_is : Bool) -> Array[SelNode] {
  let compound = parent.length() == 1 &&
    !parent[0].nodes.iter().any(n => n is Combinator(_) || is_pseudo_element(n))
  if force_is || !compound {
    let args = parent.map(clone_complex)
    [
      Pseudo({
        name: ":is",
        raw: Some(complexes_to_string(args)),
        args: Some(args),
        modified: true,
      }),
    ]
  } else {
    parent[0].nodes.map(clone_sel_node)
  }
}

///|
/// Replace `&` in the complex selector. Returns true if replaced.
fn replace_nesting(
  c : Complex,
  parent : Array[Complex],
  force_is : Bool,
) -> Bool {
  let out : Array[SelNode] = []
  let mut replaced = false
  for n in c.nodes {
    match n {
      Nesting => {
        for p in prepare_parent(parent, force_is) {
          out.push(p)
        }
        replaced = true
      }
      Pseudo(p) => {
        if p.args is Some(args) {
          let is_has = pseudo_name_lower(p) == ":has"
          let mut any = false
          for a in args {
            if replace_nesting(a, parent, is_has) {
              any = true
            }
          }
          if any {
            p.modified = true
          }
        }
        out.push(n)
      }
      _ => out.push(n)
    }
  }
  c.nodes = out
  if replaced {
    sort_compounds(c, false)
  }
  replaced
}

///|
/// Normalize the whitespace around combinators (all combinators are
/// serialized normalized). Applied to modified pseudo arguments too.
fn resolve_nested_selector(child : String, parent : String) -> String? {
  let parent_list = parse_selector_list(parent) catch { _ => return None }
  let pieces = split_selector_list(child) catch { _ => return None }
  let results = []
  for piece in pieces {
    let c = parse_complex(piece) catch { _ => return None }
    if !complex_has_nesting(c) {
      if c.nodes.length() > 0 && c.nodes[0] is Combinator(_) {
        c.nodes.insert(0, Nesting)
      } else {
        c.nodes.insert(0, Combinator(" "))
        c.nodes.insert(0, Nesting)
      }
    }
    let _ = replace_nesting(c, parent_list, false)
    results.push(complex_to_string(c))
  }
  let r = results.join(",")
  if r == "" {
    None
  } else {
    Some(r)
  }
}
