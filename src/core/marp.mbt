// Port of marp-core src/marp.ts and its markdown/PostCSS plugins.

///|
pub(all) enum ScriptOption {
  ScriptDisabled
  /// Inline the browser script (default).
  ScriptInline(nonce~ : String?)
  /// Load the browser script from jsDelivr.
  ScriptCdn(nonce~ : String?)
}

///|
pub(all) struct MarpOptions {
  /// Marpit options. `Marp::default_options()` sets marp-core's defaults.
  marpit : @marpit.Options
  html : HTMLOption
  minify_css : Bool
  script : ScriptOption
  slug : Bool
  /// markdown-it `breaks` (`true` in marp-core).
  breaks : Bool
  emoji : EmojiOptions
  math : MathOptions
}

///|
pub fn MarpOptions::default() -> MarpOptions {
  {
    marpit: {
      ..@marpit.Options::default(),
      css_container_query: On,
      inline_svg: { enabled: true, backdrop_selector: true, },
      loose_yaml: true,
    },
    html: HTMLAllow(default_html_allow_list()),
    minify_css: true,
    script: ScriptInline(nonce=None),
    slug: true,
    breaks: true,
    emoji: EmojiOptions::default(),
    math: MathOptions::default(),
  }
}

///|
pub(all) struct Marp {
  marpit : @marpit.Marpit
  options : MarpOptions
  /// State of the `size` plugin for the current render.
  mut size : String?
  restore_themes : Array[@marpit.Theme]
  mut restore_default : @marpit.Theme?
}

///|
pub let version : String = "4.4.0"

///|
pub fn Marp::new(options~ : MarpOptions = MarpOptions::default()) -> Marp {
  let marpit = @marpit.Marpit::new(options=options.marpit)
  marpit.linkify = true
  marpit.html = !(options.html is HTMLDisabled)
  marpit.renderer.options = {
    ..marpit.renderer.options,
    breaks: options.breaks,
    highlight: Some(highlighter),
  }
  let marp : Marp = {
    marpit,
    options,
    size: None,
    restore_themes: [],
    restore_default: None,
  }
  // Theme support
  marpit.theme_set.meta_type["auto-scaling"] = false
  marpit.theme_set.meta_type["size"] = true
  let add = fn(css) {
    marpit.theme_set.add(css) catch {
      e => abort("failed to load built-in theme: \{e}")
    }
  }
  marpit.theme_set.default = Some(add(default_theme_css))
  add(gaia_theme_css) |> ignore
  add(uncover_theme_css) |> ignore
  // PostCSS plugins
  marpit.theme_set.use_plugin(root => custom_elements_css(root)) |> ignore
  if options.minify_css {
    marpit.theme_set.use_plugin(fn(root) { @css.minify_in_place(root) })
    |> ignore
  }
  // markdown-it plugins (applyMarkdownItPlugins)
  apply_html_plugin(marp)
  apply_emoji_plugin(marp)
  let math_state = apply_math_plugin(marp)
  apply_auto_scaling_plugin(marp)
  apply_size_plugin(marp)
  apply_script_plugin(marp)
  apply_slug_plugin(marp)
  marpit.pack_options_hook = Some(fn(_, base) {
    let mut base = base
    let prepend = (css : String) => {
      base = { ..base, before: Some(css + "\n" + base.before.unwrap_or("")), }
    }
    if emoji_css(marp.options.emoji) is Some(css) {
      prepend(css)
    }
    if math_css(math_state, marp.options.math) is Some(css) {
      prepend(css)
    }
    base
  })
  marp
}

///|
pub fn Marp::render(
  self : Marp,
  markdown : String,
) -> @marpit.RenderResult raise {
  defer {
    for theme in self.restore_themes {
      self.marpit.theme_set.add_theme(theme) catch {
        _ => ()
      }
    }
    if self.restore_default is Some(d) {
      self.marpit.theme_set.default = Some(d)
    }
  }
  self.marpit.render(markdown)
}

