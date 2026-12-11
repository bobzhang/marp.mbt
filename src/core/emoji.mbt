// Port of marp-core src/emoji/emoji.ts: markdown-it-emoji shortcodes and
// unicode emoji, rendered as Twemoji images by default.

///|
#derive(Eq)
pub(all) enum EmojiMode {
  EmojiOff
  EmojiOn
  EmojiTwemoji
}

///|
pub(all) struct EmojiOptions {
  shortcode : EmojiMode
  unicode : EmojiMode
  /// Twemoji asset base URL (default: the jsDelivr CDN used by marp-core).
  twemoji_base : String?
  /// "svg" (default) or "png".
  twemoji_ext : String
}

///|
pub fn EmojiOptions::default() -> EmojiOptions {
  {
    shortcode: EmojiTwemoji,
    unicode: EmojiTwemoji,
    twemoji_base: None,
    twemoji_ext: "svg",
  }
}

///|
/// The stylesheet marp-core prepends for Twemoji images, if enabled.
pub fn emoji_css(opts : EmojiOptions) -> String? {
  if opts.shortcode == EmojiTwemoji || opts.unicode == EmojiTwemoji {
    Some(twemoji_css)
  } else {
    None
  }
}

///|
let emoji_defs_cache : Ref[Map[String, String]?] = Ref(None)

///|
/// markdown-it-emoji "full" definitions (shortcode name → emoji).
pub fn emoji_defs() -> Map[String, String] {
  match emoji_defs_cache.val {
    Some(m) => m
    None => {
      let m = Map([])
      for line in emoji_defs_source.split("\n") {
        if line.find("\t") is Some(i) {
          let name = line[:i].to_owned()
          m[name] = line[i + 1:].to_owned()
        }
      }
      emoji_defs_cache.val = Some(m)
      m
    }
  }
}

///|
let split_regex_cache : Ref[@jsregex.Regex?] = Ref(None)

///|
/// `new RegExp(`(${emojiRegex().source})(?!︎)`, 'g')`
fn emoji_split_regex() -> @jsregex.Regex {
  match split_regex_cache.val {
    Some(r) => r
    None => {
      let r = @jsregex.Regex::new(
        "(" + emoji_regex_source + ")(?!\u{FE0E})",
        flags="g",
      ) catch {
        e => abort("invalid emoji regex: \{e}")
      }
      split_regex_cache.val = Some(r)
      r
    }
  }
}

///|
let twemoji_regex_cache : Ref[@jsregex.Regex?] = Ref(None)

///|
fn twemoji_regex() -> @jsregex.Regex {
  match twemoji_regex_cache.val {
    Some(r) => r
    None => {
      let r = @jsregex.Regex::new(twemoji_regex_source, flags="g") catch {
        e => abort("invalid twemoji regex: \{e}")
      }
      twemoji_regex_cache.val = Some(r)
      r
    }
  }
}

///|
/// @twemoji/api `toCodePoint`.
fn twemoji_code_points(s : String) -> String {
  let parts = []
  let mut pending = 0
  for i in 0..<s.length() {
    let c = s.code_unit_at(i).to_int()
    if pending != 0 {
      parts.push(
        (0x10000 + ((pending - 0xD800) << 10) + (c - 0xDC00)).to_string(
          radix=16,
        ),
      )
      pending = 0
    } else if c >= 0xD800 && c <= 0xDBFF {
      pending = c
    } else {
      parts.push(c.to_string(radix=16))
    }
  }
  parts.join("-")
}

///|
/// @twemoji/api `grabTheRightIcon`: drops U+FE0F unless the sequence has
/// a zero width joiner.
fn twemoji_icon(raw : String) -> String {
  if raw.contains("\u{200D}") {
    twemoji_code_points(raw)
  } else {
    twemoji_code_points(raw.replace_all(old="\u{FE0F}", new=""))
  }
}

///|
/// `twemoji.parse(content, ...)` as configured by marp-core.
pub fn twemoji_parse(content : String, opts : EmojiOptions) -> String {
  let base = opts.twemoji_base.unwrap_or(twemoji_base)
  let size = if opts.twemoji_ext == "svg" { "svg" } else { "72x72" }
  let ext = "." + opts.twemoji_ext
  twemoji_regex().replace_by(content, m => {
    let raw = m.matched()
    let icon = twemoji_icon(raw)
    if icon == "" {
      return raw
    }
    "<img class=\"emoji\" draggable=\"false\" alt=\"\{raw}\" src=\"\{base}\{size}/\{icon}\{ext}\" data-marp-twemoji=\"\"/>"
  })
}

///|
/// markdown-it-emoji's replace step for one text token (no shortcuts).
fn split_shortcodes(
  text : String,
  defs : Map[String, String],
) -> Array[@md.Token]? {
  let out = []
  let mut last = 0
  let mut found = false
  let n = text.length()
  let mut p = 0
  while p < n {
    if text.code_unit_at(p) != ':' {
      p += 1
      continue
    }
    // the only candidate is the text up to the next colon
    let mut q = p + 1
    while q < n && text.code_unit_at(q) != ':' {
      q += 1
    }
    if q >= n {
      break
    }
    let name = text.unsafe_substring(start=p + 1, end=q)
    match defs.get(name) {
      Some(emoji) if name != "" => {
        found = true
        if p > last {
          let t = @md.Token::new("text", "", 0)
          t.content = text.unsafe_substring(start=last, end=p)
          out.push(t)
        }
        let e = @md.Token::new("marp_emoji", "", 0)
        e.markup = name
        e.content = emoji
        out.push(e)
        last = q + 1
        p = q + 1
      }
      _ => p = q
    }
  }
  if !found {
    return None
  }
  if last < n {
    let t = @md.Token::new("text", "", 0)
    t.content = text.unsafe_substring(start=last, end=n)
    out.push(t)
  }
  Some(out)
}

