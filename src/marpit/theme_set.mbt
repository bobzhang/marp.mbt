// Port of theme_set.js and the PostCSS plugins used by `ThemeSet::pack`.

///|
pub(all) struct InlineSVGOptions {
  enabled : Bool
  backdrop_selector : Bool
}

///|
pub(all) enum ContainerQuery {
  Off
  On
  Names(Array[String])
}

///|
pub(all) struct PackOptions {
  after : String?
  before : String?
  containers : Array[Element]
  container_query : ContainerQuery
  inline_svg : InlineSVGOptions
  printable : Bool
}

///|
pub fn PackOptions::default() -> PackOptions {
  {
    after: None,
    before: None,
    containers: [],
    container_query: Off,
    inline_svg: { enabled: false, backdrop_selector: true, },
    printable: false,
  }
}

///|
pub(all) struct ThemeSet {
  themes : Map[String, Theme]
  mut default : Theme?
  meta_type : Map[String, Bool]
  css_nesting : Bool
  /// Extra PostCSS-like plugins run at the end of `pack` (`ThemeSet#use`).
  plugins : Array[(@css.Node) -> Unit raise]
}

///|
pub fn ThemeSet::new(css_nesting~ : Bool = false) -> ThemeSet {
  {
    themes: Map([]),
    default: None,
    meta_type: Map([]),
    css_nesting,
    plugins: [],
  }
}

///|
pub fn ThemeSet::size(self : ThemeSet) -> Int32 {
  self.themes.length()
}

///|
pub fn ThemeSet::add(self : ThemeSet, css : String) -> Theme raise {
  let theme = Theme::from_css(
    css,
    meta_type=self.meta_type,
    css_nesting=self.css_nesting,
  )
  self.add_theme(theme)
  theme
}

///|
pub fn ThemeSet::add_theme(self : ThemeSet, theme : Theme) -> Unit raise {
  guard theme.name is Some(name) else {
    raise MarpitError("An instance of Theme requires name.")
  }
  self.themes[name] = theme
}

///|
pub fn ThemeSet::clear(self : ThemeSet) -> Unit {
  self.themes.clear()
}

///|
pub fn ThemeSet::delete(self : ThemeSet, name : String) -> Bool {
  let had = self.themes.contains(name)
  self.themes.remove(name)
  had
}

///|
pub fn ThemeSet::has(self : ThemeSet, name : String) -> Bool {
  self.themes.contains(name)
}

///|
pub fn ThemeSet::get(self : ThemeSet, name : String?) -> Theme? {
  match name {
    Some(n) => self.themes.get(n)
    None => None
  }
}

///|
/// `get(name, true)`: falls back to the default theme, then the scaffold.
pub fn ThemeSet::get_or_default(self : ThemeSet, name : String?) -> Theme {
  match self.get(name) {
    Some(t) => t
    None => self.default.unwrap_or(scaffold_theme)
  }
}

///|
pub fn ThemeSet::resolve_import(
  self : ThemeSet,
  theme : Theme,
  imported~ : Array[String] = [],
) -> Array[Theme] raise {
  if theme.name is Some(name) && imported.contains(name) {
    raise MarpitError("Circular \"\{name}\" theme import is detected.")
  }
  let resolved = [theme]
  for m in theme.import_rules {
    if self.themes.get(m) is Some(t) {
      let next = imported.copy()
      if theme.name is Some(n) && n != "" {
        next.push(n)
      }
      resolved.append(self.resolve_import(t, imported=next))
    }
  }
  resolved
}

///|
pub fn ThemeSet::get_theme_meta(
  self : ThemeSet,
  theme : Theme?,
  meta : String,
) -> Json? {
  let metas : Array[Json] = match theme {
    Some(t) => {
      let themes = self.resolve_import(t) catch { _ => [t] }
      themes.filter_map(fn(t) { t.meta.get(meta) }).filter(js_truthy)
    }
    None => []
  }
  if metas.length() > 0 && metas.iter().all(fn(m) { m is Array(_) }) {
    let merged : Array[Json] = []
    for m in metas {
      if m is Array(a) {
        for i = a.length() - 1; i >= 0; i = i - 1 {
          merged.insert(0, a[i])
        }
      }
    }
    return Some(Json::array(merged))
  }
  metas.get(0)
}

///|
pub(all) enum ThemeProp {
  Width
  Height
  WidthPixel
  HeightPixel
}

///|
fn theme_prop(t : Theme, prop : ThemeProp) -> String? {
  match prop {
    Width => t.width
    Height => t.height
    WidthPixel => t.width_pixel().map(js_number_string)
    HeightPixel => t.height_pixel().map(js_number_string)
  }
}

