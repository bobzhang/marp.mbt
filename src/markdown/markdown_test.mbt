///|
fn md(src : String, breaks~ : Bool = false) -> String {
  let r = @markdown.Renderer::new(options={
    ..@markdown.RenderOptions::default(),
    breaks,
  })
  r.render(@markdown.parse(src))
}

///|
test "commonmark blocks render like markdown-it" {
  inspect(
    md(
      "# Hello *world*\n\nPara with `code` and [link](http://a.b \"t\").\n\n---\n\n- a\n- b\n\n1) x\n2) y\n",
    ),
    content=(
      #|<h1>Hello <em>world</em></h1>
      #|<p>Para with <code>code</code> and <a href="http://a.b" title="t">link</a>.</p>
      #|<hr>
      #|<ul>
      #|<li>a</li>
      #|<li>b</li>
      #|</ul>
      #|<ol>
      #|<li>x</li>
      #|<li>y</li>
      #|</ol>
      #|
    ),
  )
}

///|
test "fence, image, table, strikethrough, linkify" {
  inspect(
    md(
      "```js\nlet a = 1 < 2\n```\n\n![alt **x**](img.png)\n\n| a | b |\n|:-|-:|\n| 1 | 2 |\n\n~~no~~ see https://example.com.\n",
    ),
    content=(
      #|<pre><code class="language-js">let a = 1 &lt; 2
      #|</code></pre>
      #|<p><img src="img.png" alt="alt x"></p>
      #|<table>
      #|<thead>
      #|<tr>
      #|<th style="text-align:left">a</th>
      #|<th style="text-align:right">b</th>
      #|</tr>
      #|</thead>
      #|<tbody>
      #|<tr>
      #|<td style="text-align:left">1</td>
      #|<td style="text-align:right">2</td>
      #|</tr>
      #|</tbody>
      #|</table>
      #|<p><s>no</s> see <a href="https://example.com">https://example.com</a>.</p>
      #|
    ),
  )
}

///|
test "breaks and loose lists" {
  inspect(
    md("a\nb\n\n- x\n\n- y\n", breaks=true),
    content=(
      #|<p>a<br>
      #|b</p>
      #|<ul>
      #|<li>
      #|<p>x</p>
      #|</li>
      #|<li>
      #|<p>y</p>
      #|</li>
      #|</ul>
      #|
    ),
  )
}

///|
test "marpit comments, styles and image content" {
  let tokens = @markdown.parse(
    "<!-- theme: gaia -->\n\n<style scoped>\nh1 { color: red; }\n</style>\n\ntext <!-- _class: x --> ![bg  w:100 fit](a.png)\n\n---\n\nnext",
  )
  let summary = tokens.map(fn(t) {
    let extra = match t.type_ {
      "marpit_comment" => " " + t.content.escape()
      "marpit_style" =>
        " " +
        t.content.escape() +
        " scoped=" +
        t.meta.marpit_style_scoped.to_string()
      "inline" =>
        " [" +
        t.children
        .unwrap_or([])
        .map(fn(c) {
          c.type_ +
          (if c.type_ == "image" { "(" + c.content + ")" } else { "" })
        })
        .join(",") +
        "]"
      _ => ""
    }
    "\{t.level} \{t.type_}\{extra}"
  })
  inspect(
    summary.join("\n"),
    content=(
      #|0 marpit_comment "theme: gaia"
      #|0 marpit_style "h1 { color: red; }" scoped=true
      #|0 paragraph_open
      #|1 inline [text,marpit_comment,text,image(bg  w:100 fit)]
      #|0 paragraph_close
      #|0 hr
      #|0 paragraph_open
      #|1 inline [text]
      #|0 paragraph_close
    ),
  )
}

///|
test "parse_inline keeps block markers inline" {
  let r = @markdown.Renderer::new()
  inspect(
    r.render_inline(@markdown.parse_inline("# **Head** - x")),
    content="# <strong>Head</strong> - x",
  )
}

///|
test "comment_content" {
  inspect(
    @markdown.comment_content("<!--- a b  --->").unwrap_or("NONE"),
    content="a b",
  )
  inspect(
    @markdown.comment_content("<!--x-->tail").unwrap_or("NONE"),
    content="x",
  )
  inspect(
    @markdown.comment_content("<!-- open").unwrap_or("NONE"),
    content="NONE",
  )
}
