// CSS nesting desugaring equivalent to Marpit's `postcss/nesting.js`:
// `postcss-nesting` (edition 2024-02) followed by
// `@csstools/postcss-is-pseudo-class` for transformed rules whose selector
// includes `:is(section` or `:is(:root`.

// ---------------------------------------------------------------------------
// postcss-nesting

///|
fn cleanup_parent(node : Node) -> Unit {
  let ns = node.children()
  if ns.length() == 0 {
    node.remove()
    return
  }
  let comments = ns.filter(n => n.kind == Comment)
  if comments.length() == ns.length() {
    node.replace_with(comments)
  }
}

///|
fn shift_nodes_before_parent(node : Node, parent : Node) -> Unit {
  let index = parent.index_of(node)
  if index > 0 {
    let head = parent.clone_before()
    head.remove_all()
    head.append(parent.children()[0:index].to_owned())
    head.raws.semicolon = Some(true)
    cleanup_parent(head)
  }
  parent.before_node(node)
  parent.raws.semicolon = Some(true)
}

///|
fn transform_rule_within_rule(child : Node, parent : Node) -> Unit {
  guard resolve_nested_selector(child.selector, parent.selector) is Some(r) else {
    return
  }
  shift_nodes_before_parent(child, parent)
  child.selector = r
  if child.selector == parent.selector {
    child.append(parent.children().copy())
  }
  cleanup_parent(parent)
}

///|
fn is_nesting_wrapper_at_rule(name : String) -> Bool {
  match name.to_lower() {
    "container"
    | "document"
    | "media"
    | "supports"
    | "layer"
    | "starting-style" => true
    _ => false
  }
}

///|
fn atrule_within_rule(atrule : Node, parent : Node) -> Unit {
  shift_nodes_before_parent(atrule, parent)
  if atrule.nodes is Some(ns) {
    let clone = parent.clone()
    clone.remove_all()
    clone.append(ns.copy())
    atrule.append_node(clone)
    cleanup_parent(parent)
    nesting_walk(clone)
  } else {
    cleanup_parent(parent)
  }
}

///|
fn nesting_walk(node : Node) -> Unit {
  node.each(child => {
    if child.parent is Some(container) {
      if child.kind == Rule &&
        container.kind == Rule &&
        !child.selectors().iter().any(s => s.contains("|")) {
        transform_rule_within_rule(child, container)
      } else if child.kind == AtRule &&
        container.kind == Rule &&
        is_nesting_wrapper_at_rule(child.name) {
        atrule_within_rule(child, container)
      }
    }
    if child.children().length() > 0 {
      nesting_walk(child)
    }
  })
}

///|
fn ampersand_to_scope(rule : Node) -> Unit {
  let mut p = rule.parent
  while p is Some(n) {
    if n.kind == Rule || (n.kind == AtRule && n.name.to_lower() == "scope") {
      return
    }
    p = n.parent
  }
  let list = parse_selector_list(rule.selector) catch { _ => return }
  if !list.iter().any(complex_has_nesting) {
    return
  }
  if resolve_nested_selector(rule.selector, ":scope") is Some(r) {
    rule.selector = r
  }
}

///|
/// The `Rule` visitor of postcss-nesting (edition 2024-02).
pub fn postcss_nesting_rule(rule : Node) -> Unit {
  nesting_walk(rule)
  if rule.selector.contains("&") {
    ampersand_to_scope(rule)
  }
}

///|
/// `/:is\((?:section|:root)\b/`
fn matches_is_section_or_root(s : String) -> Bool {
  let mut from = 0
  while true {
    let k = index_of_from(s, ":is(", from)
    if k < 0 {
      break
    }
    let rest = k + 4
    for word in ["section", ":root"] {
      if s.length() >= rest + word.length() &&
        s.unsafe_substring(start=rest, end=rest + word.length()) == word {
        let next = sel_code(s, rest + word.length())
        let is_word = (next >= 'a' && next <= 'z') ||
          (next >= 'A' && next <= 'Z') ||
          (next >= '0' && next <= '9') ||
          next == '_'
        if !is_word {
          return true
        }
      }
    }
    from = k + 1
  }
  false
}

