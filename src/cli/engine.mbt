// marp-cli's engine plugins (src/engine/*.ts) and `Converter#generateEngine`.

///|
/// Global directives overridden by CLI options (`ConverterOption.globalDirectives`).
pub(all) struct GlobalDirectives {
  author : String?
  description : String?
  image : String?
  keywords : Array[String]?
  theme : String?
  title : String?
  url : String?
}

///|
pub fn GlobalDirectives::empty() -> GlobalDirectives {
  {
    author: None,
    description: None,
    image: None,
    keywords: None,
    theme: None,
    title: None,
    url: None,
  }
}

///|
/// `keywordsAsArray`.
pub fn keywords_as_array(keywords : Json) -> Array[String]? {
  let kws : Array[Json] = match keywords {
    Array(a) => a
    String(s) =>
      s
      .split(",")
      .map(fn(k) {
        Json::string(
          @marpit.js_string(Json::string(k.to_owned())).trim().to_owned(),
        )
      })
      .collect()
    _ => return None
  }
  let out = []
  for kw in kws {
    if kw is String(s) && s != "" && !out.contains(s) {
      out.push(s)
    }
  }
  if out.is_empty() {
    None
  } else {
    Some(out)
  }
}

///|
/// `detectTitle`.
fn detect_title(tokens : Array[@md.Token]) -> String? {
  let mut best_level = 0x7FFFFFFF
  let mut best : String? = None
  for i, token in tokens {
    if token.type_ == "heading_open" && !token.hidden {
      let tag = token.tag.to_lower()
      if tag.length() == 2 &&
        tag.has_prefix("h") &&
        tag.code_unit_at(1) >= '1' &&
        tag.code_unit_at(1) <= '6' {
        let level = tag.code_unit_at(1).to_int() - '0'
        if tokens.get(i + 1) is Some(next) &&
          next.type_ == "inline" &&
          level < best_level {
          best_level = level
          best = Some(next.content.trim().to_owned())
        }
      }
    }
  }
  best
}

///|
/// Information collected by the `marp_cli_info` rule (`EngineInfo`).
pub(all) struct EngineInfo {
  mut meta : TemplateMeta
  mut theme : String?
  mut length : Int32
  mut size : (Double, Double)
  mut transition_style : String?
}

///|
fn json_string_opt(d : @marpit.Directives, key : String) -> String? {
  match d.get(key) {
    Some(String(s)) => Some(s)
    _ => None
  }
}

///|
fn apply_meta_plugin(marpit : @marpit.Marpit) -> Unit {
  let string_directive = fn(key : String) {
    fn(v : Json) -> @marpit.Directives {
      match v {
        String(_) => Map([(key, v)])
        _ => Map([])
      }
    }
  }
  marpit.custom_global["author"] = string_directive("marpCLIAuthor")
  marpit.custom_global["description"] = string_directive("marpCLIDescription")
  marpit.custom_global["image"] = string_directive("marpCLIImage")
  marpit.custom_global["keywords"] = fn(v) {
    match keywords_as_array(v) {
      Some(k) => Map([("marpCLIKeywords", Json::array(k.map(Json::string)))])
      None => Map([])
    }
  }
  marpit.custom_global["title"] = string_directive("marpCLITitle")
  marpit.custom_global["url"] = fn(v) {
    match v {
      Array(_) => Map([])
      String(s) if s != "" && !is_valid_url(s) => {
        warn("Specified canonical URL is ignored since invalid URL: \{s}")
        Map([])
      }
      String("") | Null => Map([])
      _ => Map([("marpCLIURL", v)])
    }
  }
  marpit.rule_after(
    "marpit_directives_global_parse",
    "marp_cli_meta_title_detection",
    fn(m, state) {
      if state.inline_mode {
        return
      }
      if !m.last_global_directives.contains("marpCLITitle") &&
        detect_title(state.tokens) is Some(t) &&
        t != "" {
        m.last_global_directives["marpCLITitle"] = Json::string(t)
      }
    },
  )
}

