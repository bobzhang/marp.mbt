// Port of marpit.js: options, the markdown-it core rule pipeline, rendering.

///|
pub(all) struct Options {
  /// `anchor: false` omits slide ids; `anchor_fn` customizes them.
  anchor : Bool
  anchor_fn : ((Int32) -> String)?
  container : Array[Element]
  css_container_query : ContainerQuery
  css_nesting : Bool
  /// `false`, a level number or an array of levels (JS semantics).
  heading_divider : Json
  lang : String?
  loose_yaml : Bool
  printable : Bool
  slide_container : Array[Element]
  inline_svg : InlineSVGOptions
}

///|
pub fn Options::default() -> Options {
  {
    anchor: true,
    anchor_fn: None,
    container: [marpit_container],
    css_container_query: Off,
    css_nesting: true,
    heading_divider: Json::boolean(false),
    lang: None,
    loose_yaml: false,
    printable: true,
    slide_container: [],
    inline_svg: { enabled: false, backdrop_selector: true, },
  }
}

///|
/// The markdown-it core state seen by rules.
pub(all) struct State {
  mut tokens : Array[@md.Token]
  mut src : String
  inline_mode : Bool
  /// Per-render scratch values shared between rules.
  flags : Map[String, String]
}

///|
pub(all) struct CoreRule {
  name : String
  f : (Marpit, State) -> Unit raise
}

///|
pub(all) struct InlineRule {
  name : String
  f : (Marpit, Array[@md.Token]) -> Unit raise
}

///|
pub(all) struct RenderResult {
  html : String
  html_array : Array[String]
  css : String
  comments : Array[Array[String]]
}

///|
pub(all) struct Marpit {
  options : Options
  theme_set : ThemeSet
  custom_global : Map[String, (Json) -> Directives]
  custom_local : Map[String, (Json) -> Directives]
  renderer : @md.Renderer
  core_rules : Array[CoreRule]
  inline_rules : Array[InlineRule]
  /// Hook for subclasses (Marp Core) to extend `themeSetPackOptions`.
  mut pack_options_hook : ((Marpit, PackOptions) -> PackOptions)?
  mut linkify : Bool
  /// markdown-it's `html` option (`true` in the `commonmark` preset).
  mut html : Bool
  /// Set by Marp Core's math plugin.
  mut math : Bool
  mut last_global_directives : Directives
  mut last_comments : Array[Array[String]]
  mut last_slide_tokens : Array[Array[@md.Token]]
  mut last_styles : Array[String]
  mut front_matter : Directives?
  mut uniq_seed : UInt32
}

///|
pub fn Marpit::new(options~ : Options = Options::default()) -> Marpit {
  let m : Marpit = {
    options,
    theme_set: ThemeSet::new(css_nesting=options.css_nesting),
    custom_global: Map([]),
    custom_local: Map([]),
    // Marpit uses markdown-it's `commonmark` preset (`xhtmlOut: true`).
    renderer: @md.Renderer::new(options={
      ..@md.RenderOptions::default(),
      xhtml_out: true,
    }),
    core_rules: [],
    inline_rules: [],
    pack_options_hook: None,
    linkify: false,
    html: true,
    math: false,
    last_global_directives: Map([]),
    last_comments: [],
    last_slide_tokens: [],
    last_styles: [],
    front_matter: None,
    uniq_seed: 0x2545F491,
  }
  m.apply_plugins()
  m
}

// --- rule management (markdown-it Ruler) -------------------------------

///|
fn Marpit::rule_index(self : Marpit, name : String) -> Int32 {
  for i, r in self.core_rules {
    if r.name == name {
      return i
    }
  }
  abort("Parser rule not found: \{name}")
}

///|
pub fn Marpit::rule_push(
  self : Marpit,
  name : String,
  f : (Marpit, State) -> Unit raise,
) -> Unit {
  self.core_rules.push({ name, f, })
}

///|
pub fn Marpit::rule_after(
  self : Marpit,
  after : String,
  name : String,
  f : (Marpit, State) -> Unit raise,
) -> Unit {
  self.core_rules.insert(self.rule_index(after) + 1, { name, f, })
}

