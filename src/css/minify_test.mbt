///|
fn min(css : String) -> String raise {
  @css.minify(@css.parse(css))
}

///|
test "minify" {
  inspect(
    min(
      "/* @theme a */\n@media screen and (min-width : 768px)  { div { color: #f00; }  }",
    ),
    content="@media screen and (min-width : 768px){div{color:#f00}}\n",
  )
  inspect(
    min(
      "a , b  { margin : 0  auto ; background: url( \"x y.png\" ) ; --x:  { a ; b } ; color: red  !important }",
    ),
    content="a , b{margin:0 auto;background:url( \"x y.png\" );--x:  { a ; b } ;color:red!important}\n",
  )
  inspect(
    min("/*! keep */ a{} /* copyright 2024 */ /* drop */"),
    content="/*! keep *//* copyright 2024 */\n",
  )
  inspect(
    min(".a\\31  b, .c\\  d { x: y }"),
    content=".a\\31  b, .c\\  d{x:y}\n",
  )
  inspect(min("@media print { a { } }"), content="\n")
  inspect(min("@layer x { }"), content="@layer x{}\n")
  inspect(
    min("@import url(foo.css)  screen ;"),
    content="@import url(foo.css) screen;\n",
  )
  inspect(
    min("a { content: \"  a  /* b */ \"; background: url(  a  b  ) }"),
    content="a{content:\"  a  /* b */ \";background:url(  a  b  )}\n",
  )
  inspect(
    min(
      "a {\n  margin: 0 /* x */ /* y */ 1px;\n  font: 12px/1.5\n    serif;\n}\n",
    ),
    content=(
      #|a{margin:0 1px;font:12px/1.5 serif}
      #|
    ),
  )
  inspect(min("a { --x: 1; }"), content="a{--x: 1;}\n")
  // the original tree is not modified
  let root = @css.parse("a { b: c }")
  let _ = @css.minify(root)
  inspect(root, content="a { b: c }")
}

///|
test "minify_value" {
  inspect(@css.minify_value("  a   b  "), content="a b")
  inspect(@css.minify_value("a/**/b"), content="a/**/b")
  inspect(@css.minify_value("'a  b'  c"), content="'a  b' c")
}