///|
pub fn ThemeSet::get_theme_prop(
  self : ThemeSet,
  theme : Theme?,
  prop : ThemeProp,
) -> String? {
  let candidates : Array[String?] = []
  if theme is Some(t) {
    let themes = self.resolve_import(t) catch { _ => [t] }
    for t in themes {
      candidates.push(theme_prop(t, prop))
    }
  }
  if self.default is Some(d) {
    candidates.push(theme_prop(d, prop))
  }
  candidates.push(theme_prop(scaffold_theme, prop))
  for c in candidates {
    if c is Some(v) && v != "" {
      return Some(v)
    }
  }
  None
}

///|
pub fn ThemeSet::use_plugin(
  self : ThemeSet,
  plugin : (@css.Node) -> Unit raise,
) -> ThemeSet {
  self.plugins.push(plugin)
  self
}

// --- PostCSS plugins ---------------------------------------------------

///|
fn insert_first(root : @css.Node, css : String) -> Unit raise {
  match root.first() {
    Some(f) => f.before_str(css)
    None => root.append_str(css)
  }
}

///|
fn insert_last(root : @css.Node, css : String) -> Unit raise {
  match root.last() {
    Some(l) => l.after_str(css)
    None => root.append_str(css)
  }
}

///|
/// postcss/import/suppress.js
fn ThemeSet::import_suppress(self : ThemeSet, root : @css.Node) -> Unit raise {
  for e in import_parse(root) {
    if self.has(e.value) {
      e.node.replace_with_str(
        "\{e.node.raw("before")}/* \{e.node.to_string()}; */",
      )
    }
  }
}

///|
/// postcss/import/replace.js
fn ThemeSet::import_replace(
  self : ThemeSet,
  root : @css.Node,
  imported : Array[String],
) -> Unit raise {
  let prepends : Array[@css.Node] = []
  for e in import_parse(root) {
    guard self.themes.get(e.value) is Some(theme) else { continue }
    if imported.contains(e.value) {
      raise MarpitError("Circular \"\{e.value}\" theme import is detected.")
    }
    let processed = @css.parse(theme.css)
    self.import_replace(processed, imported + [e.value])
    if e.node.name == "import" {
      e.node.replace_with([processed])
    } else {
      e.node.remove()
      prepends.insert(0, processed)
    }
  }
  for p in prepends {
    match root.first() {
      Some(f) => f.before_node(p)
      None => root.append_node(p)
    }
  }
}

///|
/// postcss/import/hoisting.js
fn import_hoisting(root : @css.Node) -> Unit {
  let mut charset : @css.Node? = None
  let imports = []
  root.walk_at_rules(fn(rule) {
    if rule.name == "charset" {
      rule.remove()
      if charset is None {
        charset = Some(rule)
      }
    } else if rule.name == "import" {
      rule.remove()
      imports.push(rule)
    }
  })
  let hoisted = []
  if charset is Some(c) {
    hoisted.push(c)
  }
  hoisted.append(imports)
  // Upstream reads `css.first` once, so every rule goes before that node
  // and the hoisted rules keep their order.
  let first = root.first()
  for idx, rule in hoisted {
    let r = if idx == 0 {
      let raws = rule.raws.copy()
      raws.before = None
      rule.clone(raws~)
    } else {
      rule
    }
    match first {
      Some(f) => f.before_node(r)
      None => root.append_node(r)
    }
  }
}

///|
/// postcss/container_query.js
fn container_query(root : @css.Node, names : Array[String]) -> Unit raise {
  let reserved = [
    "none", "inherit", "initial", "revert", "revert-layer", "unset",
  ]
  let names = names.filter(fn(n) { n != "" && !reserved.contains(n) })
  let decl = if names.length() > 0 {
    "\n  container-name: \{names.map(@css.cssesc_identifier).join(" ")};"
  } else {
    ""
  }
  insert_first(
    root,
    "section:marpit-container-query {\n  container-type: size;\{decl}\n}",
  )
}

///|
fn container_query_postprocess(root : @css.Node) -> Unit {
  root.walk_rules(fn(rule) {
    guard rule.selector.contains("section:marpit-container-query") else {
      return
    }
    rule.set_selectors(
      rule
      .selectors()
      .map(fn(s) {
        re_replace_all("\\bsection:marpit-container-query\\b", s, fn(_) {
          ":where(section)"
        })
      }),
    )
  })
}

///|
let print_container_style : String =
  #|html, body {
  #|  background-color: #fff;
  #|  margin: 0;
  #|  page-break-inside: avoid;
  #|  break-inside: avoid-page;
  #|}

