// Ports of Marpit's markdown-it plugins (src/markdown/**).

///|
fn is_slide_open(t : @md.Token) -> Bool {
  t.meta.marpit_slide_element == Some(1)
}

///|
fn is_slide_close(t : @md.Token) -> Bool {
  t.meta.marpit_slide_element == Some(-1)
}

///|
fn meta_with_slide_element(v : Int32) -> @md.Meta {
  let m = @md.Meta::new()
  m.marpit_slide_element = Some(v)
  m
}

///|
fn dir_get(d : Directives?, key : String) -> Json? {
  match d {
    Some(m) => m.get(key)
    None => None
  }
}

///|
fn dir_truthy(d : Directives?, key : String) -> Bool {
  match dir_get(d, key) {
    Some(v) => js_truthy(v)
    None => false
  }
}

///|
fn dir_string(d : Directives?, key : String) -> String? {
  match dir_get(d, key) {
    Some(v) if js_truthy(v) => Some(js_string(v))
    _ => None
  }
}

///|
fn merge_into(target : Directives, src : Directives) -> Unit {
  for k, v in src {
    target[k] = v
  }
}

// --- markdown/slide.js ----------------------------------------------------

///|
fn plugin_slide(md : Marpit) -> Unit {
  md.rule_push("marpit_slide", fn(m, state) {
    if state.inline_mode {
      return
    }
    let groups = split_by(
      state.tokens,
      fn(t) { t.type_ == "hr" && t.level == 0 },
      keep_split_value=true,
    )
    let total = groups.length()
    let out = []
    for i, slide_tokens in groups {
      let first_hr = match slide_tokens.get(0) {
        Some(t) if t.type_ == "hr" => Some(t)
        _ => None
      }
      let map = match first_hr {
        Some(hr) => hr.map
        None =>
          for t in slide_tokens {
            if t.map is Some(_) {
              break t.map
            }
          } nobreak {
            None
          }
      }
      let open_meta = @md.Meta::new()
      open_meta.marpit_slide = Some(i)
      open_meta.marpit_slide_total = Some(total)
      open_meta.marpit_slide_element = Some(1)
      let close_meta = @md.Meta::new()
      close_meta.marpit_slide = Some(i)
      close_meta.marpit_slide_total = Some(total)
      close_meta.marpit_slide_element = Some(-1)
      let id = if m.options.anchor {
        match m.options.anchor_fn {
          Some(f) => Some(f(i))
          None => Some((i + 1).to_string())
        }
      } else {
        None
      }
      let body = if first_hr is Some(_) {
        slide_tokens[1:].to_owned()
      } else {
        slide_tokens
      }
      out.append(
        @md.wrap_tokens(
          "marpit_slide",
          "section",
          attrs=[("id", id)],
          open_meta~,
          close_meta~,
          open_block=true,
          close_block=true,
          open_map=map.unwrap_or((0, 1)),
          body,
        ),
      )
    }
    state.tokens = out
  })
}

// --- markdown/directives/parse.js ----------------------------------------

///|
fn Marpit::apply_custom_result(
  self : Marpit,
  props : Directives,
  global : Bool,
) -> Directives {
  let ret = Map([])
  for k, v in props {
    let builtin = if global {
      apply_builtin_global(k, v, fn(n) { self.theme_set.has(n) })
    } else {
      apply_builtin_local(k, v)
    }
    match builtin {
      Some(d) => merge_into(ret, d)
      None => ret[k] = v
    }
  }
  ret
}

///|
fn mark_as_parsed(t : @md.Token, kind : String) -> Unit {
  t.meta.marpit_comment_parsed = Some(kind)
}

///|
fn is_directive_comment(t : @md.Token) -> Bool {
  t.type_ == "marpit_comment" && t.meta.marpit_parsed_directives is Some(_)
}

