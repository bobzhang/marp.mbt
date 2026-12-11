// A PostCSS-compatible mutable CSS AST.
//
// The tree mirrors PostCSS's `Root`, `Rule`, `AtRule`, `Declaration` and
// `Comment` nodes with a single `Node` struct. Tree manipulation methods
// (`append`, `insert_before`, `replace_with`, ...) and raws handling follow
// PostCSS 8 semantics closely so that the stringified output matches.

///|
/// The type of a node.
#derive(Eq, Debug)
pub(all) enum NodeKind {
  Root
  Rule
  AtRule
  Decl
  Comment
}

///|
/// Shows the PostCSS type name (`root`, `rule`, `atrule`, `decl`, `comment`).
pub impl Show for NodeKind with fn output(self, logger) {
  logger.write_string(
    match self {
      Root => "root"
      Rule => "rule"
      AtRule => "atrule"
      Decl => "decl"
      Comment => "comment"
    },
  )
}

///|
/// A raw value of `selector`, `value` or `params`. PostCSS uses `raw` when
/// stringifying as long as the node's current value equals `value`.
#derive(Eq, Debug)
pub(all) struct RawValue {
  value : String
  raw : String
}

///|
/// Raw formatting information (PostCSS `node.raws`).
#derive(Eq, Debug)
pub(all) struct Raws {
  /// Whitespace (and comments for decls) before the node.
  mut before : String?
  /// Whitespace after the last child of a container.
  mut after : String?
  /// Text between selector/params and `{`, between prop and value (incl. `:`),
  /// or after params of a statement at-rule.
  mut between : String?
  /// Whether the last declaration of a container has a semicolon.
  mut semicolon : Bool?
  /// Text between the at-rule name and its params.
  mut after_name : String?
  /// Whitespace at the start of a comment.
  mut left : String?
  /// Whitespace at the end of a comment.
  mut right : String?
  /// Raw text of the `!important` part of a declaration.
  mut important : String?
  /// Semicolon (and preceding whitespace) after a rule: `a{};`.
  mut own_semicolon : String?
  /// Indent of the root (only for Root).
  mut indent : String?
  /// Raw selector.
  mut selector : RawValue?
  /// Raw declaration value.
  mut value : RawValue?
  /// Raw at-rule params.
  mut params : RawValue?
}

///|
/// Create empty raws.
pub fn Raws::new() -> Raws {
  {
    before: None,
    after: None,
    between: None,
    semicolon: None,
    after_name: None,
    left: None,
    right: None,
    important: None,
    own_semicolon: None,
    indent: None,
    selector: None,
    value: None,
    params: None,
  }
}

///|
/// Copy raws.
pub fn Raws::copy(self : Raws) -> Raws {
  {
    before: self.before,
    after: self.after,
    between: self.between,
    semicolon: self.semicolon,
    after_name: self.after_name,
    left: self.left,
    right: self.right,
    important: self.important,
    own_semicolon: self.own_semicolon,
    indent: self.indent,
    selector: self.selector,
    value: self.value,
    params: self.params,
  }
}

///|
/// A CSS node. Fields that do not apply to the node kind are empty strings.
pub(all) struct Node {
  kind : NodeKind
  /// Rule selector.
  mut selector : String
  /// At-rule name (without `@`).
  mut name : String
  /// At-rule params.
  mut params : String
  /// Declaration property.
  mut prop : String
  /// Declaration value.
  mut value : String
  /// Declaration `!important` flag.
  mut important : Bool
  /// Comment text.
  mut text : String
  /// Children (Root, Rule, and AtRule with a block). `None` for statement
  /// at-rules, declarations and comments.
  mut nodes : Array[Node]?
  /// Parent node.
  mut parent : Node?
  /// Raw formatting.
  mut raws : Raws
  priv indexes : Map[Int32, Int32]
}

///|
let iterator_id : Ref[Int32] = { val: 0, }