///|
/// postcss/printable.js
fn printable(root : @css.Node, width : String, height : String) -> Unit raise {
  root.walk_at_rules_name("media", fn(rule) {
    if rule.params == "marpit-print" {
      rule.remove()
    }
  })
  insert_first(
    root,
    (
      $|@page {
      $|  size: \{width} \{height};
      $|  margin: 0;
      $|}
      $|
      $|@media marpit-print {
      $|  section {
      $|    page-break-before: always;
      $|    break-before: page;
      $|  }
      $|
      $|  section, section * {
      $|    -webkit-print-color-adjust: exact !important;
      $|    animation-delay: 0s !important;
      $|    animation-duration: 0s !important;
      $|    color-adjust: exact !important;
      $|    print-color-adjust: exact !important;
      $|    transition: none !important;
      $|  }
      $|
      $|  :marpit-container > svg[data-marpit-svg] {
      $|    display: block;
      $|    height: 100vh;
      $|    width: 100vw;
      $|  }
      $|}
    ),
  )
}

///|
fn printable_postprocess(root : @css.Node) -> Unit raise {
  root.walk_at_rules_name("media", fn(rule) raise {
    if rule.params != "marpit-print" {
      return
    }
    rule.params = "print"
    match rule.first() {
      Some(f) => f.before_str(print_container_style)
      None => rule.append_str(print_container_style)
    }
  })
}

///|
let advanced_background_css : String =
  #|section[data-marpit-advanced-background="background"] {
  #|  columns: initial !important;
  #|  display: block !important;
  #|  padding: 0 !important;
  #|}
  #|
  #|section[data-marpit-advanced-background="background"]::before,
  #|section[data-marpit-advanced-background="background"]::after,
  #|section[data-marpit-advanced-background="content"]::before,
  #|section[data-marpit-advanced-background="content"]::after {
  #|  display: none !important;
  #|}
  #|
  #|section[data-marpit-advanced-background="background"] > div[data-marpit-advanced-background-container] {
  #|  all: initial;
  #|  display: flex;
  #|  flex-direction: row;
  #|  height: 100%;
  #|  overflow: hidden;
  #|  width: 100%;
  #|}
  #|
  #|section[data-marpit-advanced-background="background"] > div[data-marpit-advanced-background-container][data-marpit-advanced-background-direction="vertical"] {
  #|  flex-direction: column;
  #|}
  #|
  #|section[data-marpit-advanced-background="background"][data-marpit-advanced-background-split] > div[data-marpit-advanced-background-container] {
  #|  width: var(--marpit-advanced-background-split, 50%);
  #|}
  #|
  #|section[data-marpit-advanced-background="background"][data-marpit-advanced-background-split="right"] > div[data-marpit-advanced-background-container] {
  #|  margin-left: calc(100% - var(--marpit-advanced-background-split, 50%));
  #|}
  #|
  #|section[data-marpit-advanced-background="background"] > div[data-marpit-advanced-background-container] > figure {
  #|  all: initial;
  #|  background-position: center;
  #|  background-repeat: no-repeat;
  #|  background-size: cover;
  #|  flex: auto;
  #|  margin: 0;
  #|}
  #|
  #|section[data-marpit-advanced-background="background"] > div[data-marpit-advanced-background-container] > figure > figcaption {
  #|	position: absolute;
  #|  border: 0;
  #|  clip: rect(0, 0, 0, 0);
  #|  height: 1px;
  #|  margin: -1px;
  #|  overflow: hidden;
  #|  padding: 0;
  #|  white-space: nowrap;
  #|  width: 1px;
  #|}
  #|
  #|section[data-marpit-advanced-background="content"],
  #|section[data-marpit-advanced-background="pseudo"] {
  #|  background: transparent !important;
  #|}
  #|
  #|section[data-marpit-advanced-background="pseudo"],
  #|:marpit-container > svg[data-marpit-svg] > foreignObject[data-marpit-advanced-background="pseudo"] {
  #|  pointer-events: none !important;
  #|}
  #|
  #|section[data-marpit-advanced-background-split] {
  #|  width: 100%;
  #|  height: 100%;
  #|}