///|
fn plugin_parse_directives(md : Marpit) -> Unit {
  md.rule_before("block", "marpit_directives_front_matter", fn(m, state) {
    m.front_matter = None
    if !state.inline_mode {
      m.last_global_directives = Map([])
    }
    if extract_front_matter(state.src) is Some((fm, rest)) {
      state.src = rest
      let loose = if m.options.loose_yaml {
        Some(m.custom_directive_keys())
      } else {
        None
      }
      m.front_matter = parse_yaml_directives(fm, loose)
    }
  })
  md.rule_after("inline", "marpit_directives_global_parse", fn(m, state) {
    if state.inline_mode {
      return
    }
    let globals : Directives = Map([])
    let apply = fn(obj : Directives) -> Bool {
      let mut recognized = false
      for key, value in obj {
        match apply_builtin_global(key, value, fn(n) { m.theme_set.has(n) }) {
          Some(d) => {
            recognized = true
            merge_into(globals, d)
          }
          None =>
            if m.custom_global.get(key) is Some(f) {
              recognized = true
              merge_into(globals, m.apply_custom_result(f(value), true))
            }
        }
      }
      recognized
    }
    if m.front_matter is Some(fm) {
      apply(fm) |> ignore
    }
    for t in state.tokens {
      if is_directive_comment(t) &&
        apply(t.meta.marpit_parsed_directives.unwrap()) {
        mark_as_parsed(t, "directive")
      } else if t.type_ == "inline" {
        for c in t.children.unwrap_or([]) {
          if is_directive_comment(c) &&
            apply(c.meta.marpit_parsed_directives.unwrap()) {
            mark_as_parsed(c, "directive")
          }
        }
      }
    }
    m.last_global_directives = globals
  })
  md.rule_after("marpit_slide", "marpit_directives_parse", fn(m, state) {
    if state.inline_mode {
      return
    }
    let slides = []
    let mut slide : @md.Token? = None
    let locals : Directives = Map([])
    let spot : Directives = Map([])
    let apply = fn(obj : Directives) -> Bool {
      let mut recognized = false
      for key, value in obj {
        match apply_builtin_local(key, value) {
          Some(d) => {
            recognized = true
            merge_into(locals, d)
          }
          None =>
            if m.custom_local.get(key) is Some(f) {
              recognized = true
              merge_into(locals, m.apply_custom_result(f(value), false))
            }
        }
        if key.has_prefix("_") {
          let spot_key = key[1:].to_owned()
          match apply_builtin_local(spot_key, value) {
            Some(d) => {
              recognized = true
              merge_into(spot, d)
            }
            None =>
              if m.custom_local.get(spot_key) is Some(f) {
                recognized = true
                merge_into(spot, m.apply_custom_result(f(value), false))
              }
          }
        }
      }
      recognized
    }
    if m.front_matter is Some(fm) {
      apply(fm) |> ignore
    }
    for t in state.tokens {
      if is_slide_open(t) {
        t.meta.marpit_directives = Some(Map([]))
        slides.push(t)
        slide = Some(t)
      } else if is_slide_close(t) {
        if slide is Some(s) {
          let d = s.meta.marpit_directives.unwrap_or(Map([]))
          merge_into(d, locals)
          merge_into(d, spot)
          s.meta.marpit_directives = Some(d)
        }
        spot.clear()
      } else if is_directive_comment(t) &&
        apply(t.meta.marpit_parsed_directives.unwrap()) {
        mark_as_parsed(t, "directive")
      } else if t.type_ == "inline" {
        for c in t.children.unwrap_or([]) {
          if is_directive_comment(c) &&
            apply(c.meta.marpit_parsed_directives.unwrap()) {
            mark_as_parsed(c, "directive")
          }
        }
      }
    }
    for s in slides {
      let d = s.meta.marpit_directives.unwrap_or(Map([]))
      merge_into(d, m.last_global_directives)
      s.meta.marpit_directives = Some(d)
    }
  })
}

// --- markdown/directives/apply.js ----------------------------------------

///|
fn plugin_apply_directives(md : Marpit) -> Unit {
  // Upstream takes this list when the plugin is installed, so custom
  // directives defined later (marp-core's `size`, marp-cli's `transition`,
  // metadata directives) are not mirrored into data attributes / CSS vars.
  let directive_names = md.custom_directive_keys() + builtin_directive_names()
  md.rule_after("marpit_directives_parse", "marpit_directives_apply", fn(
    m,
    state,
  ) {
    if state.inline_mode {
      return
    }
    let mut page = 0
    let for_total = []
    for t in state.tokens {
      let d = t.meta.marpit_directives
      if t.type_ == "marpit_slide_open" {
        match dir_get(d, "paginate") {
          Some(String("skip" | "hold")) => ()
          _ => page += 1
        }
      }
      guard d is Some(dirs) else { continue }
      let style = InlineStyle::new(init?=t.attr_get("style"))
      for dir, value in dirs {
        if directive_names.contains(dir) && js_truthy(value) {
          let kebab = kebab_case(dir)
          t.attr_set("data-\{kebab}", js_string(value))
          style.set("--\{kebab}", js_string(value)) |> ignore
        }
      }
      match dir_string(d, "lang") {
        Some(lang) => t.attr_set("lang", lang)
        None => if m.options.lang is Some(lang) { t.attr_set("lang", lang) }
      }
      if dir_string(d, "class") is Some(c) {
        t.attr_join("class", c)
      }
      if dir_string(d, "color") is Some(c) {
        style.set("color", c) |> ignore
      }
      if dir_string(d, "backgroundColor") is Some(c) {
        style.set("background-color", c).set("background-image", "none")
        |> ignore
      }
      if dir_string(d, "backgroundImage") is Some(img) {
        style
        .set("background-image", img)
        .set("background-position", "center")
        .set("background-repeat", "no-repeat")
        .set("background-size", "cover")
        |> ignore
        if dir_string(d, "backgroundPosition") is Some(v) {
          style.set("background-position", v) |> ignore
        }
        if dir_string(d, "backgroundRepeat") is Some(v) {
          style.set("background-repeat", v) |> ignore
        }
        if dir_string(d, "backgroundSize") is Some(v) {
          style.set("background-size", v) |> ignore
        }
      }
      if dir_truthy(d, "paginate") &&
        dir_get(d, "paginate") != Some(Json::string("skip")) {
        if page <= 0 {
          page = 1
        }
        t.attr_set("data-marpit-pagination", page.to_string())
        for_total.push(t)
      }
      if dir_string(d, "header") is Some(h) {
        t.meta.marpit_header = Some(h)
      }
      if dir_string(d, "footer") is Some(f) {
        t.meta.marpit_footer = Some(f)
      }
      let style_str = style.to_string()
      if style_str != "" {
        t.attr_set("style", style_str)
      }
    }
    for t in for_total {
      t.attr_set("data-marpit-pagination-total", page.to_string())
    }
  })
}

