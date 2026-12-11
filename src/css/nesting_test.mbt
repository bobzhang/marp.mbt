///|
fn nest(css : String) -> String raise {
  let root = @css.parse(css)
  @css.desugar_nesting(root)
  root.to_string()
}

///|
test "nesting: marpit test case" {
  let css =
    #|section {
    #|  color: red;
    #|
    #|  h1 {
    #|    font-size: 2em;
    #|
    #|    &:hover {
    #|      color: blue;
    #|    }
    #|  }
    #|
    #|  > h2 {
    #|    color: green;
    #|  }
    #|}
  inspect(
    nest(css),
    content=(
      #|section {
      #|  color: red;
      #|}
      #|section h1 {
      #|    font-size: 2em;
      #|  }
      #|section h1:hover {
      #|      color: blue;
      #|    }
      #|section > h2 {
      #|    color: green;
      #|  }
    ),
  )
}

///|
test "nesting: compound parents" {
  inspect(
    nest("h1 { strong { a: b } &::part(x) { c: d } }"),
    content=(
      #| h1 strong { a: b }
      #|h1::part(x) { c: d }
    ),
  )
  inspect(
    nest("section { &.lead { h1 { color: red } } }"),
    content=(
      #| section.lead h1 { color: red }
    ),
  )
  inspect(
    nest("section.invert { a { b: c } }"),
    content=(
      #| section.invert a { b: c }
    ),
  )
  inspect(
    nest(".a { &div { x: y } }"),
    content=(
      #| div.a { x: y }
    ),
  )
  inspect(
    nest("div { &span { x: y } }"),
    content=(
      #| div:is(span) { x: y }
    ),
  )
  inspect(
    nest(".a { .b & { x: y } }"),
    content=(
      #| .b .a { x: y }
    ),
  )
  inspect(
    nest("h1 { &:hover, &:focus { x: y } }"),
    content=(
      #| h1:hover, h1:focus { x: y }
    ),
  )
  inspect(
    nest("a { > b { x: y } + c { x: y } ~d { x: y } }"),
    content=(
      #| a > b { x: y }
      #|a + c { x: y }
      #|a ~ d { x: y }
    ),
  )
}

///|
test "nesting: complex parents" {
  inspect(
    nest("h1, h2 { strong { a: b } }"),
    content=(
      #| :is(h1, h2) strong { a: b }
    ),
  )
  inspect(
    nest(".a .b { &:hover { x: y } }"),
    content=(
      #| :is(.a .b):hover { x: y }
    ),
  )
  // `:is(section` is expanded
  inspect(
    nest("section h1 { strong { a: b } &::before { c: d } }"),
    content=(
      #| section h1 strong { a: b }
      #|section h1::before { c: d }
    ),
  )
  inspect(
    nest("section, p { strong { a: b } }"),
    content=(
      #| section strong, p strong { a: b }
    ),
  )
  inspect(
    nest("section, :root { & h1 { a: b } }"),
    content=(
      #| :root h1 { a: b }
      #|section:not(.does-not-exist) h1 { a: b }
    ),
  )
  inspect(
    nest(":root h1 { strong { a: b } }"),
    content=(
      #| :root h1 strong { a: b }
    ),
  )
}

///|
test "nesting: declarations after nested rules" {
  inspect(
    nest("a { color: red; b { x: y } color: blue }"),
    content=(
      #|a { color: red; }
      #|a b { x: y }
      #|a { color: blue; }
    ),
  )
  inspect(
    nest("a { & { x: y } z: w }"),
    content=(
      #| a { x: y; z: w }
    ),
  )
  inspect(
    nest("a { /* c */ b { x: y } }"),
    content=(
      #| /* c */
      #|a b { x: y }
    ),
  )
}

///|
test "nesting: at-rules" {
  let css =
    #|section {
    #|  color: red;
    #|  @media print {
    #|    color: blue;
    #|    h1 { x: y }
    #|  }
    #|}
  inspect(
    nest(css),
    content=(
      #|section {
      #|  color: red;
      #|}
      #|@media print {
      #|  section {
      #|    color: blue;
      #|}
      #|    section h1 { x: y }
      #|  }
    ),
  )
  inspect(
    nest("@media screen { section { h1 { x: y } } }"),
    content="@media screen { section h1 { x: y } }",
  )
  inspect(
    nest("a { @font-face { x: y } }"),
    content="a { @font-face { x: y } }",
  )
}

///|
test "nesting: ampersand at top level" {
  inspect(nest("&.a { x: y }"), content=".a:scope { x: y }")
  inspect(nest("a { x: y }"), content="a { x: y }")
}

///|
test "is pseudo class expansion" {
  let expand = (css : String) => {
    let root = @css.parse(css)
    root.walk_rules(@css.expand_is_pseudo_class)
    root.to_string()
  }
  inspect(
    expand(":is(input, button):is(:hover, :focus) { order: 1; }"),
    content=(
      #|input:hover, input:focus, button:hover, button:focus { order: 1; }
    ),
  )
  inspect(
    expand(":is(.button, button):hover { order: 7; }"),
    content=".button:hover, button:not(.does-not-exist):hover { order: 7; }",
  )
  inspect(
    expand(":is(::after):hover { order: 1; }"),
    content=(
      #|::-csstools-invalid-after:hover { order: 1; }
    ),
  )
  inspect(
    expand("a:not(:is(.b, .c)) { x: y }"),
    content="a:not(.b, .c) { x: y }",
  )
  inspect(
    expand(":is(.a > .b) ~ :is(:focus > .b) { x: y }"),
    content=(
      #|.a > .b ~ :focus > .b { x: y }
    ),
  )
  inspect(expand("a { x: y }"), content="a { x: y }")
}
