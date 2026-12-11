///|
test "postcss container tests: strings" {
  let root = @css.Node::root()
  root.append_str("a{}b{}")
  root.first().unwrap().append_str("color:black")
  inspect(root, content="a{color:black}b{}")
  let css = @css.parse("a {}")
  css.prepend_str("b {}")
  inspect(css, content="b {}\na {}")
}

///|
test "postcss container tests: insertBefore newlines" {
  let check = (input : String, index : Int32) => {
    let root = @css.parse(input)
    let target = root.children()[index]
    root.insert_before_str(target, "b {}")
    let target = root.children()[index]
    root.insert_before_str(target, "c {}")
    root.to_string()
  }
  inspect(check("a {}", 0), content="c {}\nb {}\na {}")
  inspect(check("other {}a {}", 0), content="c {}b {}other {}a {}")
  inspect(check("other {}\na {}", 1), content="other {}\nc {}\nb {}\na {}")
  inspect(check("other {}a {}", 1), content="other {}c {}b {}a {}")
}

///|
test "postcss container tests: arrays and roots" {
  let a = @css.parse("a{ color: red; z-index: 1 }").first().unwrap()
  let b = @css.parse("b{ width: 1; height: 2 }").first().unwrap()
  a.insert_before(a.children()[1], b.children())
  inspect(a, content="a{ color: red; width: 1; height: 2; z-index: 1 }")
  inspect(b, content="b{ }")
  let a = @css.parse("a{ color: red; z-index: 1 }").first().unwrap()
  let b = @css.parse("b{ width: 1; height: 2 }").first().unwrap()
  a.insert_after(a.children()[0], b.children())
  inspect(a, content="a{ color: red; width: 1; height: 2; z-index: 1 }")
  let a = @css.parse("a{ z-index: 1 }").first().unwrap()
  let b = @css.parse("b{ width: 1px; height: 2px }").first().unwrap()
  a.append(b.children())
  inspect(a, content="a{ z-index: 1; width: 1px; height: 2px }")
  let a = @css.parse("a{ z-index: 1 }").first().unwrap()
  let b = @css.parse("b{ width: 1px; height: 2px }").first().unwrap()
  a.prepend(b.children())
  inspect(a, content="a{ width: 1px; height: 2px; z-index: 1 }")
  let css = @css.parse("a {}")
  css.append_node(@css.parse("b {}"))
  inspect(css, content="a {}b {}")
  let css = @css.parse("a {}")
  css.prepend_node(@css.parse("b {}"))
  inspect(css, content="b {}\na {}")
}

///|
test "postcss container tests: pre-existing nodes" {
  let make = () => {
    let rule = @css.parse("a{ align-items: start; color: red; z-index: 1 }")
      .first()
      .unwrap()
    let ns = rule.children()
    (rule, ns[0], ns[2])
  }
  let (rule, a, c) = make()
  c.before_node(a)
  inspect(rule, content="a{ color: red; align-items: start; z-index: 1 }")
  let (rule, a, c) = make()
  a.before_node(c)
  inspect(rule, content="a{ z-index: 1; align-items: start; color: red }")
  let (rule, a, c) = make()
  c.after_node(a)
  inspect(rule, content="a{ color: red; z-index: 1; align-items: start }")
  let (rule, a, c) = make()
  a.after_node(c)
  inspect(rule, content="a{ align-items: start; z-index: 1; color: red }")
}

///|
test "after string at root" {
  let root = @css.parse("@b; @c; @a;")
  let b = root.first().unwrap()
  b.after_str("@d;")
  inspect(root, content="@b;@d; @c; @a;")
}

