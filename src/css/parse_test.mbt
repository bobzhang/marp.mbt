///|
fn roundtrip(css : String) -> Unit raise {
  let root = @css.parse(css)
  let out = root.to_string()
  if out != css {
    fail("roundtrip mismatch:\n  input:  \{repr(css)}\n  output: \{repr(out)}")
  }
}

///|
fn dump(node : @css.Node, depth~ : Int32 = 0) -> String {
  let sb = StringBuilder()
  let indent = "  ".repeat(depth)
  for n in node.children() {
    match n.kind {
      Rule => sb.write_string("\{indent}rule \{repr(n.selector)}\n")
      AtRule =>
        sb.write_string(
          "\{indent}atrule \{repr(n.name)} \{repr(n.params)}\{if n.nodes is None { " (statement)" } else { "" }}\n",
        )
      Decl =>
        sb.write_string(
          "\{indent}decl \{repr(n.prop)} \{repr(n.value)}\{if n.important { " !important" } else { "" }}\n",
        )
      Comment => sb.write_string("\{indent}comment \{repr(n.text)}\n")
      Root => ()
    }
    sb.write_string(dump(n, depth=depth + 1))
  }
  sb.to_string()
}

///|
fn parse_error(css : String) -> String {
  try {
    let _ = @css.parse(css)
    "no error"
  } catch {
    e => e.message()
  }
}

///|
test "roundtrip" {
  let cases = [
    "", " ", "a{}", "a {}", "a { color: red }", "a { color: red; }", "a{color:red;background:blue}",
    "\n\na {\n  color: red;\n}\n\n/* comment */\nb { }\n", "@import \"foo.css\";",
    "@import url(foo.css) screen;\n@charset \"utf-8\";", "@media screen and (min-width: 768px) {\n  a { color: red; }\n}\n",
    "a { color: red !important; }", "a { color: red ! important; }", "a { color: red!important }",
    "a { color : red ; }", "a { --x: {a;b}; --y: 1 ; }", "a { background: url(data:image/png;base64,abc==) }",
    "a { content: \"a;b}\\\"c\" }", "a { content: 'x' } ;", "a { b { color: red } c: d; & .e { f: g } }",
    "a /* x */ { /* y */ color /* z */ : /* w */ red /* v */ ; }", "@font-face{font-family:x}",
    "@media print { @page { margin: 0 } }", "a{;color:red;;}", "@layer a, b;", "a{}\n;",
    "a { _color: red; *zoom: 1 }", "@supports (display: grid) and (not (display: inline-grid)) { a { b: c } }",
    "a:not([href^='http']) {}", "a { margin: 0 auto  }\n", "a { filter: progid:DXImageTransform.Microsoft.Alpha(opacity=50) }",
    "@media screen{a{color:red}}", "a\\:b { c: d }", ".\\31 23 { color: red }", "a{color:red}/* end */",
    "@media x { }", "a { width: calc(100% - (2 * 10px)) }", "a { grid-template-areas: \"a b\"\n    \"c d\"; }",
  ]
  for c in cases {
    roundtrip(c)
  }
}

///|
test "parse structure" {
  let root = @css.parse(
    "@charset \"utf-8\";\n/* @theme test */\nsection { color: red; h1 { font-size: 2em !important } }\n@media print { a { b: c } }",
  )
  inspect(
    dump(root),
    content=(
      #|atrule "charset" "\"utf-8\"" (statement)
      #|comment "@theme test"
      #|rule "section"
      #|  decl "color" "red"
      #|  rule "h1"
      #|    decl "font-size" "2em" !important
      #|atrule "media" "print"
      #|  rule "a"
      #|    decl "b" "c"
      #|
    ),
  )
}

///|
test "parse raws" {
  let root = @css.parse(
    "a /* x */ { color /* y */: red /* z */ ; b: c !IMPORTANT }",
  )
  let rule = root.first().unwrap()
  inspect(rule.selector, content="a")
  debug_inspect(rule.raws.between, content="Some(\" /* x */ \")")
  let decl = rule.first().unwrap()
  inspect(decl.prop, content="color")
  inspect(
    decl.value,
    content=(
      #|red 
    ),
  )
  debug_inspect(decl.raws.between, content="Some(\" /* y */: \")")
  debug_inspect(
    decl.raws.value,
    content=(
      #|Some({ value: "red ", raw: "red /* z */ " })
    ),
  )
  let b = rule.last().unwrap()
  inspect(b.important, content="true")
  debug_inspect(b.raws.important, content="Some(\" !IMPORTANT\")")
  // custom properties keep everything
  let root = @css.parse(":root { --a: { x: y } ; --b:1px }")
  let decls = root.first().unwrap().children()
  inspect(decls[0].value, content="{ x: y } ")
  inspect(
    decls[1].value,
    content=(
      #|1px 
    ),
  )
  // comment text
  let c = @css.parse("/*  hello  */").first().unwrap()
  inspect(c.text, content="hello")
  debug_inspect(c.raws.left, content="Some(\"  \")")
}

///|
test "parse errors" {
  inspect(parse_error("a {"), content="<css input>:1:1: Unclosed block")
  inspect(parse_error("a { b: c"), content="<css input>:1:1: Unclosed block")
  inspect(
    parse_error("a { content: \"x }"),
    content="<css input>:1:14: Unclosed string",
  )
  inspect(parse_error("/* x"), content="<css input>:1:1: Unclosed comment")
  inspect(
    parse_error("a }"),
    content=(
      #|<css input>:1:1: Unknown word a
    ),
  )
  inspect(parse_error("}"), content="<css input>:1:1: Unexpected }")
  inspect(parse_error("a { b }"), content="<css input>:1:5: Unknown word b")
  inspect(parse_error("foo;"), content="<css input>:1:1: Unknown word foo")
  inspect(
    parse_error("a { b: c d: e }"),
    content="<css input>:1:9: Missed semicolon",
  )
  inspect(
    parse_error("a { b: url(x }"),
    content=(
      #|<css input>:1:11: Unclosed bracket
    ),
  )
  inspect(parse_error("@ x;"), content="<css input>:1:1: At-rule without name")
  inspect(
    parse_error("a { :b }"),
    content=(
      #|no error
    ),
  )
  inspect(
    parse_error("a { width: calc(1px }"),
    content="<css input>:1:16: Unclosed bracket",
  )
  // inline style declarations
  inspect(parse_error("color: red"), content="no error")
  inspect(parse_error("color:red;}"), content="<css input>:1:11: Unexpected }")
}

///|
test "declarations at root" {
  let root = @css.parse("color:red;background: blue")
  inspect(
    dump(root),
    content=(
      #|decl "color" "red"
      #|decl "background" "blue"
      #|
    ),
  )
  inspect(root.to_string(), content="color:red;background: blue")
}
