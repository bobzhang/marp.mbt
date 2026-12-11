// Port of markdown-it's `Token` (lib/token.mjs), with typed slots for the
// metadata Marpit and Marp Core attach to `token.meta`.

///|
/// Parsed Marpit image options (`token.meta.marpitImage`).
pub(all) struct ImageOption {
  content : String
  index : Int32
  leading : String
  mut consumed : Bool
}

///|
pub(all) struct ImageMeta {
  mut url : String
  mut options : Array[ImageOption]
  mut size : String?
  mut width : String?
  mut height : String?
  mut filters : Array[(String, String)]
  mut filter : String?
  mut background : Bool
  mut background_size : String?
  mut background_split : String?
  mut background_split_size : String?
  mut background_direction : String?
}

///|
pub fn ImageMeta::new(url : String) -> ImageMeta {
  {
    url,
    options: [],
    size: None,
    width: None,
    height: None,
    filters: [],
    filter: None,
    background: false,
    background_size: None,
    background_split: None,
    background_split_size: None,
    background_direction: None,
  }
}

///|
pub(all) struct BackgroundImage {
  filter : String?
  height : String?
  size : String?
  url : String
  width : String?
  alt : String
}

///|
pub(all) struct BackgroundMeta {
  direction : String?
  height : String?
  images : Array[BackgroundImage]
  open : Token
  split : String?
  split_size : String?
  width : String?
}

///|
pub(all) struct ScopedStyle {
  mut key : String
  keyframe_set : Array[String]
  mut styles : Array[String]
}

///|
pub(all) struct Meta {
  mut marpit_slide : Int32?
  mut marpit_slide_total : Int32?
  /// `1` for the slide opening element, `-1` for the closing one.
  mut marpit_slide_element : Int32?
  /// Directives applied to the slide (values follow JS semantics).
  mut marpit_directives : Map[String, Json]?
  /// Directives parsed from a comment (`marpitParsedDirectives`).
  mut marpit_parsed_directives : Map[String, Json]?
  mut marpit_comment_parsed : String?
  mut marpit_header : String?
  mut marpit_footer : String?
  /// For `marpit_style` tokens: whether `<style scoped>` was used.
  mut marpit_style_scoped : Bool
  /// For slide tokens: scoped styles collected in the slide.
  mut marpit_scoped_styles : ScopedStyle?
  mut marpit_image : ImageMeta?
  mut marpit_background : BackgroundMeta?
  mut marpit_background_alt : String?
  /// `Some(0)` marks a fragment before numbering.
  mut marpit_fragment : Int32?
  mut marp_auto_scaling : Bool
  mut marp_core_script_tokens : Array[Token]
}

///|
pub fn Meta::new() -> Meta {
  {
    marpit_slide: None,
    marpit_slide_total: None,
    marpit_slide_element: None,
    marpit_directives: None,
    marpit_parsed_directives: None,
    marpit_comment_parsed: None,
    marpit_header: None,
    marpit_footer: None,
    marpit_style_scoped: false,
    marpit_scoped_styles: None,
    marpit_image: None,
    marpit_background: None,
    marpit_background_alt: None,
    marpit_fragment: None,
    marp_auto_scaling: false,
    marp_core_script_tokens: [],
  }
}

///|
pub(all) struct Token {
  mut type_ : String
  mut tag : String
  mut attrs : Array[(String, String)]
  mut map : (Int32, Int32)?
  mut nesting : Int32
  mut level : Int32
  mut children : Array[Token]?
  mut content : String
  mut markup : String
  mut info : String
  mut meta : Meta
  mut block : Bool
  mut hidden : Bool
}

///|
pub fn Token::new(type_ : String, tag : String, nesting : Int32) -> Token {
  {
    type_,
    tag,
    attrs: [],
    map: None,
    nesting,
    level: 0,
    children: None,
    content: "",
    markup: "",
    info: "",
    meta: Meta::new(),
    block: false,
    hidden: false,
  }
}

///|
pub fn Token::attr_index(self : Token, name : String) -> Int32 {
  for i, a in self.attrs {
    if a.0 == name {
      return i
    }
  }
  -1
}

///|
pub fn Token::attr_get(self : Token, name : String) -> String? {
  let idx = self.attr_index(name)
  if idx >= 0 {
    Some(self.attrs[idx].1)
  } else {
    None
  }
}

///|
pub fn Token::attr_set(self : Token, name : String, value : String) -> Unit {
  let idx = self.attr_index(name)
  if idx < 0 {
    self.attrs.push((name, value))
  } else {
    self.attrs[idx] = (name, value)
  }
}

///|
pub fn Token::attr_push(self : Token, name : String, value : String) -> Unit {
  self.attrs.push((name, value))
}

///|
pub fn Token::attr_join(self : Token, name : String, value : String) -> Unit {
  let idx = self.attr_index(name)
  if idx < 0 {
    self.attrs.push((name, value))
  } else {
    self.attrs[idx] = (name, self.attrs[idx].1 + " " + value)
  }
}

///|
pub fn Token::attr_delete(self : Token, name : String) -> Unit {
  let idx = self.attr_index(name)
  if idx >= 0 {
    self.attrs.remove(idx) |> ignore
  }
}

///|
/// Port of Marpit's `wrapTokens` helper. `attrs` with a `None` value are
/// skipped like `null`/`undefined` in JS.
pub fn wrap_tokens(
  type_ : String,
  tag : String,
  attrs~ : Array[(String, String?)] = [],
  open_meta? : Meta,
  close_meta? : Meta,
  open_block~ : Bool = false,
  close_block~ : Bool = false,
  open_map? : (Int32, Int32),
  tokens : Array[Token],
) -> Array[Token] {
  for t in tokens {
    t.level += 1
  }
  let open = Token::new(type_ + "_open", tag, 1)
  let close = Token::new(type_ + "_close", tag, -1)
  if open_meta is Some(m) {
    open.meta = m
  }
  if close_meta is Some(m) {
    close.meta = m
  }
  open.block = open_block
  close.block = close_block
  if open_map is Some(m) {
    open.map = Some(m)
  }
  for a in attrs {
    if a.1 is Some(v) {
      open.attr_set(a.0, v)
    }
  }
  let ret = [open]
  ret.append(tokens)
  ret.push(close)
  ret
}