///|
test "raw inference for new nodes" {
  // empty root
  let root = @css.Node::root()
  let rule = @css.Node::rule(selector="a", nodes=[
    @css.Node::decl(prop="color", value="red"),
    @css.Node::decl(prop="top", value="0", important=true),
  ])
  root.append_node(rule)
  root.append_node(@css.Node::at_rule(name="import", params="\"x.css\""))
  root.append_node(@css.Node::comment("hi"))
  inspect(
    root,
    content=(
      #|a {
      #|    color: red;
      #|    top: 0 !important
      #|}
      #|@import "x.css"
      #|/* hi */
    ),
  )
  // inferred from the existing style
  let root = @css.parse("a {\n  color: red;\n}\n")
  let rule = root.first().unwrap()
  rule.append_node(@css.Node::decl(prop="top", value="0"))
  root.append_node(
    @css.Node::rule(selector="b", nodes=[@css.Node::decl(prop="x", value="y")]),
  )
  root.append_node(
    @css.Node::at_rule(name="media", params="print", nodes=[
      @css.Node::rule(selector="c", nodes=[@css.Node::decl(prop="x", value="y")]),
    ]),
  )
  inspect(
    root,
    content=(
      #|a {
      #|  color: red;
      #|  top: 0;
      #|}
      #|b {
      #|  x: y;
      #|}
      #|@media print {
      #|  c {
      #|    x: y;
      #|  }
      #|}
      #|
    ),
  )
  // compact style
  let root = @css.parse("a{color:red}")
  root.append_node(
    @css.Node::rule(selector="b", nodes=[
      @css.Node::decl(prop="x", value="y"),
      @css.Node::decl(prop="z", value="w"),
    ]),
  )
  inspect(
    root,
    content=(
      #|a{color:red}
      #|b{x:y;z:w}
    ),
  )
}

///|
test "detached node to_string" {
  let rule = @css.Node::rule(selector="a", nodes=[
    @css.Node::decl(prop="color", value="red"),
  ])
  inspect(rule, content="a {\n    color: red\n}")
  inspect(@css.Node::decl(prop="color", value="red"), content="color: red")
  inspect(
    @css.Node::at_rule(name="media", params="print", nodes=[]),
    content="@media print {}",
  )
  inspect(
    @css.Node::at_rule(name="charset", params="\"utf-8\""),
    content="@charset \"utf-8\"",
  )
}

///|
test "selectors" {
  let rule = @css.parse("a, b > c,\n  d[x=\",\"]:is(e, f) {}").first().unwrap()
  debug_inspect(
    rule.selectors(),
    content=(
      #|["a", "b > c", "d[x=\",\"]:is(e, f)"]
    ),
  )
  rule.set_selectors(["x", "y"])
  inspect(rule.selector, content="x, y")
  let rule = @css.parse("a,\n  b {}").first().unwrap()
  rule.set_selectors(rule.selectors().map(s => "section " + s))
  inspect(rule, content="section a,\n  section b {}")
  let rule = @css.parse("a {}").first().unwrap()
  rule.set_selectors(["x", "y"])
  inspect(rule.selector, content="x, y")
  let rule = @css.parse("a\n{}").first().unwrap()
  rule.set_selectors(["x", "y"])
  inspect(rule.selector, content="x,\ny")
  let rule = @css.Node::rule_with_selectors(["h1", "h2"])
  inspect(rule.selector, content="h1, h2")
  debug_inspect(
    @css.list_comma("a, b(c, d), 'e,f'"),
    content=(
      #|["a", "b(c, d)", "'e,f'"]
    ),
  )
  debug_inspect(
    @css.list_space(" a  b(c d) "),
    content=(
      #|["a", "b(c d)"]
    ),
  )
}