///|
/// A loose check equivalent to `new URL(v)` succeeding: an absolute URL with
/// a scheme.
fn is_valid_url(s : String) -> Bool {
  guard s.find(":") is Some(i) && i > 0 else { return false }
  let scheme = s[:i]
  let first = scheme.code_unit_at(0)
  guard (first >= 'a' && first <= 'z') || (first >= 'A' && first <= 'Z') else {
    return false
  }
  for c in scheme {
    if !((c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') ||
      (c >= '0' && c <= '9') ||
      c is ('+' | '-' | '.')) {
      return false
    }
  }
  let rest = s[i + 1:]
  if scheme.to_lower() is ("http" | "https" | "ftp" | "ws" | "wss") {
    // special schemes need a host
    let host = rest.trim_start(chars="/")
    return host.length() > 0
  }
  true
}

///|
fn apply_info_plugin(marpit : @marpit.Marpit, info : EngineInfo) -> Unit {
  marpit.rule_push("marp_cli_info", fn(m, state) {
    if state.inline_mode {
      return
    }
    let g = m.last_global_directives
    let ts = m.theme_set
    let theme = match g.get("theme") {
      Some(String(t)) if t != "" => Some(t)
      _ =>
        match ts.default {
          Some(d) => d.name
          None => None
        }
    }
    let lang = match g.get("lang") {
      Some(String(l)) if l != "" => Some(l)
      _ => m.options.lang
    }
    let keywords = match g.get("marpCLIKeywords") {
      Some(Array(a)) =>
        Some(
          a.filter_map(fn(k) {
            match k {
              String(s) => Some(s)
              _ => None
            }
          }),
        )
      _ => None
    }
    info.meta = {
      author: json_string_opt(g, "marpCLIAuthor"),
      description: json_string_opt(g, "marpCLIDescription"),
      image: json_string_opt(g, "marpCLIImage"),
      keywords,
      lang,
      title: json_string_opt(g, "marpCLITitle"),
      url: json_string_opt(g, "marpCLIURL"),
    }
    info.theme = theme
    let t = ts.get(theme)
    let parse = fn(v : String?) {
      match v {
        Some(s) => @string.parse_double(s) catch { _ => 0.0 }
        None => 0.0
      }
    }
    info.size = (
      parse(ts.get_theme_prop(t, WidthPixel)),
      parse(ts.get_theme_prop(t, HeightPixel)),
    )
    let mut length = 0
    for token in state.tokens {
      if token.meta.marpit_slide_element == Some(1) {
        length += 1
      }
    }
    info.length = length
  })
}

///|
/// `generateOverrideGlobalDirectivesPlugin`.
fn apply_override_global_directives(
  marpit : @marpit.Marpit,
  directives : GlobalDirectives,
) -> Unit {
  let entries : Array[(String, Json)] = []
  let push = fn(key : String, v : String?) {
    if v is Some(s) {
      entries.push((key, Json::string(s)))
    }
  }
  push("author", directives.author)
  push("description", directives.description)
  push("image", directives.image)
  if directives.keywords is Some(k) {
    entries.push(("keywords", Json::array(k.map(Json::string))))
  }
  push("theme", directives.theme)
  push("title", directives.title)
  push("url", directives.url)
  marpit.rule_after("inline", "marp_cli_override_global_directives", fn(
    _,
    state,
  ) {
    if state.inline_mode {
      return
    }
    for e in entries {
      let (key, value) = e
      let kv = "\{key}: \{js_value_string(value)}"
      let t = @md.Token::new("marpit_comment", "", 0)
      t.hidden = true
      t.content = kv
      t.markup = "<!-- \{kv} -->"
      t.meta.marpit_parsed_directives = Some(Map([(key, value)]))
      t.meta.marpit_comment_parsed = Some(
        "marp-cli-overridden-global-directives",
      )
      state.tokens.push(t)
    }
  })
}

///|
/// JavaScript's `${value}` for a string or an array of strings.
fn js_value_string(v : Json) -> String {
  match v {
    Array(a) => a.map(js_value_string).join(",")
    _ => @marpit.js_string(v)
  }
}

///|
/// `/^marp-(?:(?:outgoing|incoming)-)?transition-(?:backward-)?(.+)$/`
fn match_transition_keyframe(name : String) -> String? {
  guard name.has_prefix("marp-") else { return None }
  let mut rest = name[5:].to_owned()
  if rest.has_prefix("outgoing-") {
    rest = rest[9:].to_owned()
  } else if rest.has_prefix("incoming-") {
    rest = rest[9:].to_owned()
  }
  guard rest.has_prefix("transition-") else { return None }
  rest = rest[11:].to_owned()
  if rest.has_prefix("backward-") && rest.length() > 9 {
    rest = rest[9:].to_owned()
  }
  if rest == "" {
    None
  } else {
    Some(rest)
  }
}

///|
/// `transitionPlugin` of the bespoke template.
fn apply_transition_plugin(marpit : @marpit.Marpit, info : EngineInfo) -> Unit {
  marpit.custom_local["transition"] = fn(v) {
    match v {
      String(s) => {
        let parts = s
          .trim()
          .split(" ")
          .flat_map(fn(p) { p.split("\t") })
          .filter(fn(p) { p != "" })
          .map(fn(p) { p.to_owned() })
          .collect()
        let name = parts.get(0).unwrap_or("")
        let obj : Map[String, Json] = Map([("name", Json::string(name))])
        if parts.get(1) is Some(d) {
          obj["duration"] = Json::string(d)
        }
        Map([("transition", Json::object(obj))])
      }
      _ => Map([])
    }
  }
  marpit.rule_after("marpit_directives_apply", "marp_cli_transition", fn(
    _,
    state,
  ) {
    if state.inline_mode {
      return
    }
    let styles : Array[(String, String)] = []
    let mut previous_back : String? = None
    for token in state.tokens {
      if token.type_ == "marpit_slide_open" && previous_back is Some(back) {
        token.attr_set("data-transition-back", back)
        previous_back = None
      }
      guard token.meta.marpit_directives is Some(d) &&
        d.get("transition") is Some(Object(t)) &&
        t.get("name") is Some(String(name)) else {
        continue
      }
      let mut name = name
      let duration = match t.get("duration") {
        Some(String(s)) => Some(s)
        _ => None
      }
      let mut fallback : Bool? = None
      if builtin_transitions.get(name) is Some(style) {
        if !styles.iter().any(fn(s) { s.0 == name }) {
          styles.push((name, style))
        }
        fallback = Some(true)
      }
      if token.meta.marpit_scoped_styles is Some(scoped) {
        for keyframe in scoped.keyframe_set {
          if match_transition_keyframe(keyframe) == Some(name) {
            name = "\{name}-\{scoped.key}"
            fallback = Some(false)
            break
          }
        }
      }
      let obj : Map[String, Json] = Map([("name", Json::string(name))])
      if duration is Some(d) {
        obj["duration"] = Json::string(d)
      }
      if fallback is Some(f) {
        obj["builtinFallback"] = Json::boolean(f)
      }
      let json = Json::object(obj).stringify()
      token.attr_set("data-transition", json)
      previous_back = Some(json)
    }
    info.transition_style = Some(styles.map(fn(s) { s.1 }).join(""))
  })
}

///|
/// Options for building an engine (`generateEngine`).
pub(all) struct EngineOptions {
  /// `html` of the converter (CLI `--html` or config).
  html : @core.HTMLOption?
  lang : String?
  /// Marp Core options from the config file (`options`).
  base : @core.MarpOptions
  global_directives : GlobalDirectives
  themes : Array[(String, String)]
  /// Marks headings for PDF outlines (`pdfOutlinePlugin`).
  pdf_outline : Bool
}

///|
pub(all) enum TemplateKind {
  Bare
  Bespoke(BespokeOptions)
}

///|
/// Builds an engine for the template and renders `markdown`.
pub fn render_with_engine(
  opts : EngineOptions,
  template : TemplateKind,
  markdown : String,
) -> Rendered raise {
  let base = opts.base
  let container : Array[@marpit.Element] = match template {
    Bare => []
    Bespoke(_) => [{ tag: "div", attrs: [("id", ":$p")], }]
  }
  let marp_opts : @core.MarpOptions = {
    ..base,
    marpit: {
      ..base.marpit,
      lang: match opts.lang {
        Some(l) => Some(l)
        None => base.marpit.lang
      },
      container,
      slide_container: [],
      inline_svg: { ..base.marpit.inline_svg, enabled: true, },
    },
    html: match opts.html {
      Some(h) => h
      None => base.html
    },
  }
  let marp = @core.Marp::new(options=marp_opts)
  let marpit = marp.marpit
  let info : EngineInfo = {
    meta: {
      author: None,
      description: None,
      image: None,
      keywords: None,
      title: None,
      url: None,
      lang: None,
    },
    theme: None,
    length: 0,
    size: (0.0, 0.0),
    transition_style: None,
  }
  apply_meta_plugin(marpit)
  apply_info_plugin(marpit, info)
  for t in opts.themes {
    let (file, css) = t
    try marpit.theme_set.add(css) |> ignore catch {
      e => warn("Cannot register theme CSS: \{file} (\{e})")
    }
  }
  apply_override_global_directives(marpit, opts.global_directives)
  if template is Bespoke(b) && b.transition {
    apply_transition_plugin(marpit, info)
  }
  let md = if markdown.has_prefix("\u{FEFF}") {
    markdown[1:].to_owned()
  } else {
    markdown
  }
  let outline : Array[OutlinePage] = []
  if opts.pdf_outline {
    apply_pdf_outline_plugin(marpit, outline)
  }
  let r = marp.render(md)
  {
    html: r.html,
    css: r.css,
    comments: r.comments,
    meta: info.meta,
    length: info.length,
    size: info.size,
    transition_style: info.transition_style,
    outline: if opts.pdf_outline {
      Some(outline)
    } else {
      None
    },
  }
}

///|
/// Renders the whole HTML document with the template.
pub fn convert_html(
  opts : EngineOptions,
  template : TemplateKind,
  markdown : String,
  base? : String,
  notify_ws? : String,
) -> (String, Rendered) raise {
  let rendered = render_with_engine(opts, template, markdown)
  let html = match template {
    Bare => render_bare(rendered, base?, notify_ws?)
    Bespoke(b) => render_bespoke(rendered, b, base?, notify_ws?)
  }
  (html, rendered)
}

///|
/// `convertFileToNotes`: `None` when the deck has no notes.
pub fn notes_text(comments : Array[Array[String]]) -> String? {
  if comments.iter().all(fn(c) { c.is_empty() }) {
    return None
  }
  Some(comments.map(fn(c) { c.join("\n\n") }).join("\n\n---\n\n"))
}