// --- markdown/header_and_footer.js ---------------------------------------

///|
fn plugin_header_and_footer(md : Marpit) -> Unit {
  md.rule_after("marpit_directives_apply", "marpit_header_and_footer", fn(
    m,
    state,
  ) raise {
    if state.inline_mode {
      return
    }
    let parsed : Map[String, Array[@md.Token]] = Map([])
    let get_parsed = fn(markdown : String) raise {
      match parsed.get(markdown) {
        Some(p) => p
        None => {
          let p = m.parse_inline(markdown)
          parsed[markdown] = p
          p
        }
      }
    }
    let marginal = fn(tag : String, markdown : String) raise {
      let close_meta = @md.Meta::new()
      @md.wrap_tokens(
        "marpit_\{tag}",
        tag,
        close_block=true,
        close_meta~,
        get_parsed(markdown).copy(),
      )
    }
    let mut current : @md.Token? = None
    let out = []
    for t in state.tokens {
      if t.type_ == "marpit_slide_open" {
        current = Some(t)
        out.push(t)
        if t.meta.marpit_header is Some(h) {
          out.append(marginal("header", h))
        }
      } else if t.type_ == "marpit_slide_close" {
        if current is Some(c) && c.meta.marpit_footer is Some(f) {
          out.append(marginal("footer", f))
        }
        out.push(t)
      } else {
        out.push(t)
      }
    }
    state.tokens = out
  })
}

// --- markdown/heading_divider.js -----------------------------------------

///|
fn plugin_heading_divider(md : Marpit) -> Unit {
  md.rule_before("marpit_slide", "marpit_heading_divider", fn(m, state) {
    let target = match m.last_global_directives.get("headingDivider") {
      Some(v) => v
      None => m.options.heading_divider
    }
    if state.inline_mode || target == Json::boolean(false) {
      return
    }
    let levels : Array[Int32] = match target {
      Number(n, ..) if n == n.floor() && n >= 1.0 && n <= 6.0 =>
        Array::makei(n.to_int(), fn(i) { i + 1 })
      Array(arr) =>
        arr.filter_map(fn(v) {
          match v {
            Number(n, ..) => Some(n.to_int())
            _ => None
          }
        })
      _ => return
    }
    let tags = levels.map(fn(i) { "h\{i}" })
    let split_fn = fn(t : @md.Token) {
      t.type_ == "heading_open" && tags.contains(t.tag)
    }
    let out : Array[@md.Token] = []
    for slide_tokens in split_by(state.tokens, split_fn, keep_split_value=true) {
      if slide_tokens.get(0) is Some(first) &&
        split_fn(first) &&
        out.iter().any(fn(t) { !t.hidden }) {
        let hr = @md.Token::new("hr", "", 0)
        hr.hidden = true
        hr.map = first.map
        out.push(hr)
      }
      out.append(slide_tokens)
    }
    state.tokens = out
  })
}

// --- markdown/slide_container.js, container.js ---------------------------

///|
fn wrap_with_element(
  type_ : String,
  e : Element,
  tokens : Array[@md.Token],
) -> Array[@md.Token] {
  @md.wrap_tokens(
    type_,
    e.tag,
    attrs=e.attrs.map(fn(a) { (a.0, Some(a.1)) }),
    tokens,
  )
}

///|
fn plugin_slide_container(md : Marpit) -> Unit {
  md.rule_push("marpit_slide_containers", fn(m, state) {
    if state.inline_mode || m.options.slide_container.is_empty() {
      return
    }
    let target = m.options.slide_container.rev()
    let out = []
    for tokens in split_by(state.tokens, is_slide_open, keep_split_value=true) {
      if tokens.length() > 0 {
        let mut wrapped = tokens
        for cont in target {
          wrapped = wrap_with_element("marpit_slide_containers", cont, wrapped)
        }
        out.append(wrapped)
      }
    }
    state.tokens = out
  })
}

