///|
test "parse_args follows yargs semantics" {
  let a = @cli.parse_args([
    "slides.md", "--no-html", "-o", "-", "--theme-set", "a.css", "b.css", "--bespoke.osc=false",
    "--title", "T",
  ])
  @debug.debug_inspect(
    a.files,
    content=(
      #|["slides.md"]
    ),
  )
  @debug.debug_inspect(
    a.get_bool("html"),
    content=(
      #|Some(false)
    ),
  )
  @debug.debug_inspect(
    a.get_string("output"),
    content=(
      #|Some("-")
    ),
  )
  @debug.debug_inspect(
    a.get_strings("theme-set"),
    content=(
      #|Some(["a.css", "b.css"])
    ),
  )
  @debug.debug_inspect(
    a.get_bool("bespoke.osc"),
    content=(
      #|Some(false)
    ),
  )
  @debug.debug_inspect(
    a.get_string("title"),
    content=(
      #|Some("T")
    ),
  )
}

///|
test "bare template and notes" {
  let opts : @cli.EngineOptions = {
    html: None,
    lang: Some("en-US"),
    base: { ..@core.MarpOptions::default(), script: ScriptDisabled, },
    global_directives: {
      ..@cli.GlobalDirectives::empty(),
      author: Some("A & B"),
    },
    themes: [],
    pdf_outline: false,
  }
  let (html, rendered) = @cli.convert_html(
    opts,
    Bare,
    "# Title\n\n<!-- note -->\n\n---\n\nNo notes here",
  )
  inspect(rendered.length, content="2")
  @debug.debug_inspect(
    rendered.meta.title,
    content=(
      #|Some("Title")
    ),
  )
  inspect(
    html[:html.find("<style").unwrap()],
    content=(
      #|<!DOCTYPE html><html lang="en-US"><head><title>Title</title><meta property="og:title" content="Title"><meta name="author" content="A &amp; B"><meta property="article:author" content="A &amp; B"><meta charset="UTF-8"><meta name="viewport" content="width=device-width,height=device-height,initial-scale=1.0"><meta name="apple-mobile-web-app-capable" content="yes"><meta http-equiv="X-UA-Compatible" content="ie=edge"><meta property="og:type" content="website"><meta name="twitter:card" content="summary">
    ),
  )
  @debug.debug_inspect(
    @cli.notes_text(rendered.comments),
    content=(
      #|Some("note\n\n---\n\n")
    ),
  )
}

///|
test "paths and globs" {
  inspect(@cli.path_relative("/a/b", "/a/c/d.md"), content="../c/d.md")
  inspect(@cli.path_normalize("/a/./b/../c"), content="/a/c")
  inspect(@cli.glob_match("**/*.md", "x/y/z.md"), content="true")
  inspect(@cli.glob_match("*.{md,markdown}", "a.markdown"), content="true")
  inspect(@cli.glob_match("*.md", "x/a.md"), content="false")
}
