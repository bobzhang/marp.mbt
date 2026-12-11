// Port of PostCSS `lib/stringifier.js`.

///|
fn default_raw(detect : String) -> String {
  match detect {
    "after" => "\n"
    "beforeClose" => "\n"
    "beforeComment" => "\n"
    "beforeDecl" => "\n"
    "beforeOpen" => " "
    "beforeRule" => "\n"
    "colon" => ": "
    "commentLeft" => " "
    "commentRight" => " "
    "emptyBody" => ""
    "indent" => "    "
    _ => ""
  }
}

///|
fn own_raw(node : Node, own : String) -> String? {
  match own {
    "before" => node.raws.before
    "after" => node.raws.after
    "between" => node.raws.between
    "afterName" | "after_name" => node.raws.after_name
    "left" => node.raws.left
    "right" => node.raws.right
    "important" => node.raws.important
    "ownSemicolon" | "own_semicolon" => node.raws.own_semicolon
    "indent" => node.raws.indent
    _ => None
  }
}

///|
/// Get a raw value with PostCSS's inference (`node.raw(prop, defaultType)`).
/// `prop` is the own raw name (`before`, `after`, `between`, `afterName`,
/// `left`, `right`, `important`, ...); `detect` is the inference type
/// (`beforeDecl`, `beforeRule`, `beforeOpen`, `colon`, `indent`, ...).
pub fn Node::raw(self : Node, prop : String, detect? : String) -> String {
  raw_str(self, Some(prop), detect.unwrap_or(prop))
}

///|
fn raw_str(node : Node, own : String?, detect : String) -> String {
  if own is Some(own) && own_raw(node, own) is Some(v) {
    return v
  }
  let parent = node.parent
  if detect == "before" {
    match parent {
      None => return ""
      Some(p) =>
        if p.kind == Root && p.first() is Some(f) && physical_equal(f, node) {
          return ""
        }
    }
  }
  guard parent is Some(_) else { return default_raw(detect) }
  let root = node.top()
  if detect == "before" || detect == "after" {
    return before_after(node, detect)
  }
  let v = match detect {
    "beforeClose" => raw_before_close(root)
    "beforeComment" => raw_before_comment(root, node)
    "beforeDecl" => raw_before_decl(root, node)
    "beforeOpen" => raw_before_open(root)
    "beforeRule" => raw_before_rule(root)
    "colon" => raw_colon(root)
    "emptyBody" => raw_empty_body(root)
    "indent" => raw_indent(root)
    _ =>
      match own {
        Some(own) => {
          let mut value = None
          let _ = root.walk_until(i => {
            value = own_raw(i, own)
            value is None
          })
          value
        }
        None => None
      }
  }
  match v {
    Some(v) => v
    None => default_raw(detect)
  }
}

///|
fn raw_semicolon(node : Node) -> Bool {
  if node.raws.semicolon is Some(v) {
    return v
  }
  guard node.parent is Some(_) else { return false }
  let root = node.top()
  let mut value = None
  let _ = root.walk_until(i => {
    match i.nodes {
      Some(ns) if ns.length() > 0 && ns[ns.length() - 1].kind == Decl => {
        value = i.raws.semicolon
        value is None
      }
      _ => true
    }
  })
  value.unwrap_or(false)
}

///|
fn before_after(node : Node, detect : String) -> String {
  let mut value = if node.kind == Decl {
    raw_str(node, None, "beforeDecl")
  } else if node.kind == Comment {
    raw_str(node, None, "beforeComment")
  } else if detect == "before" {
    raw_str(node, None, "beforeRule")
  } else {
    raw_str(node, None, "beforeClose")
  }
  let mut depth = 0
  let mut buf = node.parent
  while buf is Some(b) && b.kind != Root {
    depth += 1
    buf = b.parent
  }
  if value.contains("\n") {
    let indent = raw_str(node, None, "indent")
    if indent.length() > 0 {
      for _ in 0..<depth {
        value += indent
      }
    }
  }
  value
}

///|
/// `value.replace(/[^\n]+$/, '')`
fn strip_after_last_newline(v : String) -> String {
  match v.rev_find("\n") {
    Some(i) => v.unsafe_substring(start=0, end=i + 1)
    None => v
  }
}

///|
fn raw_before_close(root : Node) -> String? {
  let mut value : String? = None
  let _ = root.walk_until(i => {
    if i.children().length() > 0 && i.raws.after is Some(after) {
      value = Some(
        if after.contains("\n") {
          strip_after_last_newline(after)
        } else {
          after
        },
      )
      return false
    }
    true
  })
  match value {
    Some(v) if v != "" => Some(strip_non_space(v))
    v => v
  }
}

///|
fn raw_before_comment(root : Node, node : Node) -> String? {
  let mut value : String? = None
  let _ = root.walk_until(i => {
    if i.kind == Comment && i.raws.before is Some(b) {
      value = Some(
        if b.contains("\n") {
          strip_after_last_newline(b)
        } else {
          b
        },
      )
      return false
    }
    true
  })
  match value {
    None => Some(raw_str(node, None, "beforeDecl"))
    Some(v) if v != "" => Some(strip_non_space(v))
    v => v
  }
}

///|
fn raw_before_decl(root : Node, node : Node) -> String? {
  let mut value : String? = None
  let _ = root.walk_until(i => {
    if i.kind == Decl && i.raws.before is Some(b) {
      value = Some(
        if b.contains("\n") {
          strip_after_last_newline(b)
        } else {
          b
        },
      )
      return false
    }
    true
  })
  match value {
    None => Some(raw_str(node, None, "beforeRule"))
    Some(v) if v != "" => Some(strip_non_space(v))
    v => v
  }
}