///|
/// Desugar CSS nesting like Marpit's `postcss/nesting.js` plugin.
pub fn desugar_nesting(root : Node) -> Unit {
  let rules : Array[Node] = []
  let originals : Array[String] = []
  root.walk(n => {
    if n.kind == Rule {
      rules.push(n)
      originals.push(n.selector)
    }
  })
  root.walk_rules(postcss_nesting_rule)
  for i, rule in rules {
    if originals[i] != rule.selector &&
      matches_is_section_or_root(rule.selector) {
      expand_is_pseudo_class(rule)
    }
  }
}

// ---------------------------------------------------------------------------
// @csstools/postcss-is-pseudo-class

///|
priv struct Spec {
  a : Int32
  b : Int32
  c : Int32
}

///|
fn spec_add(x : Spec, y : Spec) -> Spec {
  { a: x.a + y.a, b: x.b + y.b, c: x.c + y.c, }
}

///|
fn spec_gt(x : Spec, y : Spec) -> Bool {
  if x.a != y.a {
    x.a > y.a
  } else if x.b != y.b {
    x.b > y.b
  } else {
    x.c > y.c
  }
}

///|
fn spec_max_list(list : Array[Complex]) -> Spec {
  let mut m = { a: 0, b: 0, c: 0, }
  for c in list {
    let s = spec_complex(c)
    if spec_gt(s, m) {
      m = s
    }
  }
  m
}

///|
fn spec_complex(c : Complex) -> Spec {
  let mut s = { a: 0, b: 0, c: 0, }
  for n in c.nodes {
    s = spec_add(s, spec_node(n))
  }
  s
}

///|
fn spec_node(n : SelNode) -> Spec {
  match n {
    Id(_) => { a: 1, b: 0, c: 0, }
    Class(_) | Attr(_) => { a: 0, b: 1, c: 0, }
    Tag(_) | Other(_) => { a: 0, b: 0, c: 1, }
    Pseudo(_) if is_pseudo_element(n) => { a: 0, b: 0, c: 1, }
    Pseudo(p) =>
      match pseudo_name_lower(p) {
        ":where" => { a: 0, b: 0, c: 0, }
        ":is"
        | ":not"
        | ":has"
        | ":matches"
        | ":-webkit-any"
        | ":-moz-any"
        | ":-csstools-matches" =>
          match p.args {
            Some(args) => spec_max_list(args)
            None => { a: 0, b: 0, c: 0, }
          }
        _ => { a: 0, b: 1, c: 0, }
      }
    _ => { a: 0, b: 0, c: 0, }
  }
}

///|
priv struct IsSite {
  container : Complex
  index : Int32
}

///|
/// Collect `:is()` pseudo nodes to split (in document order).
fn collect_is_sites(
  c : Complex,
  parent_pseudo : String?,
  inside_is : Bool,
  sites : Array[IsSite],
  nested : Ref[Bool],
) -> Unit {
  for i, n in c.nodes {
    guard n is Pseudo(p) else { continue }
    let name = pseudo_name_lower(p)
    if name == ":is" {
      let has_args = match p.args {
        Some(args) => !(args.length() == 1 && args[0].nodes.length() == 0)
        None => false
      }
      if !has_args {
        continue
      }
      if parent_pseudo is Some(":has") {
        continue
      }
      if inside_is {
        nested.val = true
        continue
      }
      sites.push({ container: c, index: i, })
      continue
    }
    if p.args is Some(args) {
      for a in args {
        collect_is_sites(a, Some(name), inside_is, sites, nested)
      }
    }
  }
}