///|
fn Node::make(kind : NodeKind) -> Node {
  {
    kind,
    selector: "",
    name: "",
    params: "",
    prop: "",
    value: "",
    important: false,
    text: "",
    nodes: None,
    parent: None,
    raws: Raws::new(),
    indexes: Map([]),
  }
}

///|
/// Create an empty root (`postcss.root()`).
pub fn Node::root() -> Node {
  let n = Node::make(Root)
  n.nodes = Some([])
  n
}

///|
/// Create a rule (`postcss.rule({ selector, nodes })`). Given nodes are
/// cloned and appended, like PostCSS does.
pub fn Node::rule(selector~ : String = "", nodes~ : Array[Node] = []) -> Node {
  let n = Node::make(Rule)
  n.selector = selector
  n.nodes = Some([])
  for c in nodes {
    n.append_node(c.clone())
  }
  n
}

///|
/// Create a rule from a list of selectors (`postcss.rule({ selectors, nodes })`).
pub fn Node::rule_with_selectors(
  selectors : Array[String],
  nodes~ : Array[Node] = [],
) -> Node {
  let n = Node::rule(nodes~)
  n.set_selectors(selectors)
  n
}

///|
/// Create an at-rule (`postcss.atRule({ name, params, nodes })`). Without
/// `nodes`, the at-rule is a statement (e.g. `@import "x";`). Given nodes are
/// cloned and appended.
pub fn Node::at_rule(
  name~ : String,
  params~ : String = "",
  nodes? : Array[Node],
) -> Node {
  let n = Node::make(AtRule)
  n.name = name
  n.params = params
  if nodes is Some(nodes) {
    n.nodes = Some([])
    for c in nodes {
      n.append_node(c.clone())
    }
  }
  n
}

///|
/// Create a declaration (`postcss.decl({ prop, value, important })`).
pub fn Node::decl(
  prop~ : String,
  value~ : String,
  important~ : Bool = false,
) -> Node {
  let n = Node::make(Decl)
  n.prop = prop
  n.value = value
  n.important = important
  n
}

///|
/// Create a comment (`postcss.comment({ text })`).
pub fn Node::comment(text : String) -> Node {
  let n = Node::make(Comment)
  n.text = text
  n
}

///|
/// Whether the two values are the same node (identity).
pub fn Node::same(self : Node, other : Node) -> Bool {
  physical_equal(self, other)
}

///|
fn clone_node(node : Node, parent : Node?) -> Node {
  let c = Node::make(node.kind)
  c.selector = node.selector
  c.name = node.name
  c.params = node.params
  c.prop = node.prop
  c.value = node.value
  c.important = node.important
  c.text = node.text
  c.raws = node.raws.copy()
  c.parent = parent
  if node.nodes is Some(children) {
    c.nodes = Some(children.map(ch => clone_node(ch, Some(c))))
  }
  c
}

///|
/// Deep clone the node (`node.clone(overrides)`). The clone has no parent.
/// Overrides replace the corresponding fields of the clone. Passing `raws`
/// replaces the raws object entirely (like PostCSS).
pub fn Node::clone(
  self : Node,
  selector? : String,
  name? : String,
  params? : String,
  prop? : String,
  value? : String,
  important? : Bool,
  text? : String,
  raws? : Raws,
  nodes? : Array[Node],
) -> Node {
  let c = clone_node(self, None)
  if selector is Some(v) {
    c.selector = v
  }
  if name is Some(v) {
    c.name = v
  }
  if params is Some(v) {
    c.params = v
  }
  if prop is Some(v) {
    c.prop = v
  }
  if value is Some(v) {
    c.value = v
  }
  if important is Some(v) {
    c.important = v
  }
  if text is Some(v) {
    c.text = v
  }
  if raws is Some(v) {
    c.raws = v
  }
  if nodes is Some(v) {
    for n in v {
      n.parent = Some(c)
    }
    c.nodes = Some(v)
  }
  c
}

