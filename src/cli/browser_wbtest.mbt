///|
test "with_page adds a zero-padded page number" {
  inspect(with_page("deck.png", 1), content="deck.001.png")
  inspect(with_page("out/deck.jpeg", 12), content="out/deck.012.jpeg")
  inspect(with_page("./deck.png", 1234), content="deck.1234.png")
}

///|
test "file_url percent-encodes like url.pathToFileURL" {
  inspect(file_url("/tmp/a b/ü.md"), content="file:///tmp/a%20b/%C3%BC.md")
  inspect(file_url("/x/#1?.md"), content="file:///x/%231%3F.md")
}

///|
test "pdf_date formats UTC timestamps" {
  inspect(pdf_date(0L), content="D:19700101000000Z")
  inspect(pdf_date(1765540800123L), content="D:20251212120000Z")
  inspect(pdf_date(951782400000L), content="D:20000229000000Z")
}

///|
fn outline_tree(outlines : Array[PdfOutline], depth : Int32) -> String {
  let b = StringBuilder()
  for o in outlines {
    let to = match o.to {
      ToPage(p) => "p\{p}"
      ToPosition(p, x, y) => "p\{p}@\{x},\{y}"
    }
    b.write_string(
      "  ".repeat(depth) +
      "\{o.title} \{to}\{if o.bold { " bold" } else { "" }}\n",
    )
    b.write_string(outline_tree(o.children, depth + 1))
  }
  b.to_string()
}

///|
test "generate_pdf_outlines nests headings by level" {
  let pages : Array[OutlinePage] = [
    {
      page_number: 1,
      headings: [
        { level: 1, key: "pdf-outline:0", },
        { level: 2, key: "pdf-outline:1", },
      ],
    },
    { page_number: 2, headings: [{ level: 1, key: "pdf-outline:2", }], },
  ]
  let data : Json = {
    "pdf-outline:0": [10, 0, "Title"],
    "pdf-outline:1": [10, 50, "Sub"],
  }
  let headings_only = generate_pdf_outlines(
    pages,
    use_pages=false,
    use_headings=true,
    data,
    (100.0, 100.0),
  )
  inspect(
    outline_tree(headings_only, 0),
    content=(
      #|Title p0@0.1,1
      #|  Sub p0@0.1,0.5
      #| p1
      #|
    ),
  )
  inspect(opening_count(headings_only), content="3")
  let both = generate_pdf_outlines(
    pages,
    use_pages=true,
    use_headings=true,
    data,
    (100.0, 100.0),
  )
  inspect(
    outline_tree(both, 0),
    content=(
      #|Page 1 p0 bold
      #|  Title p0@0.1,1
      #|    Sub p0@0.1,0.5
      #|Page 2 p1 bold
      #|   p1
      #|
    ),
  )
}

///|
test "build_pptx writes a zip package" {
  // A 1x1 transparent PNG
  let png = @base64.decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==",
  )
  let rendered : Rendered = {
    html: "",
    css: "",
    comments: [["note"], []],
    meta: {
      author: None,
      description: None,
      image: None,
      keywords: None,
      title: Some("T"),
      url: None,
      lang: None,
    },
    length: 2,
    size: (1280.0, 720.0),
    transition_style: None,
    outline: None,
  }
  let pptx = build_pptx(rendered, [png, png])
  inspect(pptx[0:2] == b"PK"[:], content="true")
}
