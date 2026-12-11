// Port of highlight.js 11 `_highlight`, `highlightAuto`, the token tree
// emitter and the HTML renderer.

///|
priv enum TNode {
  Text(String)
  Node(TreeNode)
  Undefined
}

///|
priv struct TreeNode {
  mut scope : String?
  children : Array[TNode]
}

///|
priv struct Emitter {
  root : TreeNode
  stack : Array[TreeNode]
}

///|
fn Emitter::new() -> Emitter {
  let root = { scope: None, children: [], }
  { root, stack: [root], }
}

///|
fn Emitter::top(self : Emitter) -> TreeNode {
  self.stack[self.stack.length() - 1]
}

///|
fn Emitter::add_text(self : Emitter, text : String) -> Unit {
  if text != "" {
    self.top().children.push(Text(text))
  }
}

///|
fn Emitter::open_node(self : Emitter, scope : String) -> Unit {
  let node = { scope: Some(scope), children: [], }
  self.top().children.push(Node(node))
  self.stack.push(node)
}

///|
fn Emitter::close_node(self : Emitter) -> Unit {
  if self.stack.length() > 1 {
    self.stack.pop() |> ignore
  }
}

///|
fn Emitter::add_sublanguage(
  self : Emitter,
  other : Emitter,
  name : String?,
) -> Unit {
  let node = other.root
  if name is Some(n) {
    node.scope = Some("language:" + n)
  }
  self.top().children.push(Node(node))
}

///|
fn Emitter::finalize(self : Emitter) -> Unit {
  while self.stack.length() > 1 {
    self.stack.pop() |> ignore
  }
}

