// Converts a cmark document into a markdown-it compatible token stream
// (markdown-it's `parse` with the `commonmark` preset plus `table`,
// `strikethrough` and `linkify`, as enabled by Marp Core).
//
// Two of Marpit's block rules are parser-level overrides of `html_block`
// (`marpit_comment` in markdown/comment.js and `marpit_style_parse` in
// markdown/style/parse.js). Their line ranges match CommonMark HTML block
// types 2 and 1, so they are produced here from cmark's HTML blocks, and the
// inline `marpit_inline_comment` rule from raw inline HTML comments.

///|
priv struct Conv {
  src : String
  doc : @cmark.Doc
  tokens : Array[Token]
  mut level : Int32
  linkify : Bool
  /// markdown-it's `html` option: when false, raw HTML is plain text.
  html : Bool
  /// Marp Core's math plugin: `$...$` and `$$` blocks become
  /// `marp_math_inline` / `marp_math_block` tokens.
  math : Bool
  /// Open containers, outermost first, for stripping line prefixes.
  containers : Array[Container]
  /// Source offsets of line starts (computed on demand).
  line_starts : Array[Int32]
}

///|
priv enum Container {
  Quote
  Indent(Int32)
}

///|
/// Parse `src` into block tokens.
pub fn parse(
  src : String,
  linkify~ : Bool = true,
  html~ : Bool = true,
  math~ : Bool = false,
) -> Array[Token] {
  let doc = @cmark.Doc::from_string(src, strict=false, locs=true)
  let c : Conv = {
    src,
    doc,
    tokens: [],
    level: 0,
    linkify,
    html,
    math,
    containers: [],
    line_starts: [],
  }
  c.block(doc.block, false)
  c.tokens
}

///|
/// markdown-it's `parseInline`: returns the children of a single inline
/// token for `src`, parsing it as paragraph content only.
pub fn parse_inline(
  src : String,
  linkify~ : Bool = true,
  html~ : Bool = true,
  math~ : Bool = false,
) -> Array[Token] {
  // Escape a leading block marker by parsing behind a sentinel character so
  // that e.g. `# x` or `- x` stays inline text.
  let sentinel = "\u{E000}"
  let doc = @cmark.Doc::from_string(sentinel + src, strict=false, locs=true)
  let c : Conv = {
    src: sentinel + src,
    doc,
    tokens: [],
    level: 0,
    linkify,
    html,
    math,
    containers: [],
    line_starts: [],
  }
  let out = []
  c.collect_paragraph_inlines(doc.block, out)
  if out.get(0) is Some(t) &&
    t.type_ == "text" &&
    t.content.has_prefix(sentinel) {
    t.content = t.content[sentinel.length():].to_owned()
    if t.content == "" {
      out.remove(0) |> ignore
    }
  }
  out
}

///|
fn Conv::collect_paragraph_inlines(
  self : Conv,
  b : @cmark.Block,
  out : Array[Token],
) -> Unit {
  match b {
    Paragraph(p) => {
      if out.length() > 0 {
        out.push(Token::new("softbreak", "br", 0))
      }
      let content = match inline_span(p.v.inline) {
        Some((a, b)) => self.slice(a, b)
        None => ""
      }
      out.append(self.inline_children_math(content, p.v.inline))
    }
    Blocks(bs) =>
      for x in bs.v {
        self.collect_paragraph_inlines(x, out)
      }
    _ => ()
  }
}

///|
fn Conv::push(
  self : Conv,
  type_ : String,
  tag : String,
  nesting : Int32,
) -> Token {
  let t = Token::new(type_, tag, nesting)
  if nesting < 0 {
    self.level -= 1
  }
  t.level = self.level
  if nesting > 0 {
    self.level += 1
  }
  t.block = true
  self.tokens.push(t)
  t
}