///|
pub fn Marpit::rule_before(
  self : Marpit,
  before : String,
  name : String,
  f : (Marpit, State) -> Unit raise,
) -> Unit {
  self.core_rules.insert(self.rule_index(before), { name, f, })
}

///|
pub fn Marpit::inline_rule_push(
  self : Marpit,
  name : String,
  f : (Marpit, Array[@md.Token]) -> Unit raise,
) -> Unit {
  self.inline_rules.push({ name, f, })
}

///|
fn Marpit::apply_plugins(self : Marpit) -> Unit {
  // markdown-it core rules (normalize, block, inline, linkify, ...).
  self.rule_push("normalize", fn(_, state) {
    state.src = state.src
      .replace_all(old="\r\n", new="\n")
      .replace_all(old="\r", new="\n")
      .replace_all(old="\u{0}", new="\u{FFFD}")
  })
  self.rule_push("block", fn(m, state) {
    state.tokens = @md.parse(
      state.src,
      linkify=m.linkify,
      html=m.html,
      math=m.math,
    )
    for t in state.tokens {
      if t.type_ == "marpit_comment" {
        m.parse_comment(t)
      }
    }
  })
  self.rule_push("inline", fn(m, state) raise {
    for t in state.tokens {
      if t.type_ == "inline" {
        m.process_inline(t.children.unwrap_or([]))
      }
    }
  })
  self.rule_push("text_join", fn(_, _) { () })
  // Marpit plugins in the order of `applyMarkdownItPlugins`.
  plugin_slide(self)
  plugin_parse_directives(self)
  plugin_apply_directives(self)
  plugin_header_and_footer(self)
  plugin_heading_divider(self)
  plugin_slide_container(self)
  plugin_container(self)
  plugin_inline_svg(self)
  plugin_image(self)
  plugin_background_image(self)
  plugin_sweep(self)
  plugin_style_assign(self)
  plugin_fragment(self)
  plugin_collect(self)
  self.renderer.rules["marpit_advanced_background_image_open"] = fn(
    tokens,
    idx,
    slf,
  ) {
    let t = tokens[idx]
    let open = slf.render_token(tokens, idx)
    match t.meta.marpit_background_alt {
      Some(alt) if alt != "" =>
        open + "<figcaption>" + @md.escape_html(alt) + "</figcaption>"
      _ => open
    }
  }
}

// --- comments and inline processing ------------------------------------

///|
let magic_comment_patterns : Array[String] = [
  "^prettier-ignore(-(start|end))?$", "^markdownlint-((disable|enable).*|capture|restore)$",
  "^lint (disable|enable|ignore).*$",
]

///|
/// markdown/comment.js `parse`.
pub fn Marpit::parse_comment(self : Marpit, t : @md.Token) -> Unit {
  let loose = if self.options.loose_yaml { Some([]) } else { None }
  t.meta.marpit_parsed_directives = Some(
    parse_yaml_directives(t.content, loose).unwrap_or(Map([])),
  )
  let trimmed = t.content.trim().to_owned()
  for p in magic_comment_patterns {
    if re_test(p, trimmed) {
      t.meta.marpit_comment_parsed = Some("well-known-magic-comment")
      break
    }
  }
}

///|
/// Runs inline-level processing for the children of an inline token:
/// inline comment parsing and the `ruler2` post-processing rules.
pub fn Marpit::process_inline(
  self : Marpit,
  children : Array[@md.Token],
) -> Unit raise {
  for c in children {
    if c.type_ == "marpit_comment" {
      self.parse_comment(c)
    }
  }
  for r in self.inline_rules {
    (r.f)(self, children)
  }
}

///|
/// `md.parseInline(markdown)`: a single inline token.
pub fn Marpit::parse_inline(
  self : Marpit,
  src : String,
) -> Array[@md.Token] raise {
  let t = @md.Token::new("inline", "", 0)
  t.content = src
  let children = @md.parse_inline(
    src,
    linkify=self.linkify,
    html=self.html,
    math=self.math,
  )
  self.process_inline(children)
  t.children = Some(children)
  [t]
}