///|
/// Clone the node and insert the clone before it. Returns the clone.
pub fn Node::clone_before(self : Node) -> Node {
  let c = self.clone()
  if self.parent is Some(p) {
    p.insert_before_node(self, c)
  }
  c
}

///|
/// Clone the node and insert the clone after it. Returns the clone.
pub fn Node::clone_after(self : Node) -> Node {
  let c = self.clone()
  if self.parent is Some(p) {
    p.insert_after_node(self, c)
  }
  c
}

///|
/// Children of the node (empty array when the node has no children).
pub fn Node::children(self : Node) -> Array[Node] {
  match self.nodes {
    Some(ns) => ns
    None => []
  }
}

///|
/// The first child.
pub fn Node::first(self : Node) -> Node? {
  match self.nodes {
    Some(ns) if ns.length() > 0 => Some(ns[0])
    _ => None
  }
}

///|
/// The last child.
pub fn Node::last(self : Node) -> Node? {
  match self.nodes {
    Some(ns) if ns.length() > 0 => Some(ns[ns.length() - 1])
    _ => None
  }
}

///|
/// The index of the child, or -1 when not found.
pub fn Node::index_of(self : Node, child : Node) -> Int32 {
  match self.nodes {
    Some(ns) =>
      for i, n in ns {
        if physical_equal(n, child) {
          return i
        }
      } nobreak {
        -1
      }
    None => -1
  }
}

///|
/// The next sibling.
pub fn Node::next(self : Node) -> Node? {
  guard self.parent is Some(p) else { return None }
  let i = p.index_of(self)
  let ns = p.children()
  if i >= 0 && i + 1 < ns.length() {
    Some(ns[i + 1])
  } else {
    None
  }
}

///|
/// The previous sibling.
pub fn Node::prev(self : Node) -> Node? {
  guard self.parent is Some(p) else { return None }
  let i = p.index_of(self)
  if i > 0 {
    Some(p.children()[i - 1])
  } else {
    None
  }
}

///|
/// The topmost ancestor (PostCSS `node.root()`).
pub fn Node::top(self : Node) -> Node {
  let mut r = self
  while r.parent is Some(p) {
    r = p
  }
  r
}

// ---------------------------------------------------------------------------
// Child insertion / removal (Container)

///|
fn Node::remove_child_impl(
  self : Node,
  child : Node,
  skip_root_fix : Bool,
) -> Unit {
  let index = self.index_of(child)
  if index < 0 {
    return
  }
  let ns = self.nodes.unwrap()
  if self.kind == Root && !skip_root_fix && index == 0 && ns.length() > 1 {
    ns[1].raws.before = ns[0].raws.before
  }
  ns[index].parent = None
  ns.remove(index) |> ignore
  for id, i in self.indexes {
    if i >= index {
      self.indexes[id] = i - 1
    }
  }
}

///|
/// Remove a child.
pub fn Node::remove_child(self : Node, child : Node) -> Unit {
  self.remove_child_impl(child, false)
}

///|
/// Remove all children.
pub fn Node::remove_all(self : Node) -> Unit {
  if self.nodes is Some(ns) {
    for n in ns {
      n.parent = None
    }
    self.nodes = Some([])
  }
}

///|
priv enum Insertion {
  Nodes(Array[Node])
  Single(Node)
  Css(String)
}

///|
fn strip_non_space(s : String) -> String {
  let sb = StringBuilder()
  for c in s {
    if is_js_space(c.to_int()) {
      sb.write_char(c)
    }
  }
  sb.to_string()
}

///|
/// JavaScript `\s`.
fn is_js_space(c : Int32) -> Bool {
  match c {
    0x20
    | 0x09
    | 0x0A
    | 0x0B
    | 0x0C
    | 0x0D
    | 0xA0
    | 0x1680
    | 0x2028
    | 0x2029
    | 0x202F
    | 0x205F
    | 0x3000
    | 0xFEFF => true
    _ => c >= 0x2000 && c <= 0x200A
  }
}

