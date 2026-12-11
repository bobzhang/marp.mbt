// Port of highlight.js 11 lib/lib/mode_compiler.js and regex helpers.

///|
priv struct RuleOpts {
  rule : Obj?
  type_ : String
  position : Int32
}

///|
priv struct MultiRegex {
  match_indexes : Map[Int32, RuleOpts]
  regexes : Array[(RuleOpts, String)]
  mut match_at : Int32
  mut position : Int32
  mut matcher : @jsregex.Regex?
  mut last_index : Int32
}

///|
priv struct ResumableMultiRegex {
  rules : Array[(String, RuleOpts)]
  multi : Map[Int32, MultiRegex]
  mut count : Int32
  mut last_index : Int32
  mut regex_index : Int32
  flags : String
}

///|
/// A match of a mode's combined regex, after highlight.js' `splice`.
priv struct HMatch {
  index : Int32
  groups : Array[String?]
  input : String
  rule : Obj?
  type_ : String
  position : Int32
}

///|
fn HMatch::group(self : HMatch, i : Int32) -> String? {
  if i < self.groups.length() {
    self.groups[i]
  } else {
    None
  }
}

///|
fn HMatch::lexeme(self : HMatch) -> String {
  self.groups[0].unwrap_or("")
}

///|
let backref_re : Ref[@jsregex.Regex?] = Ref(None)

///|
fn get_backref_re() -> @jsregex.Regex {
  match backref_re.val {
    Some(r) => r
    None => {
      let r = @jsregex.Regex::new(
        "(?:\\[(?:[^\\\\\\]]|\\\\.)*\\]|\\(\\?<(?![=!])[^>]+>|\\(\\?'[^']+'|\\(\\??|\\\\([1-9][0-9]*)|\\\\.)",
      ) catch {
        e => abort("hljs: \{e}")
      }
      backref_re.val = Some(r)
      r
    }
  }
}

///|
/// `_rewriteBackreferences`
fn rewrite_backreferences(
  regexps : Array[String],
  join_with : String,
) -> String {
  let re = get_backref_re()
  let mut num_captures = 0
  let parts = []
  for regex in regexps {
    num_captures += 1
    let offset = num_captures
    let mut rest = regex
    let out = StringBuilder()
    while rest.length() > 0 {
      match re.exec(rest) {
        None => {
          out.write_string(rest)
          break
        }
        Some(m) => {
          out.write_string(rest.unsafe_substring(start=0, end=m.index))
          let m0 = m.matched()
          rest = rest.unsafe_substring(start=m.end, end=rest.length())
          match m.group(1) {
            Some(n) if m0.has_prefix("\\") => {
              let num = @string.parse_int(n) catch { _ => 0 }
              out.write_string("\\" + (num + offset).to_string())
            }
            _ => {
              out.write_string(m0)
              if m0 == "(" || m0.has_prefix("(?<") || m0.has_prefix("(?'") {
                num_captures += 1
              }
            }
          }
        }
      }
    }
    parts.push("(" + out.to_string() + ")")
  }
  parts.join(join_with)
}

///|
/// `countMatchGroups`
fn count_match_groups(src : String) -> Int32 {
  @jsregex.Regex::new(src + "|").group_count() catch {
    _ => 0
  }
}

///|
/// `either(...)` without capture
fn either(xs : Array[String]) -> String {
  "(?:" + xs.join("|") + ")"
}

///|
let common_keywords : Array[String] = [
  "of", "and", "for", "in", "not", "or", "if", "then", "parent", "list", "value",
]

///|
fn score_for_keyword(keyword : String, provided : String?) -> Double {
  match provided {
    Some(s) if s != "" =>
      @string.parse_double(s) catch {
        _ => @double.not_a_number
      }
    _ => if common_keywords.contains(keyword.to_lower()) { 0.0 } else { 1.0 }
  }
}

///|
fn compile_keyword_list(
  out : Map[String, (String, Double)],
  scope : String,
  list : Array[String],
  case_insensitive : Bool,
) -> Unit {
  for kw in list {
    let kw = if case_insensitive { kw.to_lower() } else { kw }
    let pair = kw.split("|").map(p => p.to_owned()).collect()
    out[pair[0]] = (scope, score_for_keyword(pair[0], pair.get(1)))
  }
}