///|
/// postcss/svg_backdrop.js
fn svg_backdrop(root : @css.Node) -> Unit {
  root.walk_rules(fn(rule) {
    let inject : Array[String] = []
    for selector in rule.selectors() {
      guard selector.has_suffix("::backdrop") else { continue }
      let len = selector.length()
      guard len == 10 || is_word_code(code_at(selector, len - 11)) else {
        continue
      }
      guard selector.find_by(fn(c) { c is ('.' | ':' | '#' | '[') })
        is Some(idx) else {
        continue
      }
      let target = selector[:idx].to_owned()
      if target == "section" || target == "" {
        let delimiter = if len - 10 > idx {
          selector[idx:len - 10].to_owned()
        } else {
          ""
        }
        let s = ":marpit-container > svg[data-marpit-svg]" + delimiter
        if !inject.contains(s) {
          inject.push(s)
        }
      }
    }
    let nodes = rule.children()
    if inject.length() > 0 && nodes.length() > 0 {
      guard rule.parent is Some(parent) else { return }
      let cloned = nodes.map(fn(n) { n.clone() })
      parent.insert_after_node(
        rule,
        @css.Node::at_rule(name="media", params="screen", nodes=[
          @css.Node::rule_with_selectors(inject, nodes=cloned),
        ]),
      )
    }
  })
}

///|
/// postcss/pagination.js
fn pagination(root : @css.Node) -> Unit raise {
  root.walk_rules(fn(rule) raise {
    let hit = rule
      .selectors()
      .iter()
      .any(fn(s) {
        let stripped = re_replace_all("\\[.*?\\]", s, fn(_) { "" })
        starts_with_ident(stripped, "section") &&
        re_test("^section[^\\s>+~]*::?after$", stripped)
      })
    if hit {
      rule.walk_decls_prop("content", fn(decl) raise {
        if !decl.value.contains("attr(data-marpit-pagination)") {
          decl.replace_with_str(
            "\{decl.raw("before")}/* \{decl.to_string()}; */",
          )
        }
      })
    }
  })
}

///|
pub let root_font_size_custom_prop : String = "--marpit-root-font-size"

///|
/// postcss/root/font_size.js
fn root_font_size(root : @css.Node) -> Unit {
  root.walk_rules(fn(rule) {
    let inject : Array[String] = []
    for selector in rule.selectors() {
      let parents = re_split_keep("\\s+|\\s*[>~+]\\s*", selector)
      let target_selector = parents.pop().unwrap_or("")
      let delim = target_selector.find_by(fn(c) { c is ('.' | ':' | '#' | '[') })
      let target = match delim {
        Some(i) => target_selector[:i].to_owned()
        None => target_selector
      }
      if target == "section" || target.has_suffix("*") || target == "" {
        let s = parents.join("") +
          (if target == "section" {
            "section"
          } else {
            ":marpit-container > :marpit-slide section"
          }) +
          (match delim {
            Some(i) => target_selector[i:].to_owned()
            None => ""
          })
        if !inject.contains(s) {
          inject.push(s)
        }
      }
    }
    if inject.length() == 0 {
      return
    }
    let inject_rule = @css.Node::rule_with_selectors(inject)
    rule.walk_decls_prop("font-size", fn(decl) {
      inject_rule.append_node(decl.clone(prop=root_font_size_custom_prop))
    })
    if inject_rule.children().length() > 0 && rule.parent is Some(parent) {
      parent.insert_after_node(rule, inject_rule)
    }
  })
}

///|
/// postcss/pseudo_selector/prepend.js
fn pseudo_prepend(root : @css.Node) -> Unit {
  root.walk_rules(fn(rule) {
    if rule.parent is Some(p) && p.kind is AtRule && p.name == "keyframes" {
      return
    }
    rule.set_selectors(
      rule
      .selectors()
      .map(fn(s) {
        if starts_with_ident(s, "section") {
          ":marpit-container > :marpit-slide" + s[7:].to_owned()
        } else if s.has_prefix(":marpit-container") {
          s
        } else {
          ":marpit-container > :marpit-slide " + s
        }
      }),
    )
  })
}

///|
/// postcss/pseudo_selector/replace.js
fn pseudo_replace(
  root : @css.Node,
  containers : Array[Element],
  slide_elements : Array[Element],
) -> Unit {
  let container = build_selector(containers)
  let section = build_selector(slide_elements)
  root.walk_rules(fn(rule) {
    rule.set_selectors(
      rule
      .selectors()
      .map(fn(s) {
        let s = replace_ident(s, ":marpit-container", container)
        let s = replace_ident(s, ":marpit-slide", section)
        re_replace_all("^\\s*>\\s*", s, fn(_) { "" })
      }),
    )
  })
}