///|
fn map_of(meta : @cmark_base.Meta) -> (Int32, Int32)? {
  let loc = meta.loc
  if loc.is_none() {
    None
  } else {
    Some((loc.first_line.0 - 1, loc.last_line.0))
  }
}

///|
fn Conv::slice(self : Conv, first : Int32, last : Int32) -> String {
  if first < 0 || last < first || last >= self.src.length() {
    ""
  } else {
    self.src[first:last + 1].to_owned()
  }
}

///|
/// The source span (first, last code unit) covered by an inline.
fn inline_span(i : @cmark.Inline) -> (Int32, Int32)? {
  let loc = i.meta().loc
  if !loc.is_none() && !loc.is_empty() {
    return Some((loc.first_ccode, loc.last_ccode))
  }
  match i {
    Inlines(seq) => {
      let mut ret : (Int32, Int32)? = None
      for x in seq.v {
        match (ret, inline_span(x)) {
          (None, s) => ret = s
          (Some((a, b)), Some((c, d))) =>
            ret = Some((if a < c { a } else { c }, if b > d { b } else { d }))
          (Some(_), None) => ()
        }
      }
      ret
    }
    _ => None
  }
}

///|
fn Conv::block(self : Conv, b : @cmark.Block, tight : Bool) -> Unit {
  match b {
    BlankLine(_) | LinkRefDefinition(_) | ExtFootnoteDefinition(_) => ()
    Blocks(bs) =>
      for x in bs.v {
        self.block(x, tight)
      }
    Paragraph(p) => self.paragraph(p.v.inline, p.meta, tight)
    Heading(h) => {
      let tag = "h\{h.v.level}"
      let open = self.push("heading_open", tag, 1)
      open.markup = match h.v.layout {
        Atx(_) => "#".repeat(h.v.level)
        Setext(_) => if h.v.level == 1 { "=" } else { "-" }
      }
      open.map = map_of(h.meta)
      self.inline_token(h.v.inline, h.meta)
      self.push("heading_close", tag, -1).markup = open.markup
    }
    ThematicBreak(t) => {
      let hr = self.push("hr", "hr", 0)
      hr.map = map_of(t.meta)
      let layout = t.v.layout.trim().to_owned()
      hr.markup = if layout == "" {
        "---"
      } else {
        layout.replace_all(old=" ", new="").replace_all(old="\t", new="")
      }
    }
    CodeBlock(cb) => self.code(cb.v, cb.meta)
    ExtMathBlock(cb) =>
      if cb.v.info_string is Some(_) {
        self.code(cb.v, cb.meta)
      } else if self.math {
        // marp-core `parseMathBlock`: the lines between the `$$` markers,
        // each followed by a newline.
        let t = self.push("marp_math_block", "math", 0)
        t.markup = "$$"
        t.map = map_of(cb.meta)
        let buf = StringBuilder()
        for l in cb.v.code {
          buf.write_string(l.v)
          buf.write_char('\n')
        }
        t.content = buf.to_string()
      } else {
        // Without a math plugin, `$$` blocks are paragraph text.
        let open = self.push("paragraph_open", "p", 1)
        open.map = map_of(cb.meta)
        let t = self.push("inline", "", 0)
        let lines = ["$$"]
        for l in cb.v.code {
          lines.push(l.v)
        }
        lines.push("$$")
        t.content = lines.join("\n")
        let children = []
        for i, l in lines {
          if i > 0 {
            children.push(Token::new("softbreak", "br", 0))
          }
          let tx = Token::new("text", "", 0)
          tx.content = l
          children.push(tx)
        }
        t.children = Some(children)
        self.push("paragraph_close", "p", -1) |> ignore
      }
    HtmlBlock(h) => self.html_block(h.v, h.meta)
    BlockQuote(q) => {
      let open = self.push("blockquote_open", "blockquote", 1)
      open.markup = ">"
      open.map = map_of(q.meta)
      self.containers.push(Quote)
      self.block(q.v.block, false)
      self.containers.pop() |> ignore
      self.push("blockquote_close", "blockquote", -1).markup = ">"
    }
    List(l) => self.list(l.v, l.meta)
    ExtTable(t) => self.table(t.v, t.meta)
  }
}