///|
fn plugin_container(md : Marpit) -> Unit {
  md.rule_push("marpit_containers", fn(m, state) {
    if state.inline_mode {
      return
    }
    for cont in m.options.container.rev() {
      state.tokens = wrap_with_element("marpit_containers", cont, state.tokens)
    }
  })
}

// --- markdown/inline_svg.js -----------------------------------------------

///|
fn plugin_inline_svg(md : Marpit) -> Unit {
  md.rule_after("marpit_directives_parse", "marpit_inline_svg", fn(m, state) {
    if !m.inline_svg_options().enabled || state.inline_mode {
      return
    }
    let theme = m.theme_set.get(m.last_theme())
    let w = m.theme_set.get_theme_prop(theme, WidthPixel).unwrap_or("undefined")
    let h = m.theme_set
      .get_theme_prop(theme, HeightPixel)
      .unwrap_or("undefined")
    let out = []
    for tokens in split_by(state.tokens, is_slide_open, keep_split_value=true) {
      if tokens.length() > 0 {
        for t in tokens {
          if t.meta.marpit_slide_element is Some(_) {
            t.meta.marpit_slide_element = None
          }
        }
        out.append(
          @md.wrap_tokens(
            "marpit_inline_svg",
            "svg",
            attrs=[
              ("data-marpit-svg", Some("")),
              ("viewBox", Some("0 0 \{w} \{h}")),
            ],
            open_meta=meta_with_slide_element(1),
            close_meta=meta_with_slide_element(-1),
            @md.wrap_tokens(
              "marpit_inline_svg_content",
              "foreignObject",
              attrs=[("width", Some(w)), ("height", Some(h))],
              tokens,
            ),
          ),
        )
      }
    }
    state.tokens = out
  })
}

// --- markdown/image/parse.js, apply.js ---------------------------------------

///|
fn escape_filter_arg(target : String) -> String {
  let b = StringBuilder()
  for c in target {
    if c is ('\\' | ';' | ':' | '(' | ')') {
      b.write_string("\\\{c.to_int().to_string(radix=16)} ")
    } else {
      b.write_char(c)
    }
  }
  b.to_string()
}

///|
fn normalize_length(v : String) -> String {
  if re_test("^(\\d*\\.)?\\d+$", v) {
    v + "px"
  } else {
    v
  }
}

///|
let simple_filters : Array[(String, String)] = [
  ("blur", "10px"),
  ("brightness", "1.5"),
  ("contrast", "2"),
]

///|
let simple_filters_after : Array[(String, String)] = [
  ("grayscale", "1"),
  ("hue-rotate", "180deg"),
  ("invert", "1"),
  ("opacity", ".5"),
  ("saturate", "2"),
  ("sepia", "1"),
]

///|
/// Tries the option matchers in upstream order; returns true if consumed.
fn apply_image_option(img : @md.ImageMeta, content : String) -> Bool {
  if re_test("^(\\d*\\.)?\\d+%$", content) {
    img.size = Some(content)
    return true
  }
  let length = "((?:\\d*\\.)?\\d+(?:%|ch|cm|em|ex|in|mm|pc|pt|px)?|auto)$"
  if re_match("^w(?:idth)?:" + length, content) is Some(m) {
    img.width = Some(normalize_length(m[1].unwrap()))
    return true
  }
  if re_match("^h(?:eight)?:" + length, content) is Some(m) {
    img.height = Some(normalize_length(m[1].unwrap()))
    return true
  }
  let try_simple = fn(list : Array[(String, String)]) -> Bool {
    for f in list {
      let (name, def) = f
      if re_match("^" + name + "(?::(.+))?$", content) is Some(m) {
        img.filters.push((name, escape_filter_arg(m[1].unwrap_or(def))))
        return true
      }
    }
    false
  }
  if try_simple(simple_filters) {
    return true
  }
  if re_match("^drop-shadow(?::(.+?),(.+?)(?:,(.+?))?(?:,(.+?))?)?$", content)
    is Some(m) {
    let args = []
    for arg in m[1:] {
      if arg is Some(arg) && arg != "" {
        match
          re_match(
            "^(rgba?|hsla?|hwb|(?:ok)?(?:lab|lch)|color)\\((.*)\\)$", arg,
          ) {
          Some(cf) =>
            args.push("\{cf[1].unwrap()}(\{escape_filter_arg(cf[2].unwrap())})")
          None => args.push(escape_filter_arg(arg))
        }
      }
    }
    img.filters.push(
      (
        "drop-shadow",
        if args.is_empty() {
          "0 5px 10px rgba(0,0,0,.4)"
        } else {
          args.join(" ")
        },
      ),
    )
    return true
  }
  try_simple(simple_filters_after)
}