///|
/// postcss/root/increasing_specificity.js
pub fn increase_root_specificity(selector : String) -> String {
  let target = pseudo_class
  let repl = ":where(section):not([\\20 root])"
  let b = StringBuilder()
  let s = selector
  let mut i = 0
  while i < s.length() {
    let rest = s[i:]
    // `\b(?:section)?:marpit-root\b`
    if rest.has_prefix("section" + target) &&
      !is_word_code(code_at(s, i - 1)) &&
      !is_word_code(code_at(s, i + 7 + target.length())) {
      b.write_string(repl)
      i += 7 + target.length()
      continue
    }
    if rest.has_prefix(target) &&
      is_word_code(code_at(s, i - 1)) &&
      !is_word_code(code_at(s, i + target.length())) {
      b.write_string(repl)
      i += target.length()
      continue
    }
    b.write_char(s.code_unit_at(i).to_int().unsafe_to_char())
    i += 1
  }
  b.to_string()
}

///|
fn root_increasing_specificity(root : @css.Node) -> Unit {
  root.walk_rules(fn(rule) {
    rule.set_selectors(rule.selectors().map(increase_root_specificity))
  })
}

///|
/// postcss/root/rem.js
pub fn replace_rem(value : String) -> String {
  let parts = re_split_keep(
    "\"[^\"]*\"|'[^']*'|(?:attr|url|var)\\([^)]*\\)", value,
  )
  let b = StringBuilder()
  for i, v in parts {
    if i % 2 == 1 {
      b.write_string(v)
    } else {
      b.write_string(
        re_replace_all("(\\d*\\.?\\d+)rem\\b", v, fn(m) {
          "calc(var(\{root_font_size_custom_prop}, 1rem) * \{m[1].unwrap()})"
        }),
      )
    }
  }
  b.to_string()
}

///|
fn rem(root : @css.Node) -> Unit {
  root.walk_decls(fn(decl) {
    let v = replace_rem(decl.value)
    if v != decl.value {
      decl.value = v
    }
  })
}

///|
fn ThemeSet::run(
  self : ThemeSet,
  css : String,
  plugins : Array[(@css.Node) -> Unit raise],
) -> String raise {
  let root = @css.parse(css)
  if self.css_nesting {
    @css.desugar_nesting(root)
  }
  for p in plugins {
    p(root)
  }
  root.to_string()
}

///|
pub fn ThemeSet::pack(
  self : ThemeSet,
  name : String?,
  opts : PackOptions,
) -> String raise {
  let theme = self.get_or_default(name)
  let is_scaffold = physical_equal(theme, scaffold_theme)
  let slide_elements : Array[Element] = if opts.inline_svg.enabled {
    [{ tag: "svg", attrs: [], }, { tag: "foreignObject", attrs: [], }]
  } else {
    []
  }
  slide_elements.push({ tag: "section", attrs: [], })
  let normalize_extra = fn(css : String?) -> String? {
    match css {
      None | Some("") => None
      Some(css) =>
        Some(self.run(css, [r => self.import_suppress(r)])) catch {
          _ => None
        }
    }
  }
  let after = normalize_extra(opts.after)
  let before = normalize_extra(opts.before)
  let plugins : Array[(@css.Node) -> Unit raise] = []
  if before is Some(b) {
    plugins.push(r => insert_first(r, b))
  }
  if after is Some(a) {
    plugins.push(r => insert_last(r, a))
  }
  match opts.container_query {
    Off => ()
    On => plugins.push(r => container_query(r, []))
    Names(names) => plugins.push(r => container_query(r, names))
  }
  plugins.push(r => import_hoisting(r))
  plugins.push(r => self.import_replace(r, []))
  if opts.printable {
    let width = self.get_theme_prop(Some(theme), Width).unwrap_or("")
    let height = self.get_theme_prop(Some(theme), Height).unwrap_or("")
    plugins.push(r => printable(r, width, height))
  }
  if !is_scaffold {
    plugins.push(r => insert_first(r, scaffold_theme.css))
  }
  if opts.inline_svg.enabled {
    plugins.push(r => insert_last(r, advanced_background_css))
    if opts.inline_svg.backdrop_selector {
      plugins.push(r => svg_backdrop(r))
    }
  }
  plugins.push(pagination)
  plugins.push(r => root_replace(r, pseudo_class))
  plugins.push(r => root_font_size(r))
  plugins.push(r => pseudo_prepend(r))
  plugins.push(r => pseudo_replace(r, opts.containers, slide_elements))
  plugins.push(r => root_increasing_specificity(r))
  if opts.printable {
    plugins.push(printable_postprocess)
  }
  if !(opts.container_query is Off) {
    plugins.push(r => container_query_postprocess(r))
  }
  plugins.push(r => rem(r))
  plugins.push(r => import_hoisting(r))
  plugins.append(self.plugins)
  self.run(theme.css, plugins)
}