///|
fn Conv::paragraph(
  self : Conv,
  inline : @cmark.Inline,
  meta : @cmark_base.Meta,
  hidden : Bool,
) -> Unit {
  if self.math && self.paragraph_with_math_blocks(inline, meta, hidden) {
    return
  }
  let open = self.push("paragraph_open", "p", 1)
  open.hidden = hidden
  open.map = map_of(meta)
  self.inline_token(inline, meta)
  self.push("paragraph_close", "p", -1).hidden = hidden
}

///|
fn Conv::inline_token(
  self : Conv,
  inline : @cmark.Inline,
  meta : @cmark_base.Meta,
) -> Unit {
  let t = self.push("inline", "", 0)
  t.map = map_of(meta)
  t.content = match self.paragraph_lines(inline, meta) {
    // markdown-it's content excludes container prefixes of later lines
    Some((lines, _)) if lines.length() > 1 => lines.join("\n").trim().to_owned()
    _ =>
      match inline_span(inline) {
        Some((a, b)) => self.slice(a, b)
        None => ""
      }
  }
  t.children = Some(self.inline_children_math(t.content, inline))
}

///|
fn Conv::code(
  self : Conv,
  cb : @cmark.CodeBlock,
  meta : @cmark_base.Meta,
) -> Unit {
  let content = StringBuilder()
  for l in cb.code {
    content.write_string(l.v)
    content.write_char('\n')
  }
  match cb.layout {
    Indented => {
      let t = self.push("code_block", "code", 0)
      t.content = content.to_string()
      t.map = map_of(meta)
    }
    Fenced(_) => {
      let t = self.push("fence", "code", 0)
      t.content = content.to_string()
      t.map = map_of(meta)
      t.info = match cb.info_string {
        Some(i) => i.v.trim().to_owned()
        None => ""
      }
      let (ch, n) = cb.make_fence()
      t.markup = ch.to_string().repeat(n)
    }
  }
}

///|
/// The content of the first HTML comment in `s`, as matched by Marpit's
/// `/<!--+\s*([\s\S]*?)\s*--+>/` and trimmed.
pub fn comment_content(s : String) -> String? {
  guard s.find("<!--") is Some(start) else { return None }
  let len = s.length()
  let mut i = start + 4
  while i < len && s.code_unit_at(i) == '-' {
    i += 1
  }
  while i < len && is_space_code(s.code_unit_at(i).to_int()) {
    i += 1
  }
  let content_start = i
  for p = content_start; p < len; p = p + 1 {
    // Does `\s*--+>` match at `p`?
    let mut q = p
    while q < len && is_space_code(s.code_unit_at(q).to_int()) {
      q += 1
    }
    let dash_start = q
    while q < len && s.code_unit_at(q) == '-' {
      q += 1
    }
    if q - dash_start >= 2 && q < len && s.code_unit_at(q) == '>' {
      return Some(s[content_start:p].trim().to_owned())
    }
  }
  None
}

///|
fn is_space_code(c : Int32) -> Bool {
  c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0x0C || c == 0x0B
}