///|
fn parse_image_tokens(_m : Marpit, tokens : Array[@md.Token]) -> Unit {
  for t in tokens {
    guard t.type_ == "image" else { continue }
    // content.split(/(\s+)/) keeping the separators as `leading`.
    let parts = re_split_keep("\\s+", t.content)
    let options = []
    let mut idx = 0
    let mut leading = ""
    for i, opt in parts {
      if i % 2 == 0 && opt.length() > 0 {
        idx += leading.length()
        options.push(@md.ImageOption::{
          content: opt,
          index: idx,
          leading,
          consumed: false,
        })
        leading = ""
        idx += opt.length()
      } else {
        leading = leading + opt
      }
    }
    let url = t.attr_get("src").unwrap_or("")
    let img = match t.meta.marpit_image {
      Some(i) => {
        i.url = url
        i.options = options
        i
      }
      None => {
        let i = @md.ImageMeta::new(url)
        i.options = options
        i
      }
    }
    t.meta.marpit_image = Some(img)
    for opt in options {
      if !opt.consumed && apply_image_option(img, opt.content) {
        opt.consumed = true
      }
    }
  }
}

///|
fn apply_image_tokens(_m : Marpit, tokens : Array[@md.Token]) -> Unit {
  for t in tokens {
    guard t.type_ == "image" && t.meta.marpit_image is Some(img) else {
      continue
    }
    let style = InlineStyle::new(init?=t.attr_get("style"))
    if img.width is Some(w) && !w.has_suffix("%") {
      style.set("width", w) |> ignore
    }
    if img.height is Some(h) && !h.has_suffix("%") {
      style.set("height", h) |> ignore
    }
    if img.filters.length() > 0 {
      let f = img.filters.map(fn(p) { "\{p.0}(\{p.1})" }).join(" ")
      img.filter = Some(f)
      style.set("filter", f) |> ignore
    }
    let s = style.to_string()
    if s != "" {
      t.attr_set("style", s)
    }
  }
}

///|
fn plugin_image(md : Marpit) -> Unit {
  md.inline_rule_push("marpit_parse_image", fn(m, ts) {
    parse_image_tokens(m, ts)
  })
  md.inline_rule_push("marpit_apply_image", fn(m, ts) {
    apply_image_tokens(m, ts)
  })
}

///|
/// The `md.core.process` wrapper of image/parse.js: re-parse alt text after
/// options have been consumed.
fn finalize_image_alts(m : Marpit, tokens : Array[@md.Token]) -> Unit raise {
  for t in tokens {
    if t.type_ == "inline" {
      finalize_image_alts(m, t.children.unwrap_or([]))
    }
    guard t.type_ == "image" && t.meta.marpit_image is Some(img) else {
      continue
    }
    let updated = StringBuilder()
    let mut consumed = false
    for opt in img.options {
      if opt.consumed {
        consumed = true
      } else {
        updated.write_string(opt.leading + opt.content)
      }
    }
    if consumed {
      t.children = Some(
        @md.parse_inline(
          updated.to_string().trim_start().to_owned(),
          linkify=false,
        ),
      )
    }
  }
}

// --- markdown/background_image/*.js ----------------------------------------

///|
fn parse_background_tokens(_m : Marpit, tokens : Array[@md.Token]) -> Unit {
  for t in tokens {
    guard t.type_ == "image" && t.meta.marpit_image is Some(img) else {
      continue
    }
    guard img.options.iter().any(fn(o) { !o.consumed && o.content == "bg" }) else {
      continue
    }
    img.background = true
    t.hidden = true
    for opt in img.options {
      if opt.consumed {
        continue
      }
      let mut consumed = false
      if opt.content == "bg" {
        consumed = true
      }
      match opt.content {
        "auto" | "contain" | "cover" => {
          img.background_size = Some(opt.content)
          consumed = true
        }
        "fit" => {
          img.background_size = Some("contain")
          consumed = true
        }
        _ => ()
      }
      if re_match("^(left|right)(?::((?:\\d*\\.)?\\d+%))?$", opt.content)
        is Some(mt) {
        img.background_split = mt[1]
        img.background_split_size = mt[2]
        consumed = true
      }
      if opt.content == "vertical" || opt.content == "horizontal" {
        img.background_direction = Some(opt.content)
        consumed = true
      }
      if consumed {
        opt.consumed = true
      }
    }
  }
}

