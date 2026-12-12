// Ports of marp-cli's Pug templates (src/templates/{layout,bare,bespoke}.pug)
// following the compiled output of pug-runtime.

///|
/// Metadata for the HTML head (`TemplateMeta`).
pub(all) struct TemplateMeta {
  author : String?
  description : String?
  image : String?
  keywords : Array[String]?
  title : String?
  url : String?
  lang : String?
}

///|
/// The result of the template's renderer.
pub(all) struct Rendered {
  html : String
  css : String
  comments : Array[Array[String]]
  meta : TemplateMeta
  length : Int32
  size : (Double, Double)
  transition_style : String?
  /// Headings per page, for PDF outlines (`--pdf-outlines`).
  outline : Array[OutlinePage]?
}

///|
/// `pug.escape`.
fn pug_escape(s : String) -> String {
  let b = StringBuilder()
  for c in s {
    match c {
      '"' => b.write_string("&quot;")
      '&' => b.write_string("&amp;")
      '<' => b.write_string("&lt;")
      '>' => b.write_string("&gt;")
      _ => b.write_char(c)
    }
  }
  b.to_string()
}

///|
/// `pug.attr(key, val, escaped=true, terse=true)` for string values.
fn pug_attr(key : String, val : String?) -> String {
  match val {
    None => ""
    Some(v) => " \{key}=\"\{pug_escape(v)}\""
  }
}

///|
fn non_empty(s : String?) -> String? {
  match s {
    Some(v) if v != "" => s
    _ => None
  }
}

///|
/// layout.pug up to (excluding) the template's `head` block.
fn layout_head(meta : TemplateMeta, base : String?) -> StringBuilder {
  let n = StringBuilder()
  let title = non_empty(meta.title)
  let image = non_empty(meta.image)
  n.write_string(
    "<!DOCTYPE html><html\{pug_attr("lang", non_empty(meta.lang))}><head>",
  )
  if non_empty(base) is Some(b) {
    n.write_string("<base\{pug_attr("href", Some(b))}>")
  }
  if title is Some(t) {
    n.write_string(
      "<title>\{pug_escape(t)}</title><meta property=\"og:title\"\{pug_attr("content", Some(t))}>",
    )
    if image is Some(_) {
      n.write_string(
        "<meta property=\"og:image:alt\"\{pug_attr("content", Some(t))}>",
      )
    }
  }
  if non_empty(meta.author) is Some(a) {
    n.write_string(
      "<meta name=\"author\"\{pug_attr("content", Some(a))}><meta property=\"article:author\"\{pug_attr("content", Some(a))}>",
    )
  }
  if non_empty(meta.description) is Some(d) {
    n.write_string(
      "<meta name=\"description\"\{pug_attr("content", Some(d))}><meta property=\"og:description\"\{pug_attr("content", Some(d))}>",
    )
  }
  if meta.keywords is Some(k) && k.length() > 1 {
    n.write_string(
      "<meta name=\"keywords\"\{pug_attr("content", Some(k.join(",")))}>",
    )
  }
  if non_empty(meta.url) is Some(u) {
    n.write_string(
      "<link rel=\"canonical\"\{pug_attr("href", Some(u))}><meta property=\"og:url\"\{pug_attr("content", Some(u))}>",
    )
  }
  if image is Some(i) {
    n.write_string(
      "<meta property=\"og:image\"\{pug_attr("content", Some(i))}>",
    )
  }
  let card = if title is Some(_) && image is Some(_) {
    "summary_large_image"
  } else {
    "summary"
  }
  n.write_string(
    "<meta charset=\"UTF-8\"><meta name=\"viewport\" content=\"width=device-width,height=device-height,initial-scale=1.0\"><meta name=\"apple-mobile-web-app-capable\" content=\"yes\"><meta http-equiv=\"X-UA-Compatible\" content=\"ie=edge\"><meta property=\"og:type\" content=\"website\"><meta name=\"twitter:card\"\{pug_attr("content", Some(card))}>",
  )
  n
}

///|
/// bare.pug
pub fn render_bare(
  rendered : Rendered,
  base? : String,
  notify_ws? : String,
) -> String {
  let n = layout_head(rendered.meta, base)
  n.write_string("<style media=\"screen\">\{bare_css}</style>")
  n.write_string("<style>\{rendered.css}</style></head><body>")
  n.write_string(rendered.html)
  write_watch_js(n, notify_ws)
  n.write_string("</body></html>")
  n.to_string()
}

///|
/// layout.pug's `watchJs` script (`watchJs(notifyWS)` in templates/index.ts).
fn write_watch_js(n : StringBuilder, notify_ws : String?) -> Unit {
  if notify_ws is Some(ws) {
    n.write_string(
      "<script>window.__marpCliWatchWS=\{Json::string(ws).stringify()};\{watch_js}</script>",
    )
  }
}

///|
pub(all) struct BespokeOptions {
  osc : Bool
  progress : Bool
  transition : Bool
}

///|
pub fn BespokeOptions::default() -> BespokeOptions {
  { osc: true, progress: false, transition: true, }
}

///|
/// bespoke.pug
pub fn render_bespoke(
  rendered : Rendered,
  opts : BespokeOptions,
  base? : String,
  notify_ws? : String,
) -> String {
  let n = layout_head(rendered.meta, base)
  n.write_string("<style>\{bespoke_css}</style>")
  if non_empty(rendered.transition_style) is Some(t) {
    n.write_string("<style>\{t}</style>")
  }
  n.write_string("<style>\{rendered.css}</style></head><body>")
  if opts.progress {
    n.write_string(
      "<div class=\"bespoke-progress-parent\"><div class=\"bespoke-progress-bar\"></div></div>",
    )
  }
  if opts.osc {
    n.write_string(
      "<div class=\"bespoke-marp-osc\"><button data-bespoke-marp-osc=\"prev\" tabindex=\"-1\" title=\"Previous slide\">Previous slide</button><span data-bespoke-marp-osc=\"page\"></span><button data-bespoke-marp-osc=\"next\" tabindex=\"-1\" title=\"Next slide\">Next slide</button><button data-bespoke-marp-osc=\"fullscreen\" tabindex=\"-1\" title=\"Toggle fullscreen (f)\">Toggle fullscreen</button><button data-bespoke-marp-osc=\"overview\" tabindex=\"-1\" title=\"Toggle overview view (o)\">Toggle overview view</button><button data-bespoke-marp-osc=\"presenter\" tabindex=\"-1\" title=\"Open presenter view (p)\">Open presenter view</button></div>",
    )
  }
  n.write_string(rendered.html)
  for index, notes in rendered.comments {
    if notes.length() > 0 {
      n.write_string(
        "<div class=\"bespoke-marp-note\"\{pug_attr("data-index", Some(index.to_string()))} tabindex=\"0\">",
      )
      for p in notes {
        n.write_string("<p>\{pug_escape(p)}</p>")
      }
      n.write_string("</div>")
    }
  }
  n.write_string("<script>\{bespoke_js}</script>")
  write_watch_js(n, notify_ws)
  n.write_string("</body></html>")
  n.to_string()
}