///|
/// `compileKeywords`
fn compile_keywords(
  raw : Val,
  case_insensitive : Bool,
  scope : String,
  out : Map[String, (String, Double)],
) -> Unit {
  match raw {
    Str(s) =>
      compile_keyword_list(
        out,
        scope,
        s.split(" ").map(p => p.to_owned()).collect(),
        case_insensitive,
      )
    Arr(xs) =>
      compile_keyword_list(out, scope, xs.map(js_string), case_insensitive)
    Ref(o) =>
      for k, v in o.fields {
        compile_keywords(v, case_insensitive, k, out)
      }
    _ => ()
  }
}

///|
priv struct Compiler {
  case_insensitive : Bool
  unicode : Bool
}

///|
fn Compiler::lang_re(
  self : Compiler,
  value : String,
  global : Bool,
) -> @jsregex.Regex raise {
  let flags = "m" +
    (if self.case_insensitive { "i" } else { "" }) +
    (if self.unicode { "u" } else { "" }) +
    (if global { "g" } else { "" })
  @jsregex.Regex::new(value, flags~)
}

///|
fn remap_scope_names(mode : Obj, regexes : Array[Val], key : String) -> Unit {
  let scope_names = mode.obj(key).unwrap_or(Obj::new())
  let positions = Obj::new()
  let emit = Obj::new()
  let mut offset = 0
  for i in 1..<=regexes.length() {
    positions.set((i + offset).to_string(), scope_names.get(i.to_string()))
    emit.set((i + offset).to_string(), Bool(true))
    offset += count_match_groups(source(regexes[i - 1]).unwrap_or(""))
  }
  positions.set("_emit", Ref(emit))
  positions.set("_multi", Bool(true))
  mode.set(key, Ref(positions))
}

///|
fn multi_class(mode : Obj) -> Unit {
  // scopeSugar
  if mode.get("scope") is Ref(_) {
    mode.set("beginScope", mode.get("scope"))
    mode.delete("scope")
  }
  for key in ["beginScope", "endScope"] {
    if mode.get(key) is Str(s) {
      let o = Obj::new()
      o.set("_wrap", Str(s))
      mode.set(key, Ref(o))
    }
  }
  for pair in [("begin", "beginScope"), ("end", "endScope")] {
    if mode.get(pair.0) is Arr(regexes) {
      remap_scope_names(mode, regexes, pair.1)
      mode.set(
        pair.0,
        Str(
          rewrite_backreferences(regexes.map(r => source(r).unwrap_or("")), ""),
        ),
      )
    }
  }
}

///|
fn before_match_ext(mode : Obj) -> Unit {
  if !mode.truthy("beforeMatch") {
    return
  }
  let original = Obj::new()
  for k, v in mode.fields {
    original.fields[k] = v
  }
  let keys = mode.fields.keys().collect()
  for k in keys {
    mode.delete(k)
  }
  mode.set("keywords", original.get("keywords"))
  mode.set(
    "begin",
    Str(
      source(original.get("beforeMatch")).unwrap_or("") +
      "(?=" +
      source(original.get("begin")).unwrap_or("") +
      ")",
    ),
  )
  original.set("endsParent", Bool(true))
  let starts = Obj::new()
  starts.set("relevance", Num(0.0))
  starts.set("contains", Arr([Ref(original)]))
  mode.set("starts", Ref(starts))
  mode.set("relevance", Num(0.0))
  original.delete("beforeMatch")
}

///|
fn depends_on_parent(mode : Obj?) -> Bool {
  match mode {
    None => false
    Some(m) => m.truthy("endsWithParent") || depends_on_parent(m.obj("starts"))
  }
}

///|
/// `expandOrCloneMode`
fn expand_or_clone(mode : Obj) -> Array[Obj] {
  if mode.get("variants") is Arr(variants) && !mode.truthy("cachedVariants") {
    let reset = Obj::new()
    reset.set("variants", Null)
    let cached = variants.map(v => {
      match v {
        Ref(vo) => Ref(inherit_obj(mode, [reset, vo]))
        _ => Ref(inherit_obj(mode, [reset]))
      }
    })
    mode.set("cachedVariants", Arr(cached))
  }
  if mode.get("cachedVariants") is Arr(cached) {
    return cached.filter_map(v => if v is Ref(o) { Some(o) } else { None })
  }
  if depends_on_parent(Some(mode)) {
    let o = Obj::new()
    o.set(
      "starts",
      match mode.obj("starts") {
        Some(s) => Ref(inherit_obj(s, []))
        None => Null
      },
    )
    return [inherit_obj(mode, [o])]
  }
  if mode.frozen {
    return [inherit_obj(mode, [])]
  }
  [mode]
}