///|
pub fn escape_html(s : String) -> String {
  let buf = StringBuilder()
  for c in s {
    match c {
      '&' => buf.write_string("&amp;")
      '<' => buf.write_string("&lt;")
      '>' => buf.write_string("&gt;")
      '"' => buf.write_string("&quot;")
      '\'' => buf.write_string("&#x27;")
      _ => buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
fn scope_to_css_class(name : String) -> String {
  if name.has_prefix("language:") {
    return "language-" + name.unsafe_substring(start=9, end=name.length())
  }
  if name.contains(".") {
    let pieces = name.split(".").map(p => p.to_owned()).collect()
    let out = ["hljs-" + pieces[0]]
    for i in 1..<pieces.length() {
      out.push(pieces[i] + "_".repeat(i))
    }
    return out.join(" ")
  }
  "hljs-" + name
}

///|
fn render_node(buf : StringBuilder, node : TreeNode) -> Unit {
  if node.scope is Some(s) {
    buf.write_string("<span class=\"" + scope_to_css_class(s) + "\">")
  }
  for child in node.children {
    match child {
      Text(t) => buf.write_string(escape_html(t))
      Node(n) => render_node(buf, n)
      Undefined => ()
    }
  }
  if node.scope is Some(_) {
    buf.write_string("</span>")
  }
}

///|
fn Emitter::to_html(self : Emitter) -> String {
  let buf = StringBuilder()
  render_node(buf, self.root)
  buf.to_string()
}

// --- languages -------------------------------------------------------------

///|
let decoded_languages : Map[String, Obj] = Map([])

///|
let alias_map_cache : Ref[Map[String, String]?] = Ref(None)

///|
fn alias_map() -> Map[String, String] {
  match alias_map_cache.val {
    Some(m) => m
    None => {
      let m = Map([])
      for pair in language_aliases {
        m[pair.0] = pair.1
      }
      alias_map_cache.val = Some(m)
      m
    }
  }
}

///|
fn language_by_name(name : String) -> Obj? {
  match decoded_languages.get(name) {
    Some(l) => Some(l)
    None =>
      match language_names.search(name) {
        Some(i) => {
          let lang = decode_language(language_sources[i])
          if !lang.truthy("name") {
            lang.set("name", Str(name))
          }
          decoded_languages[name] = lang
          Some(lang)
        }
        None => None
      }
  }
}

///|
/// `getLanguage(name)`: the registered name a language name or alias
/// resolves to (case-insensitive).
pub fn resolve_language(name : String) -> String? {
  let n = name.to_lower()
  if language_names.contains(n) {
    Some(n)
  } else {
    match alias_map().get(n) {
      Some(l) => Some(l)
      None => None
    }
  }
}

///|
/// Registered language names, in registration order.
pub fn list_languages() -> Array[String] {
  language_names.copy()
}

// --- highlighting ------------------------------------------------------------

///|
priv struct Frame {
  mode : Obj
  parent : Frame?
}

///|
pub struct HighlightResult {
  language : String?
  value : String
  relevance : Double
  illegal : Bool
  priv emitter : Emitter
  priv top : Frame?
}

///|
priv suberror HljsError {
  Illegal(String)
  Other(String)
}

///|
let mathematica_symbols_cache : Ref[Map[String, Unit]?] = Ref(None)

///|
fn mathematica_symbols() -> Map[String, Unit] {
  match mathematica_symbols_cache.val {
    Some(m) => m
    None => {
      let m = Map([])
      for line in mathematica_system_symbols.split("\n") {
        for s in line.split(" ") {
          m[s.to_owned()] = ()
        }
      }
      mathematica_symbols_cache.val = Some(m)
      m
    }
  }
}

///|
let callback_regexes : Ref[(@jsregex.Regex, @jsregex.Regex)?] = Ref(None)

///|
fn jsx_regexes() -> (@jsregex.Regex, @jsregex.Regex) {
  match callback_regexes.val {
    Some(r) => r
    None => {
      let r = (
        @jsregex.Regex::new("^\\s*=") catch {
          e => abort("\{e}")
        },
        @jsregex.Regex::new("^\\s+extends\\s+") catch {
          e => abort("\{e}")
        },
      )
      callback_regexes.val = Some(r)
      r
    }
  }
}

///|
/// `new Response(mode).data`
fn response_data(mode : Obj) -> Obj {
  match mode.obj("data") {
    Some(d) => d
    None => {
      let d = Obj::new()
      mode.set("data", Ref(d))
      d
    }
  }
}

///|
fn js_char_at(s : String, i : Int32) -> String? {
  if i >= 0 && i < s.length() {
    Some(s.unsafe_substring(start=i, end=i + 1))
  } else {
    None
  }
}

///|
/// Runs a language callback; returns true when the match is ignored.
fn run_callback(id : String, m : HMatch, mode : Obj) -> Bool {
  let data = response_data(mode)
  let opt = (s : String?) => {
    match s {
      Some(v) => Str(v)
      None => Null
    }
  }
  match id {
    "begin_match" => {
      data.set("_beginMatch", opt(m.group(1)))
      false
    }
    "php_begin_match" => {
      let v = match m.group(1) {
        Some(s) if s != "" => Some(s)
        _ => m.group(2)
      }
      data.set("_beginMatch", opt(v))
      false
    }
    "end_same_as_begin" => {
      let begin = data.get("_beginMatch")
      let now = opt(m.group(1))
      match (begin, now) {
        (Str(a), Str(b)) => a != b
        (Null, Null) => false
        _ => true
      }
    }
    "index_zero" => m.index != 0
    "skip_preceding_dot" => js_char_at(m.input, m.index - 1) is Some(".")
    "letter_boundary" => {
      if m.index == 0 {
        return false
      }
      let c = m.input.code_unit_at(m.index - 1)
      if (c >= '0' && c <= '9') || c == '_' {
        return false
      }
      true
    }
    "mathematica_symbol" => !mathematica_symbols().contains(m.lexeme())
    "jsx_tag" => {
      let lexeme = m.lexeme()
      let after = lexeme.length() + m.index
      let next = js_char_at(m.input, after)
      if next is Some("<" | ",") {
        return true
      }
      if next is Some(">") {
        let tag = "</" + lexeme.unsafe_substring(start=1, end=lexeme.length())
        let rest = m.input.unsafe_substring(start=after, end=m.input.length())
        if !rest.contains(tag) {
          return true
        }
      }
      let after_match = m.input.unsafe_substring(
        start=after,
        end=m.input.length(),
      )
      let (eq_re, extends_re) = jsx_regexes()
      if eq_re.is_match(after_match) {
        return true
      }
      if extends_re.exec(after_match) is Some(em) && em.index == 0 {
        return true
      }
      false
    }
    _ => false
  }
}

///|
priv struct State {
  language : Obj
  code : String
  ignore_illegals : Bool
  emitter : Emitter
  mut top : Frame
  mut mode_buffer : String
  mut relevance : Double
  mut resume_scan_at_same_position : Bool
  keyword_hits : Map[String, Int32]
  continuations : Map[String, Frame]
  mut last_type : String
  mut last_index : Int32
  mut iterations : Int32
}

///|
fn State::class_alias(self : State, scope : String) -> String {
  match self.language.obj("classNameAliases") {
    Some(a) =>
      match a.get(scope) {
        Str(s) if s != "" => s
        _ => scope
      }
    None => scope
  }
}

///|
fn State::process_keywords(self : State) -> Unit {
  let top = self.top.mode
  guard top.get("keywords") is Keywords(keywords) else {
    self.emitter.add_text(self.mode_buffer)
    return
  }
  guard top.get("keywordPatternRe") is Regex(re) else {
    self.emitter.add_text(self.mode_buffer)
    return
  }
  let buffer = self.mode_buffer
  let ci = self.language.truthy("case_insensitive")
  let mut last_index = 0
  let buf = StringBuilder()
  let mut pos = 0
  while re.exec(buffer, start=pos) is Some(m) {
    buf.write_string(buffer.unsafe_substring(start=last_index, end=m.index))
    let m0 = m.matched()
    let word = if ci { m0.to_lower() } else { m0 }
    match keywords.get(word) {
      Some((kind, rel)) => {
        self.emitter.add_text(buf.to_string())
        buf.reset()
        let hits = self.keyword_hits.get(word).unwrap_or(0) + 1
        self.keyword_hits[word] = hits
        if hits <= 7 {
          self.relevance += rel
        }
        if kind.has_prefix("_") {
          buf.write_string(m0)
        } else {
          self.emit_keyword(Some(m0), self.class_alias(kind))
        }
      }
      None => buf.write_string(m0)
    }
    last_index = m.end
    pos = if m.end == m.index { m.end + 1 } else { m.end }
    if pos > buffer.length() {
      break
    }
  }
  buf.write_string(
    buffer.unsafe_substring(start=last_index, end=buffer.length()),
  )
  self.emitter.add_text(buf.to_string())
}

///|
fn State::process_sub_language(self : State) -> Unit {
  if self.mode_buffer == "" {
    return
  }
  let top = self.top.mode
  let result = match top.get("subLanguage") {
    Str(sub) => {
      if language_by_name(sub) is None {
        self.emitter.add_text(self.mode_buffer)
        return
      }
      let r = highlight_internal(
        sub,
        self.mode_buffer,
        true,
        self.continuations.get(sub),
      )
      if r.top is Some(t) {
        self.continuations[sub] = t
      }
      r
    }
    Arr(xs) =>
      highlight_auto_internal(
        self.mode_buffer,
        if xs.is_empty() {
          None
        } else {
          Some(xs.map(js_string))
        },
      )
    _ => highlight_auto_internal(self.mode_buffer, None)
  }
  if top.get("relevance") is Num(n) && n > 0.0 {
    self.relevance += result.relevance
  }
  self.emitter.add_sublanguage(result.emitter, result.language)
}

///|
fn State::process_buffer(self : State) -> Unit {
  match self.top.mode.get("subLanguage") {
    Null => self.process_keywords()
    _ => self.process_sub_language()
  }
  self.mode_buffer = ""
}

///|
fn State::emit_keyword(self : State, keyword : String?, scope : String) -> Unit {
  if keyword is Some("") {
    return
  }
  self.emitter.open_node(scope)
  match keyword {
    Some(k) => self.emitter.add_text(k)
    None => self.emitter.top().children.push(Undefined)
  }
  self.emitter.close_node()
}

///|
fn State::emit_multi_class(self : State, scope : Obj, m : HMatch) -> Unit {
  let emit = scope.obj("_emit").unwrap_or(Obj::new())
  let max = m.groups.length() - 1
  let mut i = 1
  while i <= max {
    if !emit.truthy(i.to_string()) {
      i += 1
      continue
    }
    let klass = match scope.get(i.to_string()) {
      Str(s) if s != "" => Some(self.class_alias(s))
      _ => None
    }
    let text = m.group(i)
    match klass {
      Some(k) => self.emit_keyword(text, k)
      None => {
        self.mode_buffer = text.unwrap_or("undefined")
        self.process_keywords()
        self.mode_buffer = ""
      }
    }
    i += 1
  }
}

///|
fn State::start_new_mode(self : State, mode : Obj, m : HMatch) -> Unit {
  if mode.get("scope") is Str(s) && s != "" {
    self.emitter.open_node(self.class_alias(s))
  }
  if mode.obj("beginScope") is Some(bs) {
    if bs.truthy("_wrap") {
      self.emit_keyword(
        Some(self.mode_buffer),
        self.class_alias(js_string(bs.get("_wrap"))),
      )
      self.mode_buffer = ""
    } else if bs.truthy("_multi") {
      self.emit_multi_class(bs, m)
      self.mode_buffer = ""
    }
  }
  self.top = { mode, parent: Some(self.top), }
}

///|
fn starts_with_match(re : Val, s : String) -> Bool {
  match re {
    Regex(r) => r.match_at(s, 0) is Some(_)
    _ => false
  }
}

///|
fn end_of_mode(frame : Frame, m : HMatch, remainder : String) -> Frame? {
  let mode = frame.mode
  let mut matched = starts_with_match(mode.get("endRe"), remainder)
  if matched {
    if mode.get("on:end") is Fn(id) {
      if run_callback(id, m, mode) {
        matched = false
      }
    }
    if matched {
      let mut f = frame
      while f.mode.truthy("endsParent") && f.parent is Some(p) {
        f = p
      }
      return Some(f)
    }
  }
  if mode.truthy("endsWithParent") {
    match frame.parent {
      Some(p) => return end_of_mode(p, m, remainder)
      None => return None
    }
  }
  None
}

///|
fn State::do_ignore(self : State, lexeme : String) -> Int32 {
  let matcher = match self.top.mode.get("matcher") {
    Matcher(mm) => mm
    _ => return 1
  }
  if matcher.regex_index == 0 {
    if lexeme.length() > 0 {
      self.mode_buffer = self.mode_buffer +
        lexeme.unsafe_substring(start=0, end=1)
    }
    1
  } else {
    self.resume_scan_at_same_position = true
    0
  }
}

///|
fn State::do_begin_match(self : State, m : HMatch) -> Int32 {
  let lexeme = m.lexeme()
  guard m.rule is Some(new_mode) else { return lexeme.length() }
  response_data(new_mode) |> ignore
  for key in ["__beforeBegin", "on:begin"] {
    if new_mode.get(key) is Fn(id) {
      if run_callback(id, m, new_mode) {
        return self.do_ignore(lexeme)
      }
    }
  }
  if new_mode.truthy("skip") {
    self.mode_buffer = self.mode_buffer + lexeme
  } else {
    if new_mode.truthy("excludeBegin") {
      self.mode_buffer = self.mode_buffer + lexeme
    }
    self.process_buffer()
    if !new_mode.truthy("returnBegin") && !new_mode.truthy("excludeBegin") {
      self.mode_buffer = lexeme
    }
  }
  self.start_new_mode(new_mode, m)
  if new_mode.truthy("returnBegin") {
    0
  } else {
    lexeme.length()
  }
}

///|
/// Returns None for NO_MATCH.
fn State::do_end_match(self : State, m : HMatch) -> Int32? {
  let lexeme = m.lexeme()
  let remainder = self.code.unsafe_substring(
    start=m.index,
    end=self.code.length(),
  )
  guard end_of_mode(self.top, m, remainder) is Some(end_mode) else {
    return None
  }
  let origin = self.top.mode
  let end_scope = origin.obj("endScope")
  match end_scope {
    Some(es) if es.truthy("_wrap") => {
      self.process_buffer()
      self.emit_keyword(Some(lexeme), js_string(es.get("_wrap")))
    }
    Some(es) if es.truthy("_multi") => {
      self.process_buffer()
      self.emit_multi_class(es, m)
    }
    _ =>
      if origin.truthy("skip") {
        self.mode_buffer = self.mode_buffer + lexeme
      } else {
        if !(origin.truthy("returnEnd") || origin.truthy("excludeEnd")) {
          self.mode_buffer = self.mode_buffer + lexeme
        }
        self.process_buffer()
        if origin.truthy("excludeEnd") {
          self.mode_buffer = lexeme
        }
      }
  }
  let stop = end_mode.parent
  while true {
    let top = self.top
    if top.mode.truthy("scope") {
      self.emitter.close_node()
    }
    if !top.mode.truthy("skip") && !top.mode.truthy("subLanguage") {
      if top.mode.get("relevance") is Num(n) {
        self.relevance += n
      }
    }
    match top.parent {
      Some(p) => self.top = p
      None => break
    }
    let reached = match stop {
      Some(s) => physical_equal(self.top, s)
      None => false
    }
    if reached {
      break
    }
  }
  if end_mode.mode.obj("starts") is Some(starts) {
    self.start_new_mode(starts, m)
  }
  if origin.truthy("returnEnd") {
    Some(0)
  } else {
    Some(lexeme.length())
  }
}

///|
fn State::process_lexeme(
  self : State,
  before : String,
  m : HMatch?,
) -> Int32 raise HljsError {
  self.mode_buffer = self.mode_buffer + before
  guard m is Some(m) else {
    self.process_buffer()
    return 0
  }
  let lexeme = m.lexeme()
  if self.last_type == "begin" &&
    m.type_ == "end" &&
    self.last_index == m.index &&
    lexeme == "" {
    if m.index < self.code.length() {
      self.mode_buffer = self.mode_buffer +
        self.code.unsafe_substring(start=m.index, end=m.index + 1)
    }
    return 1
  }
  self.last_type = m.type_
  self.last_index = m.index
  if m.type_ == "begin" {
    return self.do_begin_match(m)
  } else if m.type_ == "illegal" && !self.ignore_illegals {
    raise Illegal("Illegal lexeme \"\{lexeme}\"")
  } else if m.type_ == "end" {
    match self.do_end_match(m) {
      Some(n) => return n
      None => ()
    }
  }
  if m.type_ == "illegal" && lexeme == "" {
    if m.index != self.code.length() {
      self.mode_buffer = self.mode_buffer + "\n"
    }
    return 1
  }
  if self.iterations > 100000 && self.iterations > m.index * 3 {
    raise Other("potential infinite loop, way more iterations than matches")
  }
  self.mode_buffer = self.mode_buffer + lexeme
  lexeme.length()
}

///|
fn State::process_continuations(self : State) -> Unit {
  let list = []
  let mut current = Some(self.top)
  while current is Some(f) && !physical_equal(f.mode, self.language) {
    if f.mode.get("scope") is Str(s) && s != "" {
      list.insert(0, s)
    }
    current = f.parent
  }
  for s in list {
    self.emitter.open_node(s)
  }
}

///|
fn State::run(self : State) -> Unit raise HljsError {
  let matcher_of = (f : Frame) => {
    match f.mode.get("matcher") {
      Matcher(mm) => mm
      _ => abort("hljs: mode without matcher")
    }
  }
  matcher_of(self.top).regex_index = 0
  let mut index = 0
  while true {
    self.iterations += 1
    let matcher = matcher_of(self.top)
    if self.resume_scan_at_same_position {
      self.resume_scan_at_same_position = false
    } else {
      matcher.regex_index = 0
    }
    matcher.last_index = index
    let m = matcher.exec(self.code) catch { e => raise Other(e.to_string()) }
    guard m is Some(m) else { break }
    let before = self.code.unsafe_substring(start=index, end=m.index)
    let processed = self.process_lexeme(before, Some(m))
    index = m.index + processed
  }
  self.process_lexeme(
    self.code.unsafe_substring(start=index, end=self.code.length()),
    None,
  )
  |> ignore
}

///|
fn highlight_internal(
  language_name : String,
  code : String,
  ignore_illegals : Bool,
  continuation : Frame?,
) -> HighlightResult {
  let language = match resolve_language(language_name).bind(language_by_name) {
    Some(l) => l
    None => abort("Unknown language: \"\{language_name}\"")
  }
  let emitter = Emitter::new()
  let fallback = (illegal : Bool) => {
    language: Some(language_name),
    value: escape_html(code),
    relevance: 0.0,
    illegal,
    emitter,
    top: None,
  }
  compile_language(language) catch {
    _ => return fallback(false)
  }
  let top = match continuation {
    Some(c) => c
    None => { mode: language, parent: None, }
  }
  let st : State = {
    language,
    code,
    ignore_illegals,
    emitter,
    top,
    mode_buffer: "",
    relevance: 0.0,
    resume_scan_at_same_position: false,
    keyword_hits: Map([]),
    continuations: Map([]),
    last_type: "",
    last_index: -1,
    iterations: 0,
  }
  st.process_continuations()
  try st.run() catch {
    Illegal(_) => return fallback(true)
    Other(_) => return fallback(false)
  } noraise {
    _ => ()
  }
  emitter.finalize()
  {
    language: Some(language_name),
    value: emitter.to_html(),
    relevance: st.relevance,
    illegal: false,
    emitter,
    top: Some(st.top),
  }
}

///|
fn just_text(code : String) -> HighlightResult {
  let emitter = Emitter::new()
  emitter.add_text(code)
  {
    language: None,
    value: escape_html(code),
    relevance: 0.0,
    illegal: false,
    emitter,
    top: None,
  }
}

///|
fn highlight_auto_internal(
  code : String,
  subset : Array[String]?,
) -> HighlightResult {
  let names = match subset {
    Some(s) => s
    None => language_names
  }
  let results = [just_text(code)]
  for name in names {
    guard resolve_language(name).bind(language_by_name) is Some(lang) else {
      continue
    }
    if lang.truthy("disableAutodetect") {
      continue
    }
    results.push(highlight_internal(name, code, false, None))
  }
  // stable sort, as Array.prototype.sort
  let superset_of = (name : String?) => {
    match name {
      Some(n) =>
        match resolve_language(n).bind(language_by_name) {
          Some(l) => l.str("supersetOf")
          None => None
        }
      None => None
    }
  }
  let sorted = results.mapi((i, r) => (i, r))
  sorted.sort_by((x, y) => {
    let (ia, a) = x
    let (ib, b) = y
    if a.relevance != b.relevance {
      return if b.relevance > a.relevance { 1 } else { -1 }
    }
    if a.language is Some(al) && b.language is Some(bl) {
      if superset_of(a.language) == Some(bl) {
        return 1
      } else if superset_of(b.language) == Some(al) {
        return -1
      }
    }
    ia.compare(ib)
  })
  sorted[0].1
}

///|
/// `hljs.highlight(code, { language, ignoreIllegals: true }).value`, or None
/// when the language is not registered.
pub fn highlight(code : String, language : String) -> String? {
  match resolve_language(language) {
    Some(name) => Some(highlight_internal(name, code, true, None).value)
    None => None
  }
}

///|
/// `hljs.highlightAuto(code)`.
pub fn highlight_auto(code : String) -> HighlightResult {
  highlight_auto_internal(code, None)
}