///|
fn split_is_selectors(list : Array[String], depth : Int32) -> Array[String] {
  let out = []
  for t in list {
    if !t.to_lower().contains(":is") {
      out.push(t)
      continue
    }
    let c = parse_complex(t) catch {
      _ => {
        out.push(t)
        continue
      }
    }
    // unwrap `:not(:is(...))`
    unwrap_not_is(c)
    let sites = []
    let nested : Ref[Bool] = { val: false, }
    collect_is_sites(c, None, false, sites, nested)
    // also collect inside :is args for nesting detection
    for site in sites {
      if site.container.nodes[site.index] is Pseudo(p) && p.args is Some(args) {
        for a in args {
          let dummy = []
          collect_is_sites(a, Some(":is"), true, dummy, nested)
        }
      }
    }
    if sites.length() == 0 {
      out.push(complex_to_string(c))
      continue
    }
    let groups : Array[Array[String]] = []
    for site in sites {
      guard site.container.nodes[site.index] is Pseudo(p) else { continue }
      let args = p.args.unwrap()
      let spec_n = spec_max_list(args)
      let options = []
      for a in args {
        let sa = spec_complex(a)
        let sb = StringBuilder()
        sb.write_string(js_trim(complex_to_string(a)))
        for _ in 0..<(spec_n.a - sa.a) {
          sb.write_string(":not(#does-not-exist)")
        }
        for _ in 0..<(spec_n.b - sa.b) {
          sb.write_string(":not(.does-not-exist)")
        }
        for _ in 0..<(spec_n.c - sa.c) {
          sb.write_string(":not(does-not-exist)")
        }
        options.push(sb.to_string())
      }
      groups.push(options)
    }
    let results = []
    let combo = Array::make(groups.length(), 0)
    while true {
      // build
      for k, site in sites {
        let option = groups[k][combo[k]]
        let args = Some(parse_selector_list(option)) catch { _ => None }
        site.container.nodes[site.index] = Pseudo({
          name: ":-csstools-matches",
          raw: Some(option),
          args,
          modified: false,
        })
      }
      results.push(complex_to_string(c))
      // next combination (last varies fastest)
      let mut k = groups.length() - 1
      while k >= 0 {
        combo[k] += 1
        if combo[k] < groups[k].length() {
          break
        }
        combo[k] = 0
        k -= 1
      }
      if k < 0 {
        break
      }
    }
    let results = if nested.val && depth < 10 {
      split_is_selectors(results, depth + 1)
    } else {
      results
    }
    for r in results {
      out.push(r)
    }
  }
  out
}

///|
fn unwrap_not_is(c : Complex) -> Unit {
  for n in c.nodes {
    guard n is Pseudo(p) && p.args is Some(args) else { continue }
    if pseudo_name_lower(p) == ":not" &&
      args.length() == 1 &&
      args[0].nodes.length() == 1 &&
      args[0].nodes[0] is Pseudo(inner) &&
      pseudo_name_lower(inner) == ":is" &&
      inner.args is Some(inner_args) {
      p.args = Some(inner_args)
      p.modified = true
    } else {
      for a in args {
        unwrap_not_is(a)
      }
    }
  }
}

///|
fn marker_inner(n : SelNode) -> Complex? {
  match n {
    Pseudo(p) if p.name == ":-csstools-matches" =>
      match p.args {
        Some(args) if args.length() == 1 => Some(args[0])
        _ => None
      }
    _ => None
  }
}

///|
fn is_marker(n : SelNode) -> Bool {
  n is Pseudo(p) && p.name == ":-csstools-matches"
}

///|
fn is_in_compound_with_one_other_element(c : Complex) -> Bool {
  if c.nodes.length() != 2 {
    return false
  }
  let (mark, other) = if is_marker(c.nodes[0]) {
    (0, 1)
  } else if is_marker(c.nodes[1]) {
    (1, 0)
  } else {
    return false
  }
  guard marker_inner(c.nodes[mark]) is Some(inner) else { return false }
  let o = c.nodes[other]
  if o is Combinator(_) || is_pseudo_element(o) {
    return false
  }
  c.nodes = inner.nodes.map(clone_sel_node)
  c.nodes.push(o)
  true
}