///|
fn Conv::html_block(
  self : Conv,
  h : @cmark.HtmlBlock,
  meta : @cmark_base.Meta,
) -> Unit {
  let markup = StringBuilder()
  for l in h.0 {
    markup.write_string(l.v)
    markup.write_char('\n')
  }
  let markup = markup.to_string()
  let head = markup.trim_start(chars=" \t").to_owned()
  if head.has_prefix("<!--") {
    let t = self.push("marpit_comment", "", 0)
    t.block = false
    t.map = map_of(meta)
    t.markup = markup
    t.hidden = true
    t.content = comment_content(markup).unwrap_or("")
    return
  }
  let lower = head.to_lower()
  if lower.has_prefix("<style") &&
    (
      lower.length() == 6 ||
      is_space_code(lower.code_unit_at(6).to_int()) ||
      lower.code_unit_at(6) == '>'
    ) {
    let t = self.push("marpit_style", "", 0)
    t.block = false
    t.map = map_of(meta)
    t.markup = markup
    t.hidden = true
    if match_style(markup) is Some((attrs, content)) {
      t.content = content.trim().to_owned()
      t.meta.marpit_style_scoped = has_word_ci(
        attrs.trim().to_owned(),
        "scoped",
      )
    }
    return
  }
  if !self.html {
    // Without the `html` option markdown-it parses the lines as a paragraph.
    let open = self.push("paragraph_open", "p", 1)
    open.map = map_of(meta)
    open.block = true
    let inline = self.push("inline", "", 0)
    inline.map = map_of(meta)
    inline.block = true
    let text = markup.trim_end(chars="\n").to_owned()
    inline.content = text
    let children = []
    for i, line in text.split("\n").collect() {
      if i > 0 {
        children.push(Token::new("softbreak", "br", 0))
      }
      push_text(children, line.trim_start(chars=" \t").to_owned())
    }
    inline.children = Some(children)
    let close = self.push("paragraph_close", "p", -1)
    close.block = true
    return
  }
  let t = self.push("html_block", "", 0)
  t.map = map_of(meta)
  t.content = markup
}

///|
/// `/<style([\s\S]*?)>([\s\S]*?)<\/style>/i`
fn match_style(s : String) -> (String, String)? {
  let lower = s.to_lower()
  guard lower.find("<style") is Some(open) else { return None }
  let attr_start = open + 6
  guard lower[attr_start:].find(">") is Some(gt) else { return None }
  let gt = attr_start + gt
  guard lower[gt + 1:].find("</style>") is Some(close) else { return None }
  let close = gt + 1 + close
  Some((s[attr_start:gt].to_owned(), s[gt + 1:close].to_owned()))
}

///|
/// `/\b<word>\b/i`
fn has_word_ci(s : String, word : String) -> Bool {
  let s = s.to_lower()
  let is_word = fn(c : Int32) {
    (c >= 0x30 && c <= 0x39) ||
    (c >= 0x41 && c <= 0x5A) ||
    (c >= 0x61 && c <= 0x7A) ||
    c == 0x5F
  }
  let mut from = 0
  while from <= s.length() - word.length() {
    guard s[from:].find(word) is Some(off) else { return false }
    let i = from + off
    let j = i + word.length()
    let before_ok = i == 0 || !is_word(s.code_unit_at(i - 1).to_int())
    let after_ok = j >= s.length() || !is_word(s.code_unit_at(j).to_int())
    if before_ok && after_ok {
      return true
    }
    from = i + 1
  }
  false
}

///|
fn Conv::list(
  self : Conv,
  l : @cmark.BlockList,
  meta : @cmark_base.Meta,
) -> Unit {
  let (type_, tag, markup) = match l.ty {
    Unordered(c) => ("bullet_list", "ul", c.to_string())
    Ordered(_, c) => ("ordered_list", "ol", c.to_string())
  }
  let open = self.push(type_ + "_open", tag, 1)
  open.markup = markup
  open.map = map_of(meta)
  if l.ty is Ordered(start, _) && start != 1 {
    open.attr_set("start", start.to_string())
  }
  for item in l.items {
    let li = self.push("list_item_open", "li", 1)
    li.markup = markup
    li.map = map_of(item.meta)
    if l.ty is Ordered(_, _) {
      let digits = StringBuilder()
      for c in item.v.marker.v {
        if c.is_ascii_digit() {
          digits.write_char(c)
        }
      }
      // markdown-it stores the parsed number (without leading zeros).
      let d = digits.to_string().trim_start(chars="0").to_owned()
      li.info = if d == "" { "0" } else { d }
    }
    let first_child = self.tokens.length()
    self.containers.push(
      Indent(
        item.v.before_marker + item.v.marker.v.length() + item.v.after_marker,
      ),
    )
    self.block(item.v.block, l.tight)
    self.containers.pop() |> ignore
    if item.v.ext_task_marker is Some(mark) {
      // markdown-it has no task lists: restore the marker as text.
      for k in first_child..<self.tokens.length() {
        let t = self.tokens[k]
        if t.type_ == "inline" {
          let prefix = "[\{mark.v}] "
          let children = t.children.unwrap_or([])
          if children.get(0) is Some(first) && first.type_ == "text" {
            first.content = prefix + first.content
          } else {
            let tx = Token::new("text", "", 0)
            tx.content = prefix
            children.insert(0, tx)
            t.children = Some(children)
          }
          t.content = prefix + t.content
          break
        }
      }
    }
    self.push("list_item_close", "li", -1).markup = markup
  }
  self.push(type_ + "_close", tag, -1).markup = markup
}