///|
fn plugin_background_image(md : Marpit) -> Unit {
  // ruler2.after('marpit_parse_image', ...)
  let idx = md.inline_rules
    .search_by(fn(r) { r.name == "marpit_parse_image" })
    .unwrap()
  md.inline_rules.insert(idx + 1, {
    name: "marpit_background_image",
    f: fn(m, ts) { parse_background_tokens(m, ts) },
  })
  md.rule_after("marpit_inline_svg", "marpit_apply_background_image", fn(
    _m,
    state,
  ) {
    if state.inline_mode {
      return
    }
    let mut open : @md.Token? = None
    let mut svg_content : @md.Token? = None
    let mut images : Array[@md.BackgroundImage] = []
    let mut direction : String? = None
    let mut split : String? = None
    let mut split_size : String? = None
    for tb in state.tokens {
      if tb.type_ == "marpit_slide_open" {
        open = Some(tb)
      }
      if tb.type_ == "marpit_inline_svg_content_open" {
        svg_content = Some(tb)
      }
      if tb.type_ == "marpit_slide_close" {
        if images.length() > 0 && open is Some(o) {
          match svg_content {
            Some(sc) =>
              sc.meta.marpit_background = Some({
                direction,
                height: sc.attr_get("height"),
                images,
                open: o,
                split,
                split_size,
                width: sc.attr_get("width"),
              })
            None => {
              let img = images[images.length() - 1]
              let d = o.meta.marpit_directives.unwrap_or(Map([]))
              d["backgroundImage"] = Json::string("url(\"\{img.url}\")")
              if img.size is Some(s) {
                d["backgroundSize"] = Json::string(s)
              }
              o.meta.marpit_directives = Some(d)
            }
          }
        }
        open = None
        svg_content = None
        images = []
        direction = None
        split = None
        split_size = None
      }
      if open is Some(_) && tb.type_ == "inline" {
        for t in tb.children.unwrap_or([]) {
          guard t.type_ == "image" && t.meta.marpit_image is Some(img) else {
            continue
          }
          if img.background && img.url.trim().length() > 0 {
            let alt = StringBuilder()
            for opt in img.options {
              if !opt.consumed {
                alt.write_string(opt.leading + opt.content)
              }
            }
            let s = match img.size {
              Some(s) => Some(s)
              None => img.background_size
            }
            let size = if !(s == Some("contain") || s == Some("cover")) &&
              (img.width is Some(_) || img.height is Some(_)) {
              let w = img.width.unwrap_or_else(fn() { s.unwrap_or("auto") })
              let h = img.height.unwrap_or_else(fn() { s.unwrap_or("auto") })
              Some("\{w} \{h}")
            } else {
              s
            }
            images.push({
              filter: img.filter,
              height: img.height,
              size,
              url: img.url,
              width: img.width,
              alt: alt.to_string().trim_start().to_owned(),
            })
          }
          if img.background_direction is Some(d) {
            direction = Some(d)
          }
          if img.background_split is Some(s) {
            split = Some(s)
          }
          if img.background_split_size is Some(s) {
            split_size = Some(s)
          }
        }
      }
    }
  })
  md.rule_after("marpit_directives_apply", "marpit_advanced_background", fn(
    _m,
    state,
  ) {
    let mut current : @md.Token? = None
    let out = []
    for t in state.tokens {
      if t.type_ == "marpit_inline_svg_content_open" &&
        t.meta.marpit_background is Some(bg) {
        current = Some(t)
        let open = bg.open
        open.attr_set("data-marpit-advanced-background", "content")
        let direction = bg.direction.unwrap_or("horizontal")
        if bg.split is Some(side) {
          open.attr_set("data-marpit-advanced-background-split", side)
          let size = bg.split_size.unwrap_or("50%")
          let num = @string.parse_double(size[:size.length() - 1]) catch {
            _ => 50.0
          }
          t.attr_set("width", "\{js_number_string(100.0 - num)}%")
          if side == "left" {
            t.attr_set("x", size)
          }
          let style = InlineStyle::new(init?=open.attr_get("style"))
          style.set("--marpit-advanced-background-split", size) |> ignore
          open.attr_set("style", style.to_string())
        }
        let image_tokens = []
        for img in bg.images {
          let style = InlineStyle::from_pairs([
            ("background-image", "url(\"\{img.url}\")"),
          ])
          if img.size is Some(s) {
            style.set("background-size", s) |> ignore
          }
          if img.filter is Some(f) {
            style.set("filter", f) |> ignore
          }
          let meta = @md.Meta::new()
          meta.marpit_background_alt = Some(img.alt)
          image_tokens.append(
            @md.wrap_tokens(
              "marpit_advanced_background_image",
              "figure",
              attrs=[("style", Some(style.to_string()))],
              open_meta=meta,
              [],
            ),
          )
        }
        let section_attrs : Array[(String, String?)] = open.attrs.map(fn(a) {
          (a.0, Some(a.1))
        })
        override_attr(section_attrs, "id", None)
        override_attr(
          section_attrs,
          "data-marpit-advanced-background",
          Some("background"),
        )
        out.append(
          @md.wrap_tokens(
            "marpit_advanced_background_foreign_object",
            "foreignObject",
            attrs=[("width", bg.width), ("height", bg.height)],
            @md.wrap_tokens(
              "marpit_advanced_background_section",
              "section",
              attrs=section_attrs,
              @md.wrap_tokens(
                "marpit_advanced_background_image_container",
                "div",
                attrs=[
                  ("data-marpit-advanced-background-container", Some("true")),
                  ("data-marpit-advanced-background-direction", Some(direction)),
                ],
                image_tokens,
              ),
            ),
          ),
        )
        out.push(t)
      } else if current is Some(c) &&
        t.type_ == "marpit_inline_svg_content_close" {
        let bg = c.meta.marpit_background.unwrap()
        let open = bg.open
        let style = InlineStyle::new()
        if dir_string(open.meta.marpit_directives, "color") is Some(color) {
          style.set("color", color) |> ignore
        }
        let section_attrs : Array[(String, String?)] = open.attrs.map(fn(a) {
          (a.0, Some(a.1))
        })
        override_attr(section_attrs, "id", None)
        override_attr(section_attrs, "style", Some(style.to_string()))
        override_attr(
          section_attrs,
          "data-marpit-advanced-background",
          Some("pseudo"),
        )
        out.push(t)
        out.append(
          @md.wrap_tokens(
            "marpit_advanced_background_foreign_object",
            "foreignObject",
            attrs=[
              ("width", bg.width),
              ("height", bg.height),
              ("data-marpit-advanced-background", Some("pseudo")),
            ],
            @md.wrap_tokens(
              "marpit_advanced_pseudo_section",
              "section",
              attrs=section_attrs,
              [],
            ),
          ),
        )
        current = None
      } else {
        out.push(t)
      }
    }
    state.tokens = out
  })
}