///|
/// PostCSS `Container#normalize`.
fn Node::normalize(
  self : Node,
  add : Insertion,
  sample : Node?,
  prepend : Bool,
) -> Array[Node] raise CssSyntaxError {
  let nodes : Array[Node] = match add {
    Css(css) => parse(css).children().copy()
    Nodes(arr) => {
      let arr = arr.copy()
      for n in arr {
        if n.parent is Some(p) {
          p.remove_child_impl(n, true)
        }
      }
      arr
    }
    Single(n) if n.kind == Root => {
      let arr = n.children().copy()
      for c in arr {
        if c.parent is Some(p) {
          p.remove_child_impl(c, true)
        }
      }
      arr
    }
    Single(n) => [n]
  }
  let use_sample = self.kind != Root
  for n in nodes {
    if n.parent is Some(p) {
      p.remove_child_impl(n, false)
    }
    if n.raws.before is None && use_sample {
      if sample is Some(s) && s.raws.before is Some(b) {
        n.raws.before = Some(strip_non_space(b))
      }
    }
    n.parent = Some(self)
  }
  if self.kind == Root && sample is Some(s) {
    let ns = self.children()
    if prepend {
      if ns.length() > 1 {
        s.raws.before = ns[1].raws.before
      } else {
        s.raws.before = None
      }
    } else if !(self.first() is Some(f) && physical_equal(f, s)) {
      for n in nodes {
        n.raws.before = s.raws.before
      }
    }
  }
  nodes
}

///|
fn Node::ensure_nodes(self : Node) -> Array[Node] {
  match self.nodes {
    Some(ns) => ns
    None => {
      let ns = []
      self.nodes = Some(ns)
      ns
    }
  }
}

///|
fn Node::append_impl(self : Node, add : Insertion) -> Unit raise CssSyntaxError {
  let _ = self.ensure_nodes()
  let nodes = self.normalize(add, self.last(), false)
  let ns = self.ensure_nodes()
  for n in nodes {
    ns.push(n)
  }
}

///|
fn Node::prepend_impl(
  self : Node,
  add : Insertion,
) -> Unit raise CssSyntaxError {
  let _ = self.ensure_nodes()
  let nodes = self.normalize(add, self.first(), true)
  let ns = self.ensure_nodes()
  for i = nodes.length() - 1; i >= 0; i = i - 1 {
    ns.insert(0, nodes[i])
  }
  for id, i in self.indexes {
    self.indexes[id] = i + nodes.length()
  }
}

///|
fn Node::insert_before_impl(
  self : Node,
  exist : Node,
  add : Insertion,
) -> Unit raise CssSyntaxError {
  let exist_index = self.index_of(exist)
  let sample = if exist_index >= 0 {
    Some(self.children()[exist_index])
  } else {
    None
  }
  let nodes = self.normalize(add, sample, exist_index == 0)
  let exist_index = self.index_of(exist)
  let ns = self.ensure_nodes()
  let at = if exist_index < 0 { 0 } else { exist_index }
  for i = nodes.length() - 1; i >= 0; i = i - 1 {
    ns.insert(at, nodes[i])
  }
  for id, i in self.indexes {
    if exist_index <= i {
      self.indexes[id] = i + nodes.length()
    }
  }
}

///|
fn Node::insert_after_impl(
  self : Node,
  exist : Node,
  add : Insertion,
) -> Unit raise CssSyntaxError {
  let exist_index = self.index_of(exist)
  let sample = if exist_index >= 0 {
    Some(self.children()[exist_index])
  } else {
    None
  }
  let nodes = self.normalize(add, sample, false)
  let exist_index = self.index_of(exist)
  let ns = self.ensure_nodes()
  for i = nodes.length() - 1; i >= 0; i = i - 1 {
    ns.insert(exist_index + 1, nodes[i])
  }
  for id, i in self.indexes {
    if exist_index < i {
      self.indexes[id] = i + nodes.length()
    }
  }
}