///|
fn Conv::table(self : Conv, t : @cmark.Table, meta : @cmark_base.Meta) -> Unit {
  let mut aligns : Array[@cmark.TableAlign?] = []
  let mut header : Array[@cmark.Inline]? = None
  let body : Array[Array[@cmark.Inline]] = []
  for row in t.rows {
    match row.0.v {
      Header(cells) =>
        if header is None {
          header = Some(cells.to_array().map(fn(c) { c.0 }))
        } else {
          body.push(cells.to_array().map(fn(c) { c.0 }))
        }
      Sep(seps) =>
        if aligns.is_empty() {
          aligns = seps.to_array().map(fn(s) { s.v.0.0 })
        }
      Data(cells) => body.push(cells.to_array().map(fn(c) { c.0 }))
    }
  }
  guard header is Some(header) else { return }
  let cols = header.length()
  let open = self.push("table_open", "table", 1)
  open.map = map_of(meta)
  self.push("thead_open", "thead", 1) |> ignore
  self.table_row(header, "th", aligns, cols)
  self.push("thead_close", "thead", -1) |> ignore
  if !body.is_empty() {
    self.push("tbody_open", "tbody", 1) |> ignore
    for r in body {
      self.table_row(r, "td", aligns, cols)
    }
    self.push("tbody_close", "tbody", -1) |> ignore
  }
  self.push("table_close", "table", -1) |> ignore
}

///|
fn Conv::table_row(
  self : Conv,
  cells : Array[@cmark.Inline],
  tag : String,
  aligns : Array[@cmark.TableAlign?],
  cols : Int32,
) -> Unit {
  self.push("tr_open", "tr", 1) |> ignore
  for i in 0..<cols {
    let open = self.push(tag + "_open", tag, 1)
    match aligns.get(i) {
      Some(Some(Left)) => open.attr_set("style", "text-align:left")
      Some(Some(Center)) => open.attr_set("style", "text-align:center")
      Some(Some(Right)) => open.attr_set("style", "text-align:right")
      _ => ()
    }
    let t = self.push("inline", "", 0)
    match cells.get(i) {
      Some(cell) => {
        t.content = match inline_span(cell) {
          Some((a, b)) => self.slice(a, b).trim().to_owned()
          None => ""
        }
        t.children = Some(self.inline_children_math(t.content, cell))
      }
      None => t.children = Some([])
    }
    self.push(tag + "_close", tag, -1) |> ignore
  }
  self.push("tr_close", "tr", -1) |> ignore
}

// Inline conversion

///|
fn push_text(out : Array[Token], s : String) -> Unit {
  if s == "" {
    return
  }
  if out.last() is Some(last) && last.type_ == "text" {
    last.content = last.content + s
  } else {
    let t = Token::new("text", "", 0)
    t.content = s
    out.push(t)
  }
}