///|
fn is_pseudo_in_first_compound(c : Complex) -> Bool {
  let mut mark = -1
  for i, n in c.nodes {
    if n is Combinator(_) || is_pseudo_element(n) {
      return false
    }
    if is_marker(n) && marker_inner(n) is Some(_) {
      mark = i
      break
    }
  }
  if mark < 0 {
    return false
  }
  let inner = marker_inner(c.nodes[mark]).unwrap()
  let out = inner.nodes.map(clone_sel_node)
  for i, n in c.nodes {
    if i != mark {
      out.push(n)
    }
  }
  c.nodes = out
  true
}

///|
fn same_preceding_element(c : Complex) -> Bool {
  let mut o = -1
  for i, n in c.nodes {
    if is_pseudo_element(n) {
      return false
    }
    if n is Combinator(_) {
      o = i
      break
    }
  }
  if o < 0 {
    return false
  }
  guard c.nodes[o] is Combinator(comb) && (comb == ">" || comb == "+") else {
    return false
  }
  if o + 1 >= c.nodes.length() {
    return false
  }
  guard marker_inner(c.nodes[o + 1]) is Some(inner) else { return false }
  if inner.nodes.length() != 3 {
    return false
  }
  guard inner.nodes[1] is Combinator(ic) && ic == comb else { return false }
  let out = []
  for i = 0; i < o; i = i + 1 {
    out.push(c.nodes[i])
  }
  for n in inner.nodes {
    out.push(clone_sel_node(n))
  }
  for i = o + 2; i < c.nodes.length(); i = i + 1 {
    out.push(c.nodes[i])
  }
  c.nodes = out
  true
}

///|
fn rewrite_markers(c : Complex) -> Unit {
  let mut i = 0
  while i < c.nodes.length() {
    let n = c.nodes[i]
    guard n is Pseudo(p) else {
      i += 1
      continue
    }
    if pseudo_name_lower(p) == ":is" &&
      p.args is Some(args) &&
      args.length() == 1 &&
      args[0].nodes.length() == 0 {
      c.nodes[i] = Pseudo({
        name: ":not",
        raw: Some("*"),
        args: Some([{ before: "", nodes: [Universal("*")], after: "", }]),
        modified: false,
      })
      i += 1
      continue
    }
    if p.name != ":-csstools-matches" {
      if p.args is Some(args) {
        for a in args {
          if complex_to_string(a).contains(":-csstools-matches") {
            rewrite_markers(a)
            p.modified = true
          }
        }
      }
      i += 1
      continue
    }
    if p.args is Some(args) {
      for a in args {
        rename_pseudo_elements(a)
      }
    }
    match p.args {
      None => {
        c.nodes.remove(i) |> ignore
        continue
      }
      Some(args) if args.length() == 0 => {
        c.nodes.remove(i) |> ignore
        continue
      }
      Some(args) if args.length() == 1 && !has_combinator(args[0]) => {
        c.nodes.remove(i) |> ignore
        let inner = args[0].nodes
        for k, m in inner {
          c.nodes.insert(i + k, clone_sel_node(m))
        }
        i += inner.length()
        continue
      }
      Some(args) if args.length() == 1 =>
        if c.nodes.length() == 1 {
          // the marker is the sole content: unwrap
          c.nodes = args[0].nodes.map(clone_sel_node)
          i = 0
          continue
        } else if is_in_compound_with_one_other_element(c) ||
          is_pseudo_in_first_compound(c) ||
          same_preceding_element(c) {
          i = 0
          continue
        } else if (i == 0 || c.nodes[i - 1] is Combinator(_)) &&
          (i == c.nodes.length() - 1 || c.nodes[i + 1] is Combinator(_)) {
          // the marker is a whole compound: unwrap in place
          c.nodes.remove(i) |> ignore
          let inner = args[0].nodes
          for k, m in inner {
            c.nodes.insert(i + k, clone_sel_node(m))
          }
          i += inner.length()
        } else {
          c.nodes[i] = Pseudo({
            name: ":is",
            raw: p.raw,
            args: p.args,
            modified: true,
          })
          i += 1
        }
      Some(_) => {
        c.nodes[i] = Pseudo({
          name: ":is",
          raw: p.raw,
          args: p.args,
          modified: true,
        })
        i += 1
      }
    }
  }
}