///|
fn no_raise(f : () -> Unit raise CssSyntaxError) -> Unit {
  f() catch {
    _ => ()
  }
}

///|
/// Append nodes (moved from their current parents).
pub fn Node::append(self : Node, nodes : Array[Node]) -> Unit {
  no_raise(() => self.append_impl(Nodes(nodes)))
}

///|
/// Append a single node. A Root node inserts its children.
pub fn Node::append_node(self : Node, node : Node) -> Unit {
  no_raise(() => self.append_impl(Single(node)))
}

///|
/// Parse the CSS and append the resulting nodes.
pub fn Node::append_str(self : Node, css : String) -> Unit raise CssSyntaxError {
  self.append_impl(Css(css))
}

///|
/// Prepend nodes.
pub fn Node::prepend(self : Node, nodes : Array[Node]) -> Unit {
  no_raise(() => self.prepend_impl(Nodes(nodes)))
}

///|
/// Prepend a single node. A Root node inserts its children.
pub fn Node::prepend_node(self : Node, node : Node) -> Unit {
  no_raise(() => self.prepend_impl(Single(node)))
}

///|
/// Parse the CSS and prepend the resulting nodes.
pub fn Node::prepend_str(
  self : Node,
  css : String,
) -> Unit raise CssSyntaxError {
  self.prepend_impl(Css(css))
}

///|
/// Insert nodes before the existing child.
pub fn Node::insert_before(
  self : Node,
  exist : Node,
  nodes : Array[Node],
) -> Unit {
  no_raise(() => self.insert_before_impl(exist, Nodes(nodes)))
}

///|
/// Insert a node before the existing child.
pub fn Node::insert_before_node(self : Node, exist : Node, node : Node) -> Unit {
  no_raise(() => self.insert_before_impl(exist, Single(node)))
}

///|
/// Parse the CSS and insert the nodes before the existing child.
pub fn Node::insert_before_str(
  self : Node,
  exist : Node,
  css : String,
) -> Unit raise CssSyntaxError {
  self.insert_before_impl(exist, Css(css))
}

///|
/// Insert nodes after the existing child.
pub fn Node::insert_after(
  self : Node,
  exist : Node,
  nodes : Array[Node],
) -> Unit {
  no_raise(() => self.insert_after_impl(exist, Nodes(nodes)))
}

///|
/// Insert a node after the existing child.
pub fn Node::insert_after_node(self : Node, exist : Node, node : Node) -> Unit {
  no_raise(() => self.insert_after_impl(exist, Single(node)))
}

///|
/// Parse the CSS and insert the nodes after the existing child.
pub fn Node::insert_after_str(
  self : Node,
  exist : Node,
  css : String,
) -> Unit raise CssSyntaxError {
  self.insert_after_impl(exist, Css(css))
}

///|
/// Insert nodes before this node (no-op without parent).
pub fn Node::before(self : Node, nodes : Array[Node]) -> Unit {
  if self.parent is Some(p) {
    p.insert_before(self, nodes)
  }
}

///|
/// Insert a node before this node.
pub fn Node::before_node(self : Node, node : Node) -> Unit {
  if self.parent is Some(p) {
    p.insert_before_node(self, node)
  }
}

///|
/// Parse the CSS and insert the nodes before this node.
pub fn Node::before_str(self : Node, css : String) -> Unit raise CssSyntaxError {
  if self.parent is Some(p) {
    p.insert_before_str(self, css)
  }
}

///|
/// Insert nodes after this node.
pub fn Node::after(self : Node, nodes : Array[Node]) -> Unit {
  if self.parent is Some(p) {
    p.insert_after(self, nodes)
  }
}

///|
/// Insert a node after this node.
pub fn Node::after_node(self : Node, node : Node) -> Unit {
  if self.parent is Some(p) {
    p.insert_after_node(self, node)
  }
}