///|
fn Conv::inline_children(self : Conv, i : @cmark.Inline) -> Array[Token] {
  let out = []
  self.inline(i, out)
  if self.linkify {
    linkify(out)
  } else {
    out
  }
}

///|
/// `inline_children` with marp-core's inline math rule applied to `content`,
/// the markdown-it source of the inline token.
fn Conv::inline_children_math(
  self : Conv,
  content : String,
  i : @cmark.Inline,
) -> Array[Token] {
  guard self.math && content.contains("$") else {
    return self.inline_children(i)
  }
  guard scan_inline_math(content, self.html) is Some(_) else {
    return self.inline_children(i)
  }
  self.content_children(content)
}

///|
/// Parses `content` as the inline content of one paragraph (with the inline
/// math rule when enabled).
fn Conv::content_children(self : Conv, content : String) -> Array[Token] {
  let (rewritten, maths) = if self.math {
    scan_inline_math(content, self.html).unwrap_or((content, []))
  } else {
    (content, [])
  }
  let sentinel = "\u{E001}"
  let src = sentinel + rewritten
  let doc = @cmark.Doc::from_string(
    src,
    defs=self.doc.defs,
    strict=false,
    locs=true,
  )
  let c : Conv = {
    ..self,
    src,
    doc,
    tokens: [],
    level: 0,
    math: false,
    containers: [],
    line_starts: [],
  }
  let out = []
  c.collect_paragraph_inlines(doc.block, out)
  if out.get(0) is Some(t) &&
    t.type_ == "text" &&
    t.content.has_prefix(sentinel) {
    t.content = t.content[sentinel.length():].to_owned()
    if t.content == "" {
      out.remove(0) |> ignore
    }
  }
  substitute_math(out, maths)
}

///|
fn Conv::link_def(self : Conv, l : @cmark.InlineLink) -> @cmark.LinkDefinition? {
  match l.reference {
    Inline(ld) => Some(ld.v)
    Ref(_, _, _) =>
      match l.reference_definition(self.doc.defs) {
        Some(LinkDef(ld)) => Some(ld.v)
        _ => None
      }
  }
}

///|
fn link_title(ld : @cmark.LinkDefinition) -> String? {
  ld.title.map(fn(title) { title.iter().map(fn(t) { t.node.v }).join("\n") })
}

///|
fn Conv::raw_or_children(
  self : Conv,
  i : @cmark.Inline,
  inner : @cmark.Inline,
  out : Array[Token],
) -> Unit {
  match inline_span(i) {
    Some((a, b)) => push_text(out, self.slice(a, b))
    None => self.inline(inner, out)
  }
}

