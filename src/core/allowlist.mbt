// Port of marp-core src/html/allowlist.ts.

///|
pub(all) enum AttrRule {
  Allow
  Deny
  /// A function that sanitizes the (friendly) attribute value.
  Sanitize((String) -> String)
}

///|
/// Allowed tags and attribute rules (marp-core's `HTMLAllowList`).
pub type HTMLAllowList = Map[String, Array[(String, AttrRule)]]

///|
fn global_attrs() -> Array[(String, AttrRule)] {
  [
    ("class", Allow),
    (
      "dir",
      Sanitize(fn(value) {
        let n = value.to_lower()
        if n == "rtl" || n == "ltr" || n == "auto" {
          n
        } else {
          ""
        }
      }),
    ),
    ("lang", Allow),
    ("title", Allow),
  ]
}

///|
fn url_sanitizer(schemas : Array[String]) -> (String) -> String {
  fn(value) {
    if value.contains(":") {
      let trimmed = js_trim(value).to_lower()
      let schema = match trimmed.find(":") {
        Some(i) => trimmed[:i].to_owned()
        None => trimmed
      }
      for allowed in schemas {
        if schema == allowed {
          return value
        }
        if allowed.contains(":") && trimmed.has_prefix(allowed) {
          return value
        }
      }
      return ""
    }
    value
  }
}

///|
let web_url_sanitizer : (String) -> String = url_sanitizer(["http", "https"])

///|
let image_url_sanitizer : (String) -> String = url_sanitizer([
  "http", "https", "data:image/",
])

///|
fn src_set_sanitizer(value : String) -> String {
  for src in value.split(",") {
    if image_url_sanitizer(src.to_owned()) == "" {
      return ""
    }
  }
  value
}

///|
fn with_global(extra : Array[(String, AttrRule)]) -> Array[(String, AttrRule)] {
  global_attrs() + extra
}

///|
/// `Marp.html`: the default allowlist.
pub fn default_html_allow_list() -> HTMLAllowList {
  let web = Sanitize(web_url_sanitizer)
  let image = Sanitize(image_url_sanitizer)
  let srcset = Sanitize(src_set_sanitizer)
  let g = global_attrs
  let table_cell : Array[(String, AttrRule)] = [
    ("width", Allow),
    ("rowspan", Allow),
    ("colspan", Allow),
    ("align", Allow),
    ("valign", Allow),
  ]
  let align : Array[(String, AttrRule)] = [("align", Allow), ("valign", Allow)]
  let col : Array[(String, AttrRule)] = [
    ("align", Allow),
    ("valign", Allow),
    ("span", Allow),
    ("width", Allow),
  ]
  let media : Array[(String, AttrRule)] = [
    ("autoplay", Allow),
    ("controls", Allow),
    ("loop", Allow),
    ("muted", Allow),
  ]
  {
    "a": with_global([
      ("href", web),
      ("name", Allow),
      ("rel", Allow),
      ("target", Allow),
    ]),
    "abbr": g(),
    "address": g(),
    "article": g(),
    "aside": g(),
    "audio": with_global(media + [("preload", Allow), ("src", web)]),
    "b": g(),
    "bdi": g(),
    "bdo": g(),
    "big": g(),
    "blockquote": with_global([("cite", web)]),
    "br": g(),
    "caption": g(),
    "center": g(),
    "cite": g(),
    "code": g(),
    "col": with_global(col),
    "colgroup": with_global(col),
    "dd": g(),
    "del": with_global([("cite", web), ("datetime", Allow)]),
    "details": with_global([("open", Allow)]),
    "div": g(),
    "dl": g(),
    "dt": g(),
    "em": g(),
    "figcaption": g(),
    "figure": g(),
    "h1": g(),
    "h2": g(),
    "h3": g(),
    "h4": g(),
    "h5": g(),
    "h6": g(),
    "hr": g(),
    "i": g(),
    "img": with_global([
      ("align", Allow),
      ("alt", Allow),
      ("decoding", Allow),
      ("height", Allow),
      ("loading", Allow),
      ("src", image),
      ("srcset", srcset),
      ("title", Allow),
      ("width", Allow),
    ]),
    "ins": with_global([("cite", web), ("datetime", Allow)]),
    "kbd": g(),
    "li": with_global([("type", Allow), ("value", Allow)]),
    "mark": g(),
    "nav": g(),
    "ol": with_global([("reversed", Allow), ("start", Allow), ("type", Allow)]),
    "p": g(),
    "picture": g(),
    "pre": g(),
    "source": [
      ("height", Allow),
      ("media", Allow),
      ("sizes", Allow),
      ("src", image),
      ("srcset", srcset),
      ("type", Allow),
      ("width", Allow),
    ],
    "q": with_global([("cite", web)]),
    "rp": g(),
    "rt": g(),
    "ruby": g(),
    "s": g(),
    "section": g(),
    "small": g(),
    "span": g(),
    "sub": g(),
    "summary": g(),
    "sup": g(),
    "strong": g(),
    "strike": g(),
    "table": with_global([
      ("width", Allow),
      ("border", Allow),
      ("align", Allow),
      ("valign", Allow),
    ]),
    "tbody": with_global(align),
    "td": with_global(table_cell),
    "tfoot": with_global(align),
    "th": with_global(table_cell),
    "thead": with_global(align),
    "time": with_global([("datetime", Allow)]),
    "tr": with_global([("rowspan", Allow), ("align", Allow), ("valign", Allow)]),
    "u": g(),
    "ul": g(),
    "video": with_global(
      media +
      [
        ("playsinline", Allow),
        ("poster", image),
        ("preload", Allow),
        ("src", web),
        ("height", Allow),
        ("width", Allow),
      ],
    ),
    "wbr": g(),
  }
}