///|
/// Parse the CSS and insert the nodes after this node.
pub fn Node::after_str(self : Node, css : String) -> Unit raise CssSyntaxError {
  if self.parent is Some(p) {
    p.insert_after_str(self, css)
  }
}

///|
/// Remove the node from its parent.
pub fn Node::remove(self : Node) -> Unit {
  if self.parent is Some(p) {
    p.remove_child(self)
  }
  self.parent = None
}

///|
/// Replace the node with the given nodes (`node.replaceWith(...nodes)`).
pub fn Node::replace_with(self : Node, nodes : Array[Node]) -> Unit {
  guard self.parent is Some(p) else { return }
  let mut bookmark = self
  let mut found_self = false
  for n in nodes {
    if physical_equal(n, self) {
      found_self = true
    } else if found_self {
      p.insert_after_node(bookmark, n)
      bookmark = n
    } else {
      p.insert_before_node(bookmark, n)
    }
  }
  if !found_self {
    self.remove()
  }
}

///|
/// Replace the node with nodes parsed from the CSS.
pub fn Node::replace_with_str(
  self : Node,
  css : String,
) -> Unit raise CssSyntaxError {
  guard self.parent is Some(p) else { return }
  p.insert_before_str(self, css)
  self.remove()
}

// ---------------------------------------------------------------------------
// Iteration

///|
/// Iterate direct children until `f` returns false. Safe against mutation of
/// the children during iteration. Returns false if stopped.
pub fn Node::each_until(
  self : Node,
  f : (Node, Int32) -> Bool raise?,
) -> Bool raise? {
  if self.nodes is None {
    return true
  }
  iterator_id.val += 1
  let id = iterator_id.val
  self.indexes[id] = 0
  let mut result = true
  while true {
    let index = self.indexes.get(id).unwrap_or(0)
    let ns = self.children()
    if index >= ns.length() {
      break
    }
    if !f(ns[index], index) {
      result = false
      break
    }
    self.indexes[id] = self.indexes.get(id).unwrap_or(0) + 1
  }
  self.indexes.remove(id)
  result
}

///|
/// Iterate direct children (`container.each`).
pub fn Node::each(self : Node, f : (Node) -> Unit raise?) -> Unit raise? {
  let _ = self.each_until((n, _) => {
    f(n)
    true
  })
}

///|
/// Walk descendants depth-first until `f` returns false.
pub fn Node::walk_until(self : Node, f : (Node) -> Bool raise?) -> Bool raise? {
  self.each_until((child, _) => {
    let mut result = f(child)
    if result && child.nodes is Some(_) {
      result = child.walk_until(f)
    }
    result
  })
}

///|
/// Walk all descendants (`container.walk`).
pub fn Node::walk(self : Node, f : (Node) -> Unit raise?) -> Unit raise? {
  let _ = self.walk_until(n => {
    f(n)
    true
  })
}

///|
/// Walk all descendant rules.
pub fn Node::walk_rules(self : Node, f : (Node) -> Unit raise?) -> Unit raise? {
  self.walk(n => if n.kind == Rule { f(n) })
}

///|
/// Walk descendant rules whose selector satisfies the predicate.
pub fn Node::walk_rules_by(
  self : Node,
  pred : (String) -> Bool,
  f : (Node) -> Unit raise?,
) -> Unit raise? {
  self.walk(n => if n.kind == Rule && pred(n.selector) { f(n) })
}

///|
/// Walk all descendant declarations.
pub fn Node::walk_decls(self : Node, f : (Node) -> Unit raise?) -> Unit raise? {
  self.walk(n => if n.kind == Decl { f(n) })
}

///|
/// Walk descendant declarations with the given property.
pub fn Node::walk_decls_prop(
  self : Node,
  prop : String,
  f : (Node) -> Unit raise?,
) -> Unit raise? {
  self.walk(n => if n.kind == Decl && n.prop == prop { f(n) })
}

