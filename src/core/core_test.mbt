///|
test "marp-core render" {
  let marp = @core.Marp::new(options={
    ..@core.MarpOptions::default(),
    script: ScriptDisabled,
  })
  let r = marp.render(
    "---\nsize: 4:3\n---\n\n# Hello <!-- fit -->\n\nline1\nline2 <b onclick=\"x\">bold</b> <x-y>t</x-y>\n\n<div title=\"a&quot;b\" style=\"c\">\n\n## Hello\n\n</div>\n\n```js\nlet a = 1 < 2\n```\n",
  )
  inspect(
    r.html,
    content=(
      #|<div class="marpit"><svg data-marpit-svg="" viewBox="0 0 960 720"><foreignObject width="960" height="720"><section id="1" data-size="4:3">
      #|<h1 is="marp-h1" data-auto-scaling id="hello">Hello </h1>
      #|<p>line1<br />
      #|line2 <b>bold</b> &lt;x-y&gt;t&lt;/x-y&gt;</p>
      #|<div title="a&quot;b">
      #|<h2 id="hello-1">Hello</h2>
      #|</div>
      #|<pre is="marp-pre" data-auto-scaling="downscale-only"><code class="language-js"><span class="hljs-keyword">let</span> a = <span class="hljs-number">1</span> &lt; <span class="hljs-number">2</span>
      #|</code></pre>
      #|</section>
      #|</foreignObject></svg></div>
    ),
  )
  let css = r.css
  inspect(css.length() > 1000, content="true")
  inspect(css.contains(":is(h1, marp-h1)"), content="true")
  inspect(css.contains("width:960px"), content="true")
}

///|
test "slugify" {
  inspect(
    @core.github_slugify("  Hello, World! 日本語 "),
    content=(
      #|hello-world-%E6%97%A5%E6%9C%AC%E8%AA%9E
    ),
  )
  inspect(
    @core.replace_custom_element_tags(
      "section h1::part(h2), pre > span:not(h3)",
    ),
    content=(
      #|section :is(h1, marp-h1)::part(h2), :is(pre, marp-pre) > :is(span, marp-span):not(:is(h3, marp-h3))
    ),
  )
}