///|
fn undefined(v : Val) -> Bool {
  v is Null
}

///|
fn Compiler::compile_mode(
  self : Compiler,
  mode : Obj,
  parent : Obj?,
) -> Unit raise {
  if mode.truthy("isCompiled") {
    return
  }
  // scopeClassName
  if !undefined(mode.get("className")) {
    mode.set("scope", mode.get("className"))
    mode.delete("className")
  }
  // compileMatch
  if mode.truthy("match") {
    if mode.truthy("begin") || mode.truthy("end") {
      fail("begin & end are not supported with match")
    }
    mode.set("begin", mode.get("match"))
    mode.delete("match")
  }
  multi_class(mode)
  before_match_ext(mode)
  mode.set("__beforeBegin", Null)
  // beginKeywords
  if parent is Some(_) && mode.truthy("beginKeywords") {
    let words = js_string(mode.get("beginKeywords"))
    mode.set(
      "begin",
      Str(
        "\\b(" +
        words.split(" ").map(w => w.to_owned()).collect().join("|") +
        ")(?!\\.)(?=\\b|\\s)",
      ),
    )
    mode.set("__beforeBegin", Fn("skip_preceding_dot"))
    if !mode.truthy("keywords") {
      mode.set("keywords", mode.get("beginKeywords"))
    }
    mode.delete("beginKeywords")
    if undefined(mode.get("relevance")) {
      mode.set("relevance", Num(0.0))
    }
  }
  // compileIllegal
  if mode.get("illegal") is Arr(xs) {
    mode.set("illegal", Str(either(xs.map(x => source(x).unwrap_or("")))))
  }
  // compileRelevance
  if undefined(mode.get("relevance")) {
    mode.set("relevance", Num(1.0))
  }
  mode.set("isCompiled", Bool(true))
  let mut keyword_pattern : String? = None
  if mode.get("keywords") is Ref(kw) && kw.truthy("$pattern") {
    let copy = Obj::new()
    for k, v in kw.fields {
      copy.fields[k] = v
    }
    keyword_pattern = source(copy.get("$pattern"))
    copy.delete("$pattern")
    mode.set("keywords", Ref(copy))
  }
  let pattern = keyword_pattern.unwrap_or("\\w+")
  if mode.truthy("keywords") {
    let out = Map([])
    compile_keywords(
      mode.get("keywords"),
      self.case_insensitive,
      "keyword",
      out,
    )
    mode.set("keywords", Keywords(out))
  }
  mode.set("keywordPatternRe", Regex(self.lang_re(pattern, true)))
  if parent is Some(p) {
    if !mode.truthy("begin") {
      mode.set("begin", Str("\\B|\\b"))
    }
    mode.set(
      "beginRe",
      Regex(self.lang_re(source(mode.get("begin")).unwrap_or(""), false)),
    )
    if !mode.truthy("end") && !mode.truthy("endsWithParent") {
      mode.set("end", Str("\\B|\\b"))
    }
    if mode.truthy("end") {
      mode.set(
        "endRe",
        Regex(self.lang_re(source(mode.get("end")).unwrap_or(""), false)),
      )
    }
    let mut terminator_end = match source(mode.get("end")) {
      Some(s) => s
      None => ""
    }
    if mode.truthy("endsWithParent") && p.truthy("terminatorEnd") {
      terminator_end = terminator_end +
        (if mode.truthy("end") { "|" } else { "" }) +
        js_string(p.get("terminatorEnd"))
    }
    mode.set("terminatorEnd", Str(terminator_end))
  }
  if mode.truthy("illegal") {
    mode.set(
      "illegalRe",
      Regex(self.lang_re(source(mode.get("illegal")).unwrap_or(""), false)),
    )
  }
  if !mode.truthy("contains") {
    mode.set("contains", Arr([]))
  }
  let expanded = []
  match mode.get("contains") {
    Arr(xs) =>
      for c in xs {
        match c {
          Str("self") =>
            for e in expand_or_clone(mode) {
              expanded.push(Ref(e))
            }
          Ref(o) =>
            for e in expand_or_clone(o) {
              expanded.push(Ref(e))
            }
          // an array is returned as is and flattened by `[].concat(...)`
          Arr(inner) =>
            for e in inner {
              expanded.push(e)
            }
          _ => ()
        }
      }
    _ => ()
  }
  mode.set("contains", Arr(expanded))
  for c in expanded {
    if c is Ref(o) {
      self.compile_mode(o, Some(mode))
    }
  }
  if mode.obj("starts") is Some(starts) {
    self.compile_mode(starts, parent)
  }
  mode.set("matcher", Matcher(self.build_mode_regex(mode)))
}