///|
test "walkers are safe with mutation" {
  let root = @css.parse("a{x:1} b{x:2} c{x:3} d{x:4}")
  let seen = []
  root.walk_rules(rule => {
    seen.push(rule.selector)
    if rule.selector == "b" {
      // insert before current and remove next
      rule.before_str("z{}")
      rule.next().unwrap().remove()
    }
  })
  debug_inspect(
    seen,
    content=(
      #|["a", "b", "d"]
    ),
  )
  inspect(root, content="a{x:1} z{} b{x:2} d{x:4}")
  // replace current node
  let root = @css.parse(
    "a { content: 'x'; color: red; content: attr(data-marpit-pagination) }",
  )
  root.walk_decls_prop("content", decl => {
    if !decl.value.contains("attr(data-marpit-pagination)") {
      decl.replace_with_str("\{decl.raw("before")}/* \{decl}; */")
    }
  })
  inspect(
    root,
    content="a { /* content: 'x'; */ color: red; content: attr(data-marpit-pagination) }",
  )
  // remove all while walking
  let root = @css.parse("a{} b{} c{}")
  let seen = []
  root.each(n => {
    seen.push(n.selector)
    n.remove()
  })
  debug_inspect(
    seen,
    content=(
      #|["a", "b", "c"]
    ),
  )
  inspect(root, content="")
  // walk order
  let root = @css.parse("@media x { a { b: c } /* d */ } e { f: g }")
  let kinds = []
  root.walk(n => kinds.push("\{n.kind}"))
  inspect(
    kinds.join(","),
    content=(
      #|atrule,rule,decl,comment,rule,decl
    ),
  )
}

///|
test "clone" {
  let root = @css.parse("@import 'a';\n@import 'b';\na { color: red }")
  let imports = []
  root.walk_at_rules_name("import", r => {
    r.remove()
    imports.push(r)
  })
  let first = root.first().unwrap()
  for i, r in imports {
    let r = if i == 0 { r.clone(raws=@css.Raws::new()) } else { r }
    first.before_node(r)
  }
  inspect(root, content="@import 'a';\n@import 'b';\na { color: red }")
  let decl = @css.parse("a { font-size: 10px }")
    .first()
    .unwrap()
    .first()
    .unwrap()
  let c = decl.clone(prop="--marpit-root-font-size")
  inspect(c, content="--marpit-root-font-size: 10px")
  inspect(c.parent is None, content="true")
}

///|
test "replace_with root" {
  let root = @css.parse("@import 'x';\na { b: c }")
  let imported = @css.parse("x { y: z }\nw {}")
  root.first().unwrap().replace_with([imported])
  inspect(root, content="x { y: z }\nw {}\na { b: c }")
}

///|
test "marpit plugin patterns" {
  // advanced background / after plugin: css.last.after(multiple rules)
  let root = @css.parse("a{}\nb{}")
  root.last().unwrap().after_str("c{}\n\nd{}")
  inspect(root, content="a{}\nb{}\nc{}\nd{}")
  let root = @css.parse("a{}")
  root.last().unwrap().after_str("c{}\n\nd{}")
  inspect(root, content="a{}c{}d{}")
  // printable: css.first.before(...)
  let root = @css.parse("section.theme { background: #fff; }")
  root.first().unwrap().before_str("@page {\n  margin: 0;\n}")
  inspect(
    root,
    content=(
      #|@page {
      #|  margin: 0;
      #|}
      #|section.theme { background: #fff; }
    ),
  )
  // root font size: insertAfter a newly created rule
  let root = @css.parse("section {\n  font-size: 20px;\n}\nh1 { color: red; }")
  root.walk_rules(rule => {
    let inject = @css.Node::rule_with_selectors(
      rule.selectors().map(s => s + ".x"),
    )
    rule.walk_decls_prop("font-size", decl => {
      inject.append_node(decl.clone(prop="--marpit-root-font-size"))
    })
    if inject.children().length() > 0 {
      rule.parent.unwrap().insert_after_node(rule, inject)
    }
  })
  inspect(
    root,
    content=(
      #|section {
      #|  font-size: 20px;
      #|}
      #|section.x {
      #|  --marpit-root-font-size: 20px;
      #|}
      #|h1 { color: red; }
    ),
  )
  // inline style: parsing `prop:value` rejects injected rules
  inspect(
    parse_error("color:red;} a{"),
    content=(
      #|<css input>:1:11: Unexpected }
    ),
  )
  inspect(
    parse_error("color:red; x"),
    content=(
      #|<css input>:1:12: Unknown word x
    ),
  )
}
