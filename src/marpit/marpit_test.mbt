///|
fn render(
  md : String,
  inline_svg~ : Bool = false,
) -> @marpit.RenderResult raise {
  let m = @marpit.Marpit::new(options={
    ..@marpit.Options::default(),
    inline_svg: { enabled: inline_svg, backdrop_selector: true, },
  })
  m.theme_set.add("/* @theme t */\nsection { background: red; }") |> ignore
  m.render(md)
}

///|
test "slides, directives, pagination, header/footer" {
  let r = render(
    "---\ntheme: t\npaginate: true\nheader: '**H**'\n---\n\n# One\n\n<!-- _class: lead -->\n<!-- note -->\n\n---\n\n## Two\n\n* a\n* b\n",
  )
  inspect(
    r.html,
    content=(
      #|<div class="marpit"><section id="1" data-paginate="true" data-header="**H**" data-class="lead" data-theme="t" class="lead" data-marpit-pagination="1" style="--paginate:true;--header:**H**;--class:lead;--theme:t;" data-marpit-pagination-total="2">
      #|<header><strong>H</strong></header>
      #|<h1>One</h1>
      #|</section>
      #|<section id="2" data-marpit-fragments="2" data-paginate="true" data-header="**H**" data-theme="t" data-marpit-pagination="2" style="--paginate:true;--header:**H**;--theme:t;" data-marpit-pagination-total="2">
      #|<header><strong>H</strong></header>
      #|<h2>Two</h2>
      #|<ul>
      #|<li data-marpit-fragment="1">a</li>
      #|<li data-marpit-fragment="2">b</li>
      #|</ul>
      #|</section>
      #|</div>
    ),
  )
  inspect(r.comments.map(c => c.join("|")).join(";"), content="note;")
}

///|
test "image syntax and inline svg backgrounds" {
  let r = render(
    "![w:100 sepia](a.png)\n\n![bg left:30% blur](b.jpg)\n\n# Hi",
    inline_svg=true,
  )
  inspect(
    r.html,
    content=(
      #|<div class="marpit"><svg data-marpit-svg="" viewBox="0 0 1280 720"><foreignObject width="1280" height="720"><section data-marpit-advanced-background="background" data-marpit-advanced-background-split="left" style="--marpit-advanced-background-split:30%;"><div data-marpit-advanced-background-container="true" data-marpit-advanced-background-direction="horizontal"><figure style="background-image:url(&quot;b.jpg&quot;);filter:blur(10px);"></figure></div></section></foreignObject><foreignObject width="70%" height="720" x="30%"><section id="1" data-marpit-advanced-background="content" data-marpit-advanced-background-split="left" style="--marpit-advanced-background-split:30%;">
      #|<p><img src="a.png" alt="" style="width:100px;filter:sepia(1);" /></p>
      #|
      #|<h1>Hi</h1>
      #|</section>
      #|</foreignObject><foreignObject width="1280" height="720" data-marpit-advanced-background="pseudo"><section data-marpit-advanced-background="pseudo" data-marpit-advanced-background-split="left" style=""></section></foreignObject></svg></div>
    ),
  )
}

///|
test "theme css is scoped into the container" {
  let r = render(
    "<!-- theme: t -->\n\n<style scoped>\nh1 { color: blue }\n</style>\n\n# A",
  )
  inspect(
    r.css.contains("div.marpit > section[data-marpit-scope-"),
    content="true",
  )
  inspect(r.html.contains("data-marpit-scope-"), content="true")
}

///|
test "heading divider, bg without svg, keyframes, spot directives" {
  let r = render(
    "<!-- headingDivider: 2 -->\n<!-- backgroundColor: navy -->\n\n# A\n\n![bg](x.png)\n\n## B\n\n<!-- _color: red -->\n\n### C\n\n<style scoped>\n@keyframes spin { to { rotate: 1turn } }\nh3 { animation: spin 1s; }\n</style>\n",
  )
  inspect(
    r.html,
    content=(
      #|<div class="marpit"><section id="1" data-background-color="navy" data-heading-divider="2" data-background-image="url(&quot;x.png&quot;)" style="--background-color:navy;--heading-divider:2;--background-image:url(&quot;x.png&quot;);background-color:navy;background-image:url(&quot;x.png&quot;);background-position:center;background-repeat:no-repeat;background-size:cover;">
      #|<h1>A</h1>
      #|</section>
      #|<section id="2" data-marpit-scope-OJ6y9FiL="" data-background-color="navy" data-color="red" data-heading-divider="2" style="--background-color:navy;--color:red;--heading-divider:2;color:red;background-color:navy;background-image:none;">
      #|<h2>B</h2>
      #|
      #|<h3>C</h3>
      #|</section>
      #|</div>
    ),
  )
  let css = r.css
  inspect(
    css[css.find("@keyframes").unwrap():],
    content=(
      #|@keyframes spin-OJ6y9FiL { to { rotate: 1turn } }
      #|
      #|div.marpit > section[data-marpit-scope-OJ6y9FiL] h3 { animation: spin-OJ6y9FiL 1s; }
    ),
  )
}