// --- front matter (markdown-it-front-matter) ----------------------------

///|
/// Extracts YAML front matter. Returns the content and the source with the
/// front matter lines blanked (to keep line numbers).
pub fn extract_front_matter(src : String) -> (String, String)? {
  let lines = src.split("\n").map(fn(l) { l.to_owned() }).collect()
  guard lines.length() > 0 else { return None }
  let first = lines[0]
  let mut count = 0
  while count < first.length() && first.code_unit_at(count) == '-' {
    count += 1
  }
  guard count >= 3 else { return None }
  let mut close = -1
  for i in 1..<lines.length() {
    let l = lines[i]
    let mut c = 0
    while c < l.length() && l.code_unit_at(c) == '-' {
      c += 1
    }
    if c >= count && l[c:].trim(chars=" \t").length() == 0 {
      close = i
      break
    }
  }
  let end = if close < 0 { lines.length() } else { close }
  let content = lines[1:end].to_owned().join("\n")
  let last = if close < 0 { lines.length() - 1 } else { close }
  let rest = []
  for i, l in lines {
    rest.push(if i <= last { "" } else { l })
  }
  Some((content, rest.join("\n")))
}

// --- rendering -----------------------------------------------------------

///|
pub fn Marpit::custom_directive_keys(self : Marpit) -> Array[String] {
  let keys = []
  for k, _ in self.custom_global {
    keys.push(k)
  }
  for k, _ in self.custom_local {
    keys.push(k)
  }
  keys
}

///|
pub fn Marpit::parse(
  self : Marpit,
  markdown : String,
) -> Array[@md.Token] raise {
  let state : State = {
    tokens: [],
    src: markdown,
    inline_mode: false,
    flags: Map([]),
  }
  for r in self.core_rules {
    (r.f)(self, state)
  }
  finalize_image_alts(self, state.tokens)
  state.tokens
}

///|
pub fn Marpit::render_markdown(
  self : Marpit,
  markdown : String,
) -> (String, Array[String]) raise {
  let tokens = self.parse(markdown)
  let html = self.renderer.render(tokens)
  let arr = self.last_slide_tokens.map(fn(ts) { self.renderer.render(ts) })
  (html, arr)
}

///|
pub fn Marpit::inline_svg_options(self : Marpit) -> InlineSVGOptions {
  self.options.inline_svg
}

///|
pub fn Marpit::theme_set_pack_options(self : Marpit) -> PackOptions {
  let base : PackOptions = {
    after: if self.last_styles.is_empty() {
      None
    } else {
      Some(self.last_styles.join("\n"))
    },
    before: None,
    containers: self.options.container + self.options.slide_container,
    container_query: self.options.css_container_query,
    inline_svg: self.inline_svg_options(),
    printable: self.options.printable,
  }
  match self.pack_options_hook {
    Some(h) => h(self, base)
    None => base
  }
}

///|
pub fn Marpit::last_theme(self : Marpit) -> String? {
  match self.last_global_directives.get("theme") {
    Some(String(s)) => Some(s)
    _ => None
  }
}

///|
pub fn Marpit::render_style(self : Marpit, theme : String?) -> String raise {
  self.theme_set.pack(theme, self.theme_set_pack_options())
}

///|
pub fn Marpit::render(self : Marpit, markdown : String) -> RenderResult raise {
  let (html, html_array) = self.render_markdown(markdown)
  let css = self.render_style(self.last_theme())
  { html, html_array, css, comments: self.last_comments, }
}

///|
/// A short pseudo-random key for scoped styles.
pub fn Marpit::generate_uniq_key(self : Marpit, length~ : Int32 = 8) -> String {
  let chars = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
  let b = StringBuilder()
  for _ in 0..<length {
    // xorshift32
    let mut x = self.uniq_seed
    x = x ^ (x << 13)
    x = x ^ (x >> 17)
    x = x ^ (x << 5)
    self.uniq_seed = x
    let idx = (x % chars.length().reinterpret_as_uint()).reinterpret_as_int()
    b.write_char(chars.code_unit_at(idx).to_int().unsafe_to_char())
  }
  b.to_string()
}