///|
pub fn Marp::theme_set(self : Marp) -> @marpit.ThemeSet {
  self.marpit.theme_set
}

// --- auto-scaling --------------------------------------------------------

///|
/// `isEnabledAutoScaling(marp, key)`.
fn Marp::is_enabled_auto_scaling(self : Marp, key : String) -> Bool {
  let ts = self.marpit.theme_set
  let theme = ts.get_or_default(self.marpit.last_theme())
  let meta = match ts.get_theme_meta(Some(theme), "auto-scaling") {
    Some(String(s)) => s
    _ => ""
  }
  meta == "true" || (key != "" && meta.contains(key))
}

///|
fn apply_auto_scaling_plugin(marp : Marp) -> Unit {
  let marpit = marp.marpit
  // fitting header
  marpit.rule_after("inline", "marp_fitting_header", fn(m, state) {
    if !m.options.inline_svg.enabled {
      return
    }
    let mut target : @md.Token? = None
    for token in state.tokens {
      if target is None && token.type_ == "heading_open" {
        target = Some(token)
      }
      if target is Some(t) {
        if token.type_ == "inline" {
          let mut required = false
          for c in token.children.unwrap_or([]) {
            if c.type_ == "marpit_comment" && c.content == "fit" {
              required = true
              c.meta.marpit_comment_parsed = Some("marp-fitting-header")
            }
          }
          if required {
            t.meta.marp_auto_scaling = true
          }
        } else if token.type_ == "heading_close" {
          target = None
        }
      }
    }
  })
  let renderer = marpit.renderer
  let heading_open = renderer.rules.get("heading_open")
  renderer.rules["heading_open"] = fn(tokens, idx, slf) {
    let rendered = match heading_open {
      Some(f) => f(tokens, idx, slf)
      None => slf.render_token(tokens, idx)
    }
    let t = tokens[idx]
    if t.meta.marp_auto_scaling && marp.is_enabled_auto_scaling("fittingHeader") {
      let lower = rendered.to_lower()
      match lower.find("<" + t.tag) {
        Some(i) => {
          let end = i + 1 + t.tag.length()
          rendered[:end].to_owned() +
          " is=\"marp-\{t.tag}\" data-auto-scaling" +
          rendered[end:].to_owned()
        }
        None => rendered
      }
    } else {
      rendered
    }
  }
  // code block
  let wrap = fn(name : String) {
    let original = renderer.rules.get(name)
    renderer.rules[name] = fn(tokens, idx, slf) {
      let rendered = match original {
        Some(f) => f(tokens, idx, slf)
        None => slf.render_token(tokens, idx)
      }
      if !(marp.marpit.options.inline_svg.enabled &&
        marp.is_enabled_auto_scaling("code")) {
        return rendered
      }
      match match_code_block(rendered) {
        Some((start, content, end)) =>
          "<pre is=\"marp-pre\" data-auto-scaling=\"downscale-only\"" +
          start[4:].to_owned() +
          content +
          end
        None => rendered
      }
    }
  }
  wrap("code_block")
  wrap("fence")
}

///|
/// `/^(<pre[^>]*?><code[^>]*?>)([\s\S]*)(<\/code><\/pre>\n*)$/`
fn match_code_block(s : String) -> (String, String, String)? {
  guard s.has_prefix("<pre") else { return None }
  guard s.find(">") is Some(gt1) else { return None }
  guard s[gt1 + 1:].has_prefix("<code") else { return None }
  guard s[gt1 + 1:].find(">") is Some(k) else { return None }
  let start_end = gt1 + 1 + k + 1
  let mut end = s.length()
  while end > 0 && s.code_unit_at(end - 1) == '\n' {
    end -= 1
  }
  let close = "</code></pre>"
  guard end - close.length() >= start_end &&
    s[end - close.length():end] == close else {
    return None
  }
  Some(
    (
      s[:start_end].to_owned(),
      s[start_end:end - close.length()].to_owned(),
      s[end - close.length():].to_owned(),
    ),
  )
}