///|
fn Compiler::build_mode_regex(
  self : Compiler,
  mode : Obj,
) -> ResumableMultiRegex {
  let mm : ResumableMultiRegex = {
    rules: [],
    multi: Map([]),
    count: 0,
    last_index: 0,
    regex_index: 0,
    flags: "m" +
    (if self.case_insensitive { "i" } else { "" }) +
    (if self.unicode { "u" } else { "" }) +
    "g",
  }
  if mode.get("contains") is Arr(xs) {
    for term in xs {
      if term is Ref(t) {
        mm.add_rule(source(t.get("begin")).unwrap_or(""), {
          rule: Some(t),
          type_: "begin",
          position: 0,
        })
      }
    }
  }
  if mode.truthy("terminatorEnd") {
    mm.add_rule(js_string(mode.get("terminatorEnd")), {
      rule: None,
      type_: "end",
      position: 0,
    })
  }
  if mode.truthy("illegal") {
    mm.add_rule(source(mode.get("illegal")).unwrap_or(""), {
      rule: None,
      type_: "illegal",
      position: 0,
    })
  }
  mm
}

///|
fn ResumableMultiRegex::add_rule(
  self : ResumableMultiRegex,
  re : String,
  opts : RuleOpts,
) -> Unit {
  self.rules.push((re, opts))
  if opts.type_ == "begin" {
    self.count += 1
  }
}

///|
fn ResumableMultiRegex::get_matcher(
  self : ResumableMultiRegex,
  index : Int32,
) -> MultiRegex raise {
  match self.multi.get(index) {
    Some(m) => m
    None => {
      let m : MultiRegex = {
        match_indexes: Map([]),
        regexes: [],
        match_at: 1,
        position: 0,
        matcher: None,
        last_index: 0,
      }
      for i in index..<self.rules.length() {
        let (re, opts) = self.rules[i]
        let o = { ..opts, position: m.position, }
        m.position += 1
        m.match_indexes[m.match_at] = o
        m.regexes.push((o, re))
        m.match_at += count_match_groups(re) + 1
      }
      if m.regexes.length() > 0 {
        let terminators = m.regexes.map(e => e.1)
        m.matcher = Some(
          @jsregex.Regex::new(
            rewrite_backreferences(terminators, "|"),
            flags=self.flags,
          ),
        )
      }
      self.multi[index] = m
      m
    }
  }
}

///|
fn MultiRegex::exec(self : MultiRegex, s : String) -> HMatch? {
  guard self.matcher is Some(re) else { return None }
  guard re.exec(s, start=self.last_index) is Some(m) else { return None }
  let mut i = 1
  while i < m.length() && m.group(i) is None {
    i += 1
  }
  let opts = match self.match_indexes.get(i) {
    Some(o) => o
    None => return None
  }
  let groups = []
  for j in i..<m.length() {
    groups.push(m.group(j))
  }
  Some({
    index: m.index,
    groups,
    input: s,
    rule: opts.rule,
    type_: opts.type_,
    position: opts.position,
  })
}

///|
fn ResumableMultiRegex::exec(
  self : ResumableMultiRegex,
  s : String,
) -> HMatch? raise {
  let m = self.get_matcher(self.regex_index)
  m.last_index = self.last_index
  let mut result = if self.last_index > s.length() { None } else { m.exec(s) }
  if self.regex_index != 0 {
    match result {
      Some(r) if r.index == self.last_index => ()
      _ => {
        let m2 = self.get_matcher(0)
        m2.last_index = self.last_index + 1
        result = if m2.last_index > s.length() { None } else { m2.exec(s) }
      }
    }
  }
  if result is Some(r) {
    self.regex_index += r.position + 1
    if self.regex_index == self.count {
      self.regex_index = 0
    }
  }
  result
}

///|
/// `compileLanguage`
fn compile_language(language : Obj) -> Unit raise {
  let c : Compiler = {
    case_insensitive: language.truthy("case_insensitive"),
    unicode: language.truthy("unicodeRegex"),
  }
  let aliases = match language.obj("classNameAliases") {
    Some(o) => inherit_obj(o, [])
    None => Obj::new()
  }
  language.set("classNameAliases", Ref(aliases))
  c.compile_mode(language, None)
}