///|
fn Conv::inline(self : Conv, i : @cmark.Inline, out : Array[Token]) -> Unit {
  match i {
    Text(t) => push_text(out, t.v)
    Inlines(seq) =>
      for x in seq.v {
        self.inline(x, out)
      }
    Break(b) =>
      match b.v.ty {
        Hard => out.push(Token::new("hardbreak", "br", 0))
        Soft => out.push(Token::new("softbreak", "br", 0))
      }
    CodeSpan(cs) => {
      let t = Token::new("code_inline", "code", 0)
      t.content = cs.v.code()
      t.markup = "`".repeat(cs.v.backticks)
      out.push(t)
    }
    Emphasis(e) => {
      let m = e.v.delim.to_string()
      let o = Token::new("em_open", "em", 1)
      o.markup = m
      out.push(o)
      self.inline(e.v.inline, out)
      let c = Token::new("em_close", "em", -1)
      c.markup = m
      out.push(c)
    }
    StrongEmphasis(e) => {
      let m = e.v.delim.to_string().repeat(2)
      let o = Token::new("strong_open", "strong", 1)
      o.markup = m
      out.push(o)
      self.inline(e.v.inline, out)
      let c = Token::new("strong_close", "strong", -1)
      c.markup = m
      out.push(c)
    }
    ExtStrikethrough(s) => {
      let o = Token::new("s_open", "s", 1)
      o.markup = "~~"
      out.push(o)
      self.inline(s.v.0, out)
      let c = Token::new("s_close", "s", -1)
      c.markup = "~~"
      out.push(c)
    }
    Link(l) =>
      match self.link_def(l.v) {
        Some(ld) => {
          let href = normalize_link(ld.dest.map(fn(d) { d.v }).unwrap_or(""))
          if !validate_link(href) {
            self.raw_or_children(i, l.v.text, out)
            return
          }
          let o = Token::new("link_open", "a", 1)
          o.attrs.push(("href", href))
          if link_title(ld) is Some(title) {
            o.attrs.push(("title", title))
          }
          out.push(o)
          // Linkify never runs inside links: convert children separately.
          let inner = []
          self.inline(l.v.text, inner)
          out.append(inner)
          out.push(Token::new("link_close", "a", -1))
        }
        None => self.raw_or_children(i, l.v.text, out)
      }
    Image(l) =>
      match self.link_def(l.v) {
        Some(ld) => {
          let src = normalize_link(ld.dest.map(fn(d) { d.v }).unwrap_or(""))
          if !validate_link(src) {
            self.raw_or_children(i, l.v.text, out)
            return
          }
          let t = Token::new("image", "img", 0)
          t.attrs.push(("src", src))
          t.attrs.push(("alt", ""))
          if link_title(ld) is Some(title) {
            t.attrs.push(("title", title))
          }
          let children = []
          self.inline(l.v.text, children)
          t.children = Some(children)
          t.content = match inline_span(l.v.text) {
            Some((a, b)) => self.slice(a, b)
            None => render_inline_as_text(children)
          }
          out.push(t)
        }
        None => self.raw_or_children(i, l.v.text, out)
      }
    RawHtml(h) => {
      let html = h.v.0.iter().map(fn(t) { t.to_string() }).join("\n")
      let html = match inline_span(i) {
        Some((a, b)) => self.slice(a, b)
        None => html
      }
      if html.has_prefix("<!--") {
        let t = Token::new("marpit_comment", "", 0)
        t.hidden = true
        t.markup = html
        t.content = comment_content(html).unwrap_or("")
        out.push(t)
      } else if self.html {
        let t = Token::new("html_inline", "", 0)
        t.content = html
        out.push(t)
      } else {
        push_text(out, html)
      }
    }
    Autolink(a) => {
      let url = a.v.link.v
      let full = if a.v.is_email { "mailto:" + url } else { url }
      let href = normalize_link(full)
      if !validate_link(href) {
        push_text(out, "<" + url + ">")
        return
      }
      let o = Token::new("link_open", "a", 1)
      o.attrs.push(("href", href))
      o.markup = "autolink"
      o.info = "auto"
      out.push(o)
      let tx = Token::new("text", "", 0)
      tx.content = normalize_link_text(url)
      out.push(tx)
      let c = Token::new("link_close", "a", -1)
      c.markup = "autolink"
      c.info = "auto"
      out.push(c)
    }
    ExtMathSpan(m) =>
      // No math plugin: keep the source text. (With the plugin, inline math
      // is found by `inline_children_math`.)
      match inline_span(i) {
        Some((a, b)) => push_text(out, self.slice(a, b))
        None => {
          let d = if m.v.display { "$$" } else { "$" }
          push_text(out, d + m.v.tex() + d)
        }
      }
  }
}

///|
/// markdown-it's `renderInlineAsText`.
pub fn render_inline_as_text(tokens : Array[Token]) -> String {
  let b = StringBuilder()
  for t in tokens {
    match t.type_ {
      "text" => b.write_string(t.content)
      "image" => b.write_string(render_inline_as_text(t.children.unwrap_or([])))
      "html_inline" | "html_block" => b.write_string(t.content)
      "softbreak" | "hardbreak" => b.write_char('\n')
      _ => ()
    }
  }
  b.to_string()
}