// --- size ----------------------------------------------------------------

///|
fn defined_sizes(
  ts : @marpit.ThemeSet,
  theme : @marpit.Theme,
) -> Map[String, (String, String)] {
  let map : Map[String, (String, String)] = Map([])
  let sizes = match ts.get_theme_meta(Some(theme), "size") {
    Some(Array(a)) => a
    _ => []
  }
  for v in sizes {
    guard v is String(value) else { continue }
    let args = value
      .split(" ")
      .flat_map(fn(s) { s.split("\t") })
      .filter(fn(s) { s != "" })
      .map(fn(s) { s.to_owned() })
      .collect()
    if args.length() == 3 {
      map[args[0]] = (args[1], args[2])
    } else if args.length() == 2 && args[1] == "false" {
      map.remove(args[0])
    }
  }
  map
}

///|
fn apply_size_plugin(marp : Marp) -> Unit {
  let marpit = marp.marpit
  marpit.custom_global["size"] = fn(v) {
    match v {
      String(_) => Map([("size", v)])
      _ => Map([])
    }
  }
  marpit.rule_after("marpit_directives_global_parse", "marp_size", fn(
    m,
    state,
  ) raise {
    if state.inline_mode {
      return
    }
    marp.restore_themes.clear()
    marp.restore_default = None
    marp.size = None
    guard m.last_global_directives.get("size") is Some(String(size)) &&
      size != "" else {
      return
    }
    let ts = m.theme_set
    let theme = ts.get_or_default(m.last_theme())
    guard defined_sizes(ts, theme).get(size) is Some((width, height)) else {
      return
    }
    marp.size = Some(size)
    let css = "\{theme.css}\nsection{width:\{width};height:\{height};}"
    let override_theme : @marpit.Theme = {
      ..theme,
      width: Some(width),
      height: Some(height),
      css,
    }
    marp.restore_themes.push(theme)
    if ts.default is Some(d) && physical_equal(d, theme) {
      marp.restore_default = Some(theme)
      ts.default = Some(override_theme)
    }
    if override_theme.name is Some(name) && ts.has(name) {
      ts.add_theme(override_theme)
    }
  })
  marpit.rule_after("marpit_directives_apply", "marp_size_apply", fn(_, state) {
    guard !state.inline_mode && marp.size is Some(size) else { return }
    for token in state.tokens {
      if token.meta.marpit_directives is Some(_) {
        token.attr_set("data-size", size)
      }
    }
  })
  marpit.rule_after(
    "marpit_advanced_background",
    "marp_size_apply_advanced_background",
    fn(_, state) {
      guard !state.inline_mode && marp.size is Some(size) else { return }
      for token in state.tokens {
        if token.type_ == "marpit_advanced_pseudo_section_open" {
          token.attr_set("data-size", size)
        }
      }
    },
  )
}

// --- script --------------------------------------------------------------