///|
fn copy_token(t : @md.Token) -> @md.Token {
  {
    type_: t.type_,
    tag: t.tag,
    attrs: t.attrs.copy(),
    map: t.map,
    nesting: t.nesting,
    level: t.level,
    children: t.children,
    content: t.content,
    markup: t.markup,
    info: t.info,
    meta: t.meta,
    block: t.block,
    hidden: t.hidden,
  }
}

///|
/// `text.split(/(<[^>]*>)/g)`, replacing emoji in the text parts with the
/// Twemoji image of their first code point (as marp-core does).
fn wrap_code_emoji(html : String, opts : EmojiOptions) -> String {
  let re = emoji_split_regex()
  let buf = StringBuilder()
  let n = html.length()
  let mut i = 0
  let text_part = (s : String) => {
    re.replace_by(s, m => {
      let raw = m.matched()
      let c = raw.code_unit_at(0).to_int()
      let first = if c >= 0xD800 && c <= 0xDBFF && raw.length() > 1 {
        raw.unsafe_substring(start=0, end=2)
      } else {
        raw.unsafe_substring(start=0, end=1)
      }
      twemoji_parse(first, opts)
    })
  }
  while i < n {
    // find next tag
    let mut j = i
    while j < n && html.code_unit_at(j) != '<' {
      j += 1
    }
    buf.write_string(text_part(html.unsafe_substring(start=i, end=j)))
    if j >= n {
      break
    }
    let mut k = j + 1
    while k < n && html.code_unit_at(k) != '>' {
      k += 1
    }
    if k >= n {
      // no closing '>': the rest is text
      buf.write_string(text_part(html.unsafe_substring(start=j, end=n)))
      break
    }
    buf.write_string(html.unsafe_substring(start=j, end=k + 1))
    i = k + 1
  }
  buf.to_string()
}

///|
fn apply_emoji_plugin(marp : Marp) -> Unit {
  let opts = marp.options.emoji
  let marpit = marp.marpit
  let renderer = marpit.renderer
  let twemoji_renderer = fn(tokens : Array[@md.Token], idx : Int32, _r) {
    twemoji_parse(tokens[idx].content, opts)
  }
  if opts.shortcode != EmojiOff {
    let defs = emoji_defs()
    marpit.rule_push("marp_emoji", fn(_, state) {
      for t in state.tokens {
        if t.type_ != "inline" {
          continue
        }
        guard t.children is Some(children) else { continue }
        let mut children = children
        let mut auto_level = 0
        let mut i = children.length() - 1
        while i >= 0 {
          let c = children[i]
          if (c.type_ == "link_open" || c.type_ == "link_close") &&
            c.info == "auto" {
            auto_level -= c.nesting
          }
          if c.type_ == "text" && auto_level == 0 {
            if split_shortcodes(c.content, defs) is Some(repl) {
              let next = children[0:i].to_owned()
              next.append(repl)
              next.append(children[i + 1:].to_owned())
              children = next
            }
          }
          i -= 1
        }
        t.children = Some(children)
      }
    })
    renderer.rules["marp_emoji"] = if opts.shortcode == EmojiTwemoji {
      twemoji_renderer
    } else {
      fn(tokens, idx, _) { tokens[idx].content }
    }
  }
  if opts.unicode != EmojiOff {
    let re = emoji_split_regex()
    marpit.rule_after("inline", "marp_unicode_emoji", fn(_, state) {
      for t in state.tokens {
        if t.type_ != "inline" {
          continue
        }
        guard t.children is Some(children) else { continue }
        let next = []
        for c in children {
          if c.type_ != "text" {
            next.push(c)
            continue
          }
          for idx, part in re.split(c.content) {
            let text = part.unwrap_or("")
            if text.length() == 0 {
              continue
            }
            let nt = copy_token(c)
            nt.content = text
            nt.type_ = if idx % 2 == 1 { "marp_unicode_emoji" } else { "text" }
            next.push(nt)
          }
        }
        t.children = Some(next)
      }
    })
    renderer.rules["marp_unicode_emoji"] = fn(tokens, idx, _) {
      tokens[idx].content
    }
    if opts.unicode == EmojiTwemoji {
      renderer.rules["marp_unicode_emoji"] = twemoji_renderer
      for name in ["code_inline", "code_block", "fence"] {
        let original = renderer.rules.get(name)
        renderer.rules[name] = fn(tokens, idx, r) {
          let html = match original {
            Some(f) => f(tokens, idx, r)
            None => r.render_token(tokens, idx)
          }
          wrap_code_emoji(html, opts)
        }
      }
    }
  }
}