///|
/// `{ ...attrs, [key]: value }`: replaces in place or appends.
fn override_attr(
  attrs : Array[(String, String?)],
  key : String,
  value : String?,
) -> Unit {
  for i, a in attrs {
    if a.0 == key {
      attrs[i] = (key, value)
      return
    }
  }
  attrs.push((key, value))
}

// --- markdown/sweep.js ---------------------------------------------------

///|
fn is_blank(s : String) -> Bool {
  s.trim().length() == 0
}

///|
fn plugin_sweep(md : Marpit) -> Unit {
  md.rule_after("inline", "marpit_sweep", fn(_m, state) {
    if state.inline_mode {
      return
    }
    for t in state.tokens {
      if (t.type_ == "html_block" && is_blank(t.content)) ||
        (
          t.type_ == "inline" &&
          t.children
          .unwrap_or([])
          .iter()
          .filter(fn(c) { !(c.hidden || c.type_ == "softbreak") })
          .all(fn(c) { c.type_ == "text" && is_blank(c.content) })
        ) {
        t.hidden = true
      }
    }
  })
  md.rule_push("marpit_sweep_paragraph", fn(_m, state) {
    if state.inline_mode {
      return
    }
    let open : Array[(@md.Token, Array[@md.Token])] = []
    for t in state.tokens {
      if t.type_ == "inline" && t.hidden {
        t.type_ = "marpit_hidden_inline"
      } else if t.type_ == "paragraph_open" {
        open.push((t, []))
      } else if t.type_ == "paragraph_close" {
        if open.pop() is Some((o, inner)) &&
          inner.iter().all(fn(x) { x.hidden }) {
          o.hidden = true
          t.hidden = true
        }
      } else if open.last() is Some((_, inner)) {
        inner.push(t)
      }
    }
  })
}

// --- markdown/style/assign.js --------------------------------------------

///|
fn scope_attr(key : String) -> String {
  "data-marpit-scope-\{key}"
}

///|
fn inject_scope(
  node : @css.Node,
  key : String,
  keyframes : Array[String],
) -> Unit {
  match node.kind {
    AtRule =>
      if node.name == "keyframes" && node.params != "" {
        if !keyframes.contains(node.params) {
          keyframes.push(node.params)
        }
        node.params = node.params + "-" + key
      } else if node.name == "media" || node.name == "supports" {
        node.each(fn(n) { inject_scope(n, key, keyframes) })
      }
    Rule =>
      node.set_selectors(
        node
        .selectors()
        .map(fn(s) {
          let inject = if starts_with_ident(s, "section") {
            s[7:].to_owned()
          } else {
            " " + s
          }
          "section[\{scope_attr(key)}]\{inject}"
        }),
      )
    _ => ()
  }
}