///|
fn apply_script_plugin(marp : Marp) -> Unit {
  let marpit = marp.marpit
  marpit.rule_before("marpit_collect", "marp_core_script", fn(_, state) {
    let (inline, nonce) = match marp.options.script {
      ScriptDisabled => return
      ScriptInline(nonce~) => (true, nonce)
      ScriptCdn(nonce~) => (false, nonce)
    }
    let mut target : @md.Token? = None
    for i = state.tokens.length() - 1; i >= 0; i = i - 1 {
      if state.tokens[i].type_ == "marpit_slide_close" {
        target = Some(state.tokens[i])
        break
      }
    }
    guard target is Some(token) else { return }
    let script = @md.Token::new("marp_core_script", "script", 0)
    script.block = true
    if inline {
      script.content = browser_script
    } else {
      script.attr_set(
        "src",
        "https://cdn.jsdelivr.net/npm/@marp-team/marp-core@\{version}/lib/browser.js",
      )
      script.attr_set("defer", "")
    }
    if nonce is Some(n) {
      script.attr_set("nonce", n)
    }
    token.meta.marp_core_script_tokens.push(script)
  })
  let renderer = marpit.renderer
  let original = renderer.rules.get("marpit_slide_close")
  renderer.rules["marpit_slide_close"] = fn(tokens, idx, slf) {
    let rendered = match original {
      Some(f) => f(tokens, idx, slf)
      None => slf.render_token(tokens, idx)
    }
    let scripts = tokens[idx].meta.marp_core_script_tokens
    if scripts.is_empty() {
      return rendered
    }
    let b = StringBuilder()
    b.write_string(rendered)
    for t in scripts {
      if t.type_ == "marp_core_script" {
        b.write_string("<script\{slf.render_attrs(t)}>\{t.content}</script>")
      }
    }
    b.to_string()
  }
}

// --- slug ----------------------------------------------------------------

///|
let text_token_types : Array[String] = [
  "text", "code_inline", "image", "html_inline", "marp_emoji", "marp_unicode_emoji",
]

///|
let slug_removed_chars : String = "][!/'\"#$%&()*+,./:;<=>?@\\^{|}~`。，、；：？！…—·ˉ¨‘’“”々～‖∶＂＇｀｜〃〔〕〈〉《》「」『』．〖〗【】（）［］｛｝"

///|
/// marp-core's `githubSlugify`.
pub fn github_slugify(text : String) -> String {
  let lower = js_trim(text).to_lower()
  // .replace(/\s+/g, '-')
  let b = StringBuilder()
  let mut in_space = false
  for c in lower {
    if is_js_space(c.to_int()) {
      if !in_space {
        b.write_char('-')
      }
      in_space = true
    } else {
      in_space = false
      if !slug_removed_chars.contains_char(c) {
        b.write_char(c)
      }
    }
  }
  let s = b.to_string()
  // .replace(/(?:^-+|-+$)/, '') (first match only)
  let s = if s.has_prefix("-") {
    let mut i = 0
    while i < s.length() && s.code_unit_at(i) == '-' {
      i += 1
    }
    s[i:].to_owned()
  } else if s.has_suffix("-") {
    let mut i = s.length()
    while i > 0 && s.code_unit_at(i - 1) == '-' {
      i -= 1
    }
    s[:i].to_owned()
  } else {
    s
  }
  @md.encode_uri(s)
}

///|
fn apply_slug_plugin(marp : Marp) -> Unit {
  marp.marpit.rule_push("marp_slug", fn(_, state) {
    if !marp.options.slug {
      return
    }
    let slugs : Map[String, Int32] = Map([])
    for token in state.tokens {
      if token.type_ == "marpit_slide_open" && token.attr_get("id") is Some(id) {
        slugs[id] = 0
      }
    }
    let mut target : @md.Token? = None
    let contents : Array[@md.Token] = []
    for token in state.tokens {
      match target {
        None if token.type_ == "heading_open" => {
          target = Some(token)
          contents.clear()
        }
        None => ()
        Some(heading) =>
          if token.type_ == "heading_close" {
            let slug = match token.attr_get("id") {
              Some(id) => id
              None => {
                let text = StringBuilder()
                for ct in contents {
                  if ct.type_ == "inline" {
                    for t in ct.children.unwrap_or([]) {
                      if !t.hidden && text_token_types.contains(t.type_) {
                        text.write_string(t.content)
                      }
                    }
                  }
                }
                github_slugify(text.to_string())
              }
            }
            let index = match slugs.get(slug) {
              Some(i) => i + 1
              None => 0
            }
            heading.attr_set(
              "id",
              if index > 0 {
                "\{slug}-\{index}"
              } else {
                slug
              },
            )
            slugs[slug] = index
            target = None
          } else if !token.hidden {
            contents.push(token)
          }
      }
    }
  })
}