///|
/// Walk descendant declarations whose property satisfies the predicate.
pub fn Node::walk_decls_by(
  self : Node,
  pred : (String) -> Bool,
  f : (Node) -> Unit raise?,
) -> Unit raise? {
  self.walk(n => if n.kind == Decl && pred(n.prop) { f(n) })
}

///|
/// Walk all descendant at-rules.
pub fn Node::walk_at_rules(
  self : Node,
  f : (Node) -> Unit raise?,
) -> Unit raise? {
  self.walk(n => if n.kind == AtRule { f(n) })
}

///|
/// Walk descendant at-rules with the given name.
pub fn Node::walk_at_rules_name(
  self : Node,
  name : String,
  f : (Node) -> Unit raise?,
) -> Unit raise? {
  self.walk(n => if n.kind == AtRule && n.name == name { f(n) })
}

///|
/// Walk all descendant comments.
pub fn Node::walk_comments(
  self : Node,
  f : (Node) -> Unit raise?,
) -> Unit raise? {
  self.walk(n => if n.kind == Comment { f(n) })
}

// ---------------------------------------------------------------------------
// Selectors

///|
/// Split the rule selector into selectors (PostCSS `rule.selectors`,
/// i.e. `list.comma(selector)`).
pub fn Node::selectors(self : Node) -> Array[String] {
  list_comma(self.selector)
}

///|
/// Set selectors (PostCSS `rule.selectors = values`). The separator is the
/// first `,\s*` of the current selector, or `,` + raw between.
pub fn Node::set_selectors(self : Node, values : Array[String]) -> Unit {
  let sep = match first_comma_sep(self.selector) {
    Some(s) => s
    None => "," + self.raw("between", detect="beforeOpen")
  }
  self.selector = values.join(sep)
}

///|
fn first_comma_sep(s : String) -> String? {
  guard s.find(",") is Some(i) else { return None }
  let mut j = i + 1
  while j < s.length() && is_js_space(s.at(j).to_int()) {
    j += 1
  }
  Some(s.unsafe_substring(start=i, end=j))
}

///|
/// Split a string by separators at the top level (PostCSS `list.split`).
pub fn list_split(
  s : String,
  separators : Array[Char],
  last : Bool,
) -> Array[String] {
  let array = []
  let current = StringBuilder()
  let mut func = 0
  let mut in_quote = false
  let mut prev_quote = ' '
  let mut escape = false
  for letter in s {
    let mut split = false
    if escape {
      escape = false
    } else if letter == '\\' {
      escape = true
    } else if in_quote {
      if letter == prev_quote {
        in_quote = false
      }
    } else if letter == '"' || letter == '\'' {
      in_quote = true
      prev_quote = letter
    } else if letter == '(' {
      func += 1
    } else if letter == ')' {
      if func > 0 {
        func -= 1
      }
    } else if func == 0 && separators.contains(letter) {
      split = true
    }
    if split {
      let cur = current.to_string()
      if cur != "" {
        array.push(js_trim(cur))
      }
      current.reset()
    } else {
      current.write_char(letter)
    }
  }
  let cur = current.to_string()
  if last || cur != "" {
    array.push(js_trim(cur))
  }
  array
}

///|
/// PostCSS `list.comma`.
pub fn list_comma(s : String) -> Array[String] {
  list_split(s, [','], true)
}

///|
/// PostCSS `list.space`.
pub fn list_space(s : String) -> Array[String] {
  list_split(s, [' ', '\n', '\t'], false)
}

///|
/// JavaScript `String#trim`.
pub fn js_trim(s : String) -> String {
  let mut a = 0
  let mut b = s.length()
  while a < b && (is_js_space(s.at(a).to_int()) || s.at(a).to_int() == 0xFEFF) {
    a += 1
  }
  while b > a && is_js_space(s.at(b - 1).to_int()) {
    b -= 1
  }
  s.unsafe_substring(start=a, end=b)
}