///|
/// `value.replace(/\b(kf1|kf2)(?!\()\b/, kf => kf + '-' + key)` (first only).
fn scope_keyframe_name(
  value : String,
  keyframes : Array[String],
  key : String,
) -> String {
  let len = value.length()
  for i in 0..<len {
    let before = is_word_code(code_at(value, i - 1))
    for kf in keyframes {
      guard kf.length() > 0 && value[i:].has_prefix(kf) else { continue }
      // \b at the start
      if before == is_word_code(code_at(value, i)) {
        continue
      }
      let end = i + kf.length()
      if code_at(value, end) == '('.to_int() {
        continue
      }
      if is_word_code(code_at(value, end - 1)) ==
        is_word_code(code_at(value, end)) {
        continue
      }
      return value[:end].to_owned() + "-" + key + value[end:].to_owned()
    }
  }
  value
}

///|
fn plugin_style_assign(md : Marpit) -> Unit {
  md.rule_after("marpit_slide", "marpit_style_assign", fn(m, state) {
    if state.inline_mode {
      return
    }
    m.last_styles = match m.last_global_directives.get("style") {
      Some(v) if js_truthy(v) => [js_string(v)]
      _ => []
    }
    let mut current : @md.Token? = None
    for t in state.tokens {
      if is_slide_open(t) {
        current = Some(t)
      } else if is_slide_close(t) {
        if current is Some(c) && c.meta.marpit_scoped_styles is Some(scoped) {
          scoped.styles = scoped.styles.map(fn(style) {
            if scoped.keyframe_set.is_empty() {
              return style
            }
            let root = @css.parse(style) catch { _ => return style }
            root.walk_decls_by(
              fn(p) { p == "animation" || p == "animation-name" },
              fn(decl) {
                decl.value = scope_keyframe_name(
                  decl.value,
                  scoped.keyframe_set,
                  scoped.key,
                )
              },
            )
            root.to_string()
          })
          m.last_styles.append(scoped.styles)
        }
        current = None
      } else if t.type_ == "marpit_style" {
        match current {
          Some(c) if t.meta.marpit_style_scoped => {
            let scoped = match c.meta.marpit_scoped_styles {
              Some(s) => s
              None => {
                let key = m.generate_uniq_key()
                c.attr_set(scope_attr(key), "")
                let s : @md.ScopedStyle = { key, keyframe_set: [], styles: [], }
                c.meta.marpit_scoped_styles = Some(s)
                s
              }
            }
            let root = @css.parse(t.content) catch { _ => continue }
            root.each(fn(n) { inject_scope(n, scoped.key, scoped.keyframe_set) })
            scoped.styles.push(root.to_string())
          }
          _ => if t.content != "" { m.last_styles.push(t.content) }
        }
      }
    }
  })
}

// --- markdown/fragment.js --------------------------------------------------

///|
fn plugin_fragment(md : Marpit) -> Unit {
  md.rule_after("marpit_directives_parse", "marpit_fragment", fn(_m, state) {
    if state.inline_mode {
      return
    }
    for t in state.tokens {
      if t.type_ == "list_item_open" && (t.markup == "*" || t.markup == ")") {
        t.meta.marpit_fragment = Some(0)
      }
    }
  })
  md.rule_after("marpit_fragment", "marpit_apply_fragment", fn(_m, state) {
    if state.inline_mode {
      return
    }
    let mut slide : @md.Token? = None
    let mut count = 0
    for t in state.tokens {
      if is_slide_open(t) {
        slide = Some(t)
        count = 0
      } else if is_slide_close(t) {
        if slide is Some(s) && count > 0 {
          s.attr_set("data-marpit-fragments", count.to_string())
        }
      } else if t.meta.marpit_fragment is Some(_) {
        count += 1
        t.meta.marpit_fragment = Some(count)
        t.attr_set("data-marpit-fragment", count.to_string())
      }
    }
  })
}

// --- markdown/collect.js ---------------------------------------------------

///|
fn plugin_collect(md : Marpit) -> Unit {
  md.rule_push("marpit_collect", fn(m, state) {
    if state.inline_mode {
      return
    }
    m.last_comments = []
    m.last_slide_tokens = []
    let mut current : Int32? = None
    let mut page = -1
    let collect_comment = fn(t : @md.Token) {
      if current is Some(c) && t.meta.marpit_comment_parsed is None {
        m.last_comments[c].push(t.content)
      }
    }
    for t in state.tokens {
      if is_slide_open(t) {
        page += 1
        current = Some(page)
        if m.last_slide_tokens.length() <= page {
          m.last_slide_tokens.push([t])
          m.last_comments.push([])
        }
      } else if is_slide_close(t) {
        if current is Some(c) {
          m.last_slide_tokens[c].push(t)
        }
        current = None
      } else {
        if current is Some(c) {
          m.last_slide_tokens[c].push(t)
        }
        if t.type_ == "marpit_comment" {
          collect_comment(t)
        } else if t.type_ == "inline" {
          for c in t.children.unwrap_or([]) {
            if c.type_ == "marpit_comment" {
              collect_comment(c)
            }
          }
        }
      }
    }
  })
}