// --- custom elements (PostCSS) ---------------------------------------------

///|
let custom_element_tags : Array[String] = [
  "h1", "h2", "h3", "h4", "h5", "h6", "span", "pre",
]

///|
fn custom_elements_css(root : @css.Node) -> Unit {
  root.walk_rules(fn(rule) {
    let lower = rule.selector.to_lower()
    if custom_element_tags.iter().any(fn(t) { lower.contains(t) }) {
      rule.selector = replace_custom_element_tags(rule.selector)
    }
  })
}

///|
fn is_ident_char(c : Int32) -> Bool {
  (c >= 'a' && c <= 'z') ||
  (c >= 'A' && c <= 'Z') ||
  (c >= '0' && c <= '9') ||
  c == '-' ||
  c == '_' ||
  c == '\\' ||
  c >= 0x80
}

///|
/// Replaces type selectors `h1`..`h6`, `span` and `pre` with
/// `:is(x, marp-x)`, except inside `::part()` (postcss-selector-parser's
/// `walkTags`).
pub fn replace_custom_element_tags(selector : String) -> String {
  let out = StringBuilder()
  let len = selector.length()
  // Stack of pseudo function names for open parentheses.
  let parens : Array[String] = []
  let mut i = 0
  while i < len {
    let c = cu(selector, i)
    if c == '"' || c == '\'' {
      let mut j = i + 1
      while j < len && cu(selector, j) != c {
        if cu(selector, j) == '\\' {
          j += 1
        }
        j += 1
      }
      j = if j < len { j + 1 } else { len }
      out.write_string(selector[i:j].to_owned())
      i = j
    } else if c == '[' {
      // attribute selector: copy through the matching `]`
      let mut j = i + 1
      while j < len && cu(selector, j) != ']' {
        let q = cu(selector, j)
        if q == '"' || q == '\'' {
          j += 1
          while j < len && cu(selector, j) != q {
            j += 1
          }
        }
        j += 1
      }
      j = if j < len { j + 1 } else { len }
      out.write_string(selector[i:j].to_owned())
      i = j
    } else if c == '.' || c == '#' || c == ':' || c == '@' || c == '%' {
      // class, id, pseudo: copy the prefix and the name
      let mut j = i + 1
      if c == ':' && cu(selector, j) == ':' {
        j += 1
      }
      while j < len && is_ident_char(cu(selector, j)) {
        if cu(selector, j) == '\\' {
          j += 1
        }
        j += 1
      }
      let name = selector[i:j].to_owned()
      out.write_string(name)
      if cu(selector, j) == '(' {
        parens.push(name.to_lower())
        out.write_char('(')
        j += 1
      }
      i = j
    } else if c == '(' {
      parens.push("")
      out.write_char('(')
      i += 1
    } else if c == ')' {
      parens.pop() |> ignore
      out.write_char(')')
      i += 1
    } else if is_ident_char(c) && c != '\\' {
      let mut j = i
      while j < len && is_ident_char(cu(selector, j)) {
        if cu(selector, j) == '\\' {
          j += 1
        }
        j += 1
      }
      let word = selector[i:j].to_owned()
      // A namespace prefix (`ns|tag`) or a numeric (an+b) is not a tag.
      let lower = word.to_lower()
      let in_part = parens.contains("::part")
      if custom_element_tags.contains(lower) &&
        !in_part &&
        cu(selector, j) != '|' {
        out.write_string(":is(\{lower}, marp-\{lower})")
      } else {
        out.write_string(word)
      }
      i = j
    } else {
      out.write_char(c.unsafe_to_char())
      i += 1
    }
  }
  out.to_string()
}

///|
/// marp-core `highlighter`: highlight.js with marp-core's language set.
fn highlighter(code : String, lang : String, _attrs : String) -> String {
  if lang == "" {
    return ""
  }
  @hljs.highlight(code, lang).unwrap_or("")
}
