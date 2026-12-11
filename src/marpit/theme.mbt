// Port of theme.js, theme/scaffold.js and the PostCSS plugins used while
// creating a theme (postcss/meta.js, root/replace.js, section_size.js,
// import/parse.js).

///|
pub suberror MarpitError {
  MarpitError(String)
}

///|
pub let pseudo_class : String = ":marpit-root"

///|
pub(all) struct Theme {
  name : String?
  css : String
  meta : Map[String, Json]
  import_rules : Array[String]
  width : String?
  height : String?
}

///|
fn convert_to_pixel(value : String?) -> Double? {
  guard value is Some(value) else { return None }
  guard re_match("^(-?[.0-9]+)([a-zA-Z]+)$", value) is Some(m) else {
    return None
  }
  let num = @string.parse_double(m[1].unwrap()) catch { _ => return None }
  match m[2].unwrap().to_lower() {
    "cm" => Some(num * 960.0 / 25.4)
    "in" => Some(num * 96.0)
    "mm" => Some(num * 96.0 / 25.4)
    "pc" => Some(num * 16.0)
    "pt" => Some(num * 4.0 / 3.0)
    "px" => Some(num)
    "q" => Some(num * 24.0 / 25.4)
    _ => None
  }
}

///|
pub fn Theme::width_pixel(self : Theme) -> Double? {
  convert_to_pixel(self.width)
}

///|
pub fn Theme::height_pixel(self : Theme) -> Double? {
  convert_to_pixel(self.height)
}

///|
/// postcss/meta.js. `meta_type` maps names to `true` when the meta is an
/// array (`@size` in Marp Core).
fn collect_meta(
  root : @css.Node,
  meta_type : Map[String, Bool],
) -> Map[String, Json] {
  let meta : Map[String, Json] = Map([])
  root.walk_comments(fn(comment) {
    for line in comment.text.split("\n") {
      let line = line.to_owned()
      guard re_match("^[*!\\s]*@([\\w-]+)\\s+(.+)$", line) is Some(m) else {
        continue
      }
      let name = m[1].unwrap()
      let value = m[2].unwrap()
      if meta_type.get(name) == Some(true) {
        let arr = match meta.get(name) {
          Some(Array(a)) => a
          _ => []
        }
        arr.push(Json::string(value))
        meta[name] = Json::array(arr)
      } else {
        meta[name] = Json::string(value)
      }
    }
  })
  meta
}

///|
/// postcss/root/replace.js: `(^|[\s>+~(])(?:section)?:root\b` →
/// `$1section<pseudo>`.
pub fn replace_root_selector(selector : String, pseudo : String) -> String {
  let b = StringBuilder()
  let s = selector
  let len = s.length()
  let mut i = 0
  while i < len {
    let at_boundary = i == 0 || is_root_boundary(code_at(s, i - 1))
    if at_boundary {
      let rest = s[i:]
      let skip = if rest.has_prefix("section:root") {
        12
      } else if rest.has_prefix(":root") {
        5
      } else {
        0
      }
      if skip > 0 && !is_word_code(code_at(s, i + skip)) {
        b.write_string("section" + pseudo)
        i += skip
        continue
      }
    }
    b.write_char(s.code_unit_at(i).to_int().unsafe_to_char())
    i += 1
  }
  b.to_string()
}

///|
fn is_root_boundary(c : Int32) -> Bool {
  c is (0x20 | 0x09 | 0x0A | 0x0D | 0x0C | 0x3E | 0x2B | 0x7E | 0x28)
}

///|
fn root_replace(root : @css.Node, pseudo : String) -> Unit {
  root.walk_rules(fn(rule) {
    rule.set_selectors(
      rule.selectors().map(fn(s) { replace_root_selector(s, pseudo) }),
    )
  })
}