///|
fn raw_before_open(root : Node) -> String? {
  let mut value : String? = None
  let _ = root.walk_until(i => {
    if i.kind != Decl {
      value = i.raws.between
      if value is Some(_) {
        return false
      }
    }
    true
  })
  value
}

///|
fn raw_before_rule(root : Node) -> String? {
  let mut value : String? = None
  let _ = root.walk_until(i => {
    if i.nodes is Some(_) {
      let is_root_first = match (i.parent, root.first()) {
        (Some(p), Some(f)) => physical_equal(p, root) && physical_equal(f, i)
        _ => false
      }
      if !is_root_first && i.raws.before is Some(b) {
        value = Some(
          if b.contains("\n") {
            strip_after_last_newline(b)
          } else {
            b
          },
        )
        return false
      }
    }
    true
  })
  match value {
    Some(v) if v != "" => Some(strip_non_space(v))
    v => v
  }
}

///|
fn raw_colon(root : Node) -> String? {
  let mut value : String? = None
  let _ = root.walk_until(i => {
    if i.kind == Decl && i.raws.between is Some(b) {
      let sb = StringBuilder()
      for c in b {
        if c == ':' || is_js_space(c.to_int()) {
          sb.write_char(c)
        }
      }
      value = Some(sb.to_string())
      return false
    }
    true
  })
  value
}

///|
fn raw_empty_body(root : Node) -> String? {
  let mut value : String? = None
  let _ = root.walk_until(i => {
    if i.nodes is Some(ns) && ns.length() == 0 {
      value = i.raws.after
      if value is Some(_) {
        return false
      }
    }
    true
  })
  value
}

///|
fn raw_indent(root : Node) -> String? {
  if root.raws.indent is Some(v) && v != "" {
    return Some(v)
  }
  let mut value : String? = None
  let _ = root.walk_until(i => {
    if i.parent is Some(p) &&
      !physical_equal(p, root) &&
      p.parent is Some(pp) &&
      physical_equal(pp, root) &&
      i.raws.before is Some(b) {
      let last = match b.rev_find("\n") {
        Some(k) => b.unsafe_substring(start=k + 1, end=b.length())
        None => b
      }
      value = Some(strip_non_space(last))
      return false
    }
    true
  })
  value
}

///|
fn raw_value_of(node : Node, prop : String) -> String {
  let (value, raw) = match prop {
    "selector" => (node.selector, node.raws.selector)
    "value" => (node.value, node.raws.value)
    _ => (node.params, node.raws.params)
  }
  match raw {
    Some(r) if r.value == value => r.raw
    _ => value
  }
}

///|
priv struct Builder {
  buf : StringBuilder
}

///|
fn Builder::stringify(self : Builder, node : Node, semicolon : Bool) -> Unit {
  match node.kind {
    Root => {
      self.body(node)
      if node.raws.after is Some(a) {
        self.buf.write_string(a)
      }
    }
    Rule => {
      self.block(node, raw_value_of(node, "selector"))
      if node.raws.own_semicolon is Some(s) {
        self.buf.write_string(s)
      }
    }
    AtRule => {
      let mut name = "@" + node.name
      let params = if node.params != "" {
        raw_value_of(node, "params")
      } else {
        ""
      }
      match node.raws.after_name {
        Some(a) => name += a
        None => if params != "" { name += " " }
      }
      if node.nodes is Some(_) {
        self.block(node, name + params)
      } else {
        let end = node.raws.between.unwrap_or("") +
          (if semicolon { ";" } else { "" })
        self.buf.write_string(name + params + end)
      }
    }
    Decl => {
      let between = raw_str(node, Some("between"), "colon")
      self.buf.write_string(node.prop + between + raw_value_of(node, "value"))
      if node.important {
        self.buf.write_string(node.raws.important.unwrap_or(" !important"))
      }
      if semicolon {
        self.buf.write_string(";")
      }
    }
    Comment => {
      let left = raw_str(node, Some("left"), "commentLeft")
      let right = raw_str(node, Some("right"), "commentRight")
      self.buf.write_string("/*" + left + node.text + right + "*/")
    }
  }
}

///|
fn Builder::block(self : Builder, node : Node, start : String) -> Unit {
  let between = raw_str(node, Some("between"), "beforeOpen")
  self.buf.write_string(start + between + "{")
  let after = if node.children().length() > 0 {
    self.body(node)
    raw_str(node, Some("after"), "after")
  } else {
    raw_str(node, Some("after"), "emptyBody")
  }
  self.buf.write_string(after)
  self.buf.write_string("}")
}

///|
fn Builder::body(self : Builder, node : Node) -> Unit {
  let ns = node.children()
  let mut last = ns.length() - 1
  while last > 0 {
    if ns[last].kind != Comment {
      break
    }
    last -= 1
  }
  let semicolon = raw_semicolon(node)
  for i, child in ns {
    let before = raw_str(child, Some("before"), "before")
    self.buf.write_string(before)
    self.stringify(child, last != i || semicolon)
  }
}

///|
/// Stringify the node like PostCSS `node.toString()`.
pub fn stringify(node : Node) -> String {
  let b : Builder = { buf: StringBuilder(), }
  b.stringify(node, false)
  b.buf.to_string()
}

///|
pub impl Show for Node with fn output(self, logger) {
  logger.write_string(stringify(self))
}

///|
/// Stringify the node (PostCSS `node.toString()`).
pub fn Node::to_string(self : Node) -> String {
  stringify(self)
}