///|
/// Pseudo-elements in `:is()` are invalid: rename them to
/// `::-csstools-invalid-<name>`.
fn rename_pseudo_elements(c : Complex) -> Unit {
  for i, n in c.nodes {
    if is_pseudo_element(n) && n is Pseudo(p) {
      let mut name = p.name
      while name.has_prefix(":") {
        name = name.unsafe_substring(start=1, end=name.length())
      }
      c.nodes[i] = Pseudo({ ..p, name: "::-csstools-invalid-" + name, })
    }
  }
}

///|
fn complex_selectors(list : Array[String]) -> Array[String] {
  let out = []
  for t in list {
    if !t.contains(":-csstools-matches") && !t.to_lower().contains(":is") {
      out.push(t)
      continue
    }
    let c = parse_complex(t) catch {
      _ => {
        out.push(t)
        continue
      }
    }
    rewrite_markers(c)
    sort_compounds(c, true)
    out.push(complex_to_string(c))
  }
  out
}

///|
fn always_valid_complex(c : Complex) -> Bool {
  for n in c.nodes {
    match n {
      Class(_) | Id(_) | Tag(_) | Universal(_) | SelComment(_) => ()
      Attr(raw) => {
        // flagged when it has the case-insensitive flag
        let inner = js_trim(raw.unsafe_substring(start=1, end=raw.length() - 1))
        if inner.length() >= 2 {
          let last = sel_code(inner, inner.length() - 1)
          let prev = sel_code(inner, inner.length() - 2)
          if (last == 'i' || last == 'I') && is_css_ws(prev) {
            return false
          }
        }
      }
      Combinator(v) =>
        if v != ">" && v != "+" && v != "~" && v != " " {
          return false
        }
      Pseudo(p) => {
        let name = pseudo_name_lower(p)
        if p.raw is None && (name == ":hover" || name == ":focus") {
          continue
        }
        if name == ":not" &&
          p.args is Some(args) &&
          args.length() == 1 &&
          !has_combinator(args[0]) {
          if !always_valid_complex(args[0]) {
            return false
          }
          continue
        }
        return false
      }
      Nesting | Other(_) => return false
    }
  }
  true
}

///|
fn always_valid_selector(s : String) -> Bool {
  let list = parse_selector_list(s) catch { _ => return false }
  list.iter().all(always_valid_complex)
}

///|
/// Apply `@csstools/postcss-is-pseudo-class` (with `preserve: false`) to the
/// rule: expand `:is()` into separate selectors / rules.
pub fn expand_is_pseudo_class(rule : Node) -> Unit {
  if rule.selector == "" || !rule.selector.to_lower().contains(":is(") {
    return
  }
  guard rule.parent is Some(_) else { return }
  let selectors = rule.selectors()
  let expanded = complex_selectors(split_is_selectors(selectors, 0))
  let unique : Array[String] = []
  for s in expanded {
    if s != "" && !unique.contains(s) {
      unique.push(s)
    }
  }
  let keep = []
  let mut changed = false
  for s in unique {
    if selectors.contains(s) {
      keep.push(s)
    } else if always_valid_selector(s) {
      keep.push(s)
      changed = true
    } else {
      let c = rule.clone(selector=s)
      rule.before_node(c)
      changed = true
    }
  }
  if keep.length() > 0 && changed {
    let c = rule.clone()
    c.set_selectors(keep)
    rule.before_node(c)
  }
  if changed {
    rule.remove()
  }
}