///|
/// postcss/section_size.js
fn section_size(root : @css.Node, pseudo : String) -> (String?, String?) {
  let detected : Map[String, String] = Map([])
  let prefered : Map[String, String] = Map([])
  root.walk_rules(fn(rule) {
    let mut matched : Bool? = None
    for s in rule.selectors() {
      if s == "section" {
        matched = Some(false)
        break
      } else if s == "section" + pseudo {
        matched = Some(true)
        break
      }
    }
    guard matched is Some(is_prefered) else { return }
    rule.walk_decls_by(fn(p) { p == "width" || p == "height" }, fn(decl) {
      let value = @css.js_trim(decl.value)
      if is_prefered {
        prefered[decl.prop] = value
      } else {
        detected[decl.prop] = value
      }
    })
  })
  let pick = fn(k : String) -> String? {
    match prefered.get(k) {
      Some(v) => Some(v)
      None => detected.get(k)
    }
  }
  let width = pick("width")
  let height = pick("height")
  (width, height)
}

///|
priv struct ImportEntry {
  node : @css.Node
  value : String
}

///|
/// postcss/import/parse.js. Returns `@import-theme` entries first.
fn import_parse(root : @css.Node) -> Array[ImportEntry] {
  let imports = []
  let import_themes = []
  let mut allow_import = true
  let push = fn(node : @css.Node, target : Array[ImportEntry]) {
    let params = node.params
    guard params.length() > 0 else { return }
    let quote = params.code_unit_at(0)
    guard quote == '"' || quote == '\'' else { return }
    let q = quote.to_int().unsafe_to_char().to_string()
    let mut value = ""
    for v in params[1:].to_owned().split(q) {
      let v = v.to_owned()
      if v.has_suffix("\\") {
        value = value + v[:v.length() - 1].to_owned() + q
        continue
      }
      value = value + v
      break
    }
    target.push({ node, value, })
  }
  root.walk(fn(node) {
    match node.kind {
      AtRule => {
        if allow_import {
          if node.name == "import" {
            push(node, imports)
          } else if node.name != "charset" {
            allow_import = false
          }
        }
        if node.name == "import-theme" &&
          node.parent is Some(p) &&
          p.kind is Root {
          push(node, import_themes)
        }
      }
      Comment => ()
      _ => allow_import = false
    }
  })
  import_themes + imports
}

///|
pub fn Theme::from_css(
  css : String,
  meta_type~ : Map[String, Bool] = Map([]),
  css_nesting~ : Bool = false,
  skip_validation~ : Bool = false,
) -> Theme raise {
  let root = @css.parse(css)
  if css_nesting {
    @css.desugar_nesting(root)
  }
  let meta = collect_meta(root, meta_type)
  root_replace(root, pseudo_class)
  let (width, height) = section_size(root, pseudo_class)
  let import_rules = import_parse(root).map(fn(e) { e.value })
  let name = match meta.get("theme") {
    Some(String(s)) => Some(s)
    _ => None
  }
  if !skip_validation && name is None {
    raise MarpitError("Marpit theme CSS requires @theme meta.")
  }
  { name, css: root.to_string(), meta, import_rules, width, height, }
}

///|
let scaffold_css : String =
  #|section {
  #|  width: 1280px;
  #|  height: 720px;
  #|  box-sizing: border-box;
  #|  overflow: hidden;
  #|  position: relative;
  #|  scroll-snap-align: center center;
  #|  -webkit-text-size-adjust: 100%;
  #|  text-size-adjust: 100%;
  #|}
  #|
  #|section::after {
  #|  bottom: 0;
  #|  content: attr(data-marpit-pagination);
  #|  padding: inherit;
  #|  pointer-events: none;
  #|  position: absolute;
  #|  right: 0;
  #|}
  #|
  #|section:not([data-marpit-pagination])::after {
  #|  display: none;
  #|}
  #|
  #|/* Normalization */
  #|:where(h1) {
  #|  font-size: 2em;
  #|  margin-block: 0.67em;
  #|}
  #|
  #|video::-webkit-media-controls {
  #|  will-change: transform;
  #|}

///|
pub let scaffold_theme : Theme = Theme::from_css(
  scaffold_css,
  skip_validation=true,
) catch {
  e => abort("scaffold theme: \{e}")
}
