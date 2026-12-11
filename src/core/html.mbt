// Port of marp-core src/html/html.ts.

///|
/// marp-core's `html` option.
pub(all) enum HTMLOption {
  /// `html: false`: raw HTML is rendered as text.
  HTMLDisabled
  /// `html: true`: every tag is allowed.
  HTMLEnabled
  /// An allowlist (the default is `default_html_allow_list()`).
  HTMLAllow(HTMLAllowList)
}

///|
let self_closing_tags : Array[String] = [
  "area", "base", "br", "col", "command", "embed", "hr", "img", "input", "keygen",
  "link", "meta", "param", "source", "track", "wbr",
]

///|
fn xhtml_out_filter(html : String) -> String {
  xss_process(
    XssOptions::new(on_ignore_tag=fn(tag, raw, closing) {
      if self_closing_tags.contains(tag) {
        let start = tag.length() + (if closing { 2 } else { 1 })
        let attrs = js_trim(slice(raw, start, b=-1))
        // `<${tag} ${attrs}>`.replace(/\s*\/?>$/, ' />')
        let s = "<\{tag} \{attrs}>"
        let mut end = s.length() - 1
        if end > 0 && cu(s, end - 1) == '/' {
          end -= 1
        }
        while end > 0 && is_js_space(cu(s, end - 1)) {
          end -= 1
        }
        Some(s[:end].to_owned() + " />")
      } else {
        Some(raw)
      }
    }),
    html,
  )
}

///|
fn fetch_allow_list(html : HTMLOption) -> Map[String, Array[String]] {
  let ret : Map[String, Array[String]] = Map([])
  if html is HTMLAllow(list) {
    for tag, attrs in list {
      ret[tag] = attrs.filter_map(fn(a) {
        if a.1 is Deny {
          None
        } else {
          Some(a.0)
        }
      })
    }
  }
  ret
}

///|
fn safe_attr_value_handler(
  html : HTMLOption,
) -> (String, String, String) -> String {
  fn(tag, attr, value) {
    let mut ret = friendly_attr_value(value)
    if html is HTMLAllow(list) && list.get(tag) is Some(attrs) {
      for a in attrs {
        if a.0 == attr && a.1 is Sanitize(f) {
          ret = f(ret)
          break
        }
      }
    }
    escape_attr_value(ret)
  }
}

///|
fn sanitize_html(html : HTMLOption, xhtml_out : Bool, ret : String) -> String {
  let enabled = html is HTMLEnabled
  let sanitized = xss_process(
    XssOptions::new(
      allow_list=fetch_allow_list(html),
      on_ignore_tag=fn(_, raw, _) { if enabled { Some(raw) } else { None } },
      safe_attr_value=safe_attr_value_handler(html),
    ),
    ret,
  )
  if xhtml_out {
    xhtml_out_filter(sanitized)
  } else {
    sanitized
  }
}

///|
fn is_html_ws(c : Int32) -> Bool {
  c == ' ' || c == '\t' || c == 0x0C || c == '\n' || c == '\r'
}

///|
/// `scriptBlockRegexp` + `scriptBlockContentUnexpectedCloseRegexp`.
fn is_valid_script_block(content : String) -> Bool {
  let lower = content.to_lower()
  guard lower.has_prefix("<script") else { return false }
  let mut i = 7
  if cu(lower, i) == '>' {
    i += 1
  } else if is_html_ws(cu(lower, i)) {
    guard lower[i:].find(">") is Some(k) else { return false }
    i = i + k + 1
  } else {
    return false
  }
  // ([\s\S]*)<\/script>[ \t\f\n\r]*$  (greedy: the last `</script>`)
  let mut end = lower.length()
  while end > i && is_html_ws(cu(lower, end - 1)) {
    end -= 1
  }
  guard end - 9 >= i && lower[end - 9:end] == "</script>" else { return false }
  let body = lower[i:end - 9].to_owned()
  // /<\/script[>/\t\f\n\r ]/i must not match the body
  let mut from = 0
  while body[from:].find("</script") is Some(k) {
    let at = from + k + 8
    let c = cu(body, at)
    if c == '>' || c == '/' || is_html_ws(c) {
      return false
    }
    from = from + k + 1
  }
  true
}

///|
fn apply_html_plugin(marp : Marp) -> Unit {
  let renderer = marp.marpit.renderer
  let html_inline = renderer.rules.get("html_inline")
  let html_block = renderer.rules.get("html_block")
  renderer.rules["html_inline"] = fn(tokens, idx, slf) {
    let ret = match html_inline {
      Some(f) => f(tokens, idx, slf)
      None => tokens[idx].content
    }
    sanitize_html(marp.options.html, slf.options.xhtml_out, ret)
  }
  renderer.rules["html_block"] = fn(tokens, idx, slf) {
    let ret = match html_block {
      Some(f) => f(tokens, idx, slf)
      None => tokens[idx].content
    }
    let html = marp.options.html
    let script_allow_attrs : Array[String]? = match html {
      HTMLEnabled => Some([])
      HTMLAllow(list) if list.get("script") is Some(attrs) =>
        Some(fetch_allow_list(HTMLAllow({ "script": attrs }))["script"])
      _ => None
    }
    if script_allow_attrs is Some(attrs) && is_valid_script_block(ret) {
      return xss_process(
        XssOptions::new(
          allow_list={ "script": attrs },
          allow_comment_tag=true,
          on_ignore_tag_attr=fn(_, name, value) {
            if html is HTMLEnabled {
              Some("\{name}=\"\{escape_attr_value(value)}\"")
            } else {
              None
            }
          },
          escape_html=fn(s) { s },
          safe_attr_value=safe_attr_value_handler(html),
        ),
        ret,
      )
    }
    sanitize_html(html, slf.options.xhtml_out, ret)
  }
}
