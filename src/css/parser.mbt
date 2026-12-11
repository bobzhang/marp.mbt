// Port of PostCSS `lib/parser.js`.

///|
/// A CSS syntax error raised by `parse`.
pub(all) suberror CssSyntaxError {
  CssSyntaxError(reason~ : String, line~ : Int32, column~ : Int32)
}

///|
pub impl Show for CssSyntaxError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
/// The error message in PostCSS format: `<css input>:line:column: reason`.
pub fn CssSyntaxError::message(self : CssSyntaxError) -> String {
  match self {
    CssSyntaxError(reason~, line~, column~) =>
      "<css input>:\{line}:\{column}: \{reason}"
  }
}

///|
/// The reason of the error (e.g. `Unclosed block`).
pub fn CssSyntaxError::reason(self : CssSyntaxError) -> String {
  match self {
    CssSyntaxError(reason~, ..) => reason
  }
}

///|
fn syntax_error(
  css : String,
  reason : String,
  offset : Int32,
) -> CssSyntaxError {
  let mut line = 1
  let mut column = 1
  let end = if offset > css.length() { css.length() } else { offset }
  for i = 0; i < end; i = i + 1 {
    if css.at(i).to_int() == '\n' {
      line += 1
      column = 1
    } else {
      column += 1
    }
  }
  CssSyntaxError(reason~, line~, column~)
}

///|
priv struct Parser {
  css : String
  mut current : Node
  starts : Array[Int32]
  mut spaces : String
  mut semicolon : Bool
  tokenizer : Tokenizer
}

///|
/// Parse CSS into a Root node (PostCSS `postcss.parse`).
pub fn parse(css : String) -> Node raise CssSyntaxError {
  let root = Node::root()
  let p : Parser = {
    css,
    current: root,
    starts: [0],
    spaces: "",
    semicolon: false,
    tokenizer: Tokenizer::new(css),
  }
  p.parse()
  root
}

///|
fn Parser::error(
  self : Parser,
  reason : String,
  offset : Int32,
) -> CssSyntaxError {
  syntax_error(self.css, reason, offset)
}

///|
fn Parser::parse(self : Parser) -> Unit raise CssSyntaxError {
  while !self.tokenizer.end_of_file() {
    guard self.tokenizer.next_token() is Some(token) else { break }
    match token.ty {
      Space => self.spaces += token.text
      Semicolon => self.free_semicolon(token)
      CloseCurly => self.end(token)
      CommentTok => self.comment(token)
      AtWord => self.atrule(token)
      OpenCurly => self.empty_rule(token)
      _ => self.other(token)
    }
  }
  self.end_file()
}

///|
fn Parser::init(self : Parser, node : Node, offset : Int32) -> Unit {
  let ns = self.current.ensure_nodes()
  ns.push(node)
  node.parent = Some(self.current)
  node.raws.before = Some(self.spaces)
  self.spaces = ""
  if node.kind != Comment {
    self.semicolon = false
  }
  ignore(offset)
}

///|
fn Parser::open(self : Parser, node : Node, offset : Int32) -> Unit {
  self.current = node
  self.starts.push(offset)
}

///|
fn Parser::comment(self : Parser, token : Token) -> Unit {
  let node = Node::make(Comment)
  self.init(node, token.start)
  let full = token.text
  let text = if full.length() >= 4 {
    full.unsafe_substring(start=2, end=full.length() - 2)
  } else {
    ""
  }
  let mut a = 0
  let mut b = text.length()
  while a < b && is_js_space(text.at(a).to_int()) {
    a += 1
  }
  if a == b {
    node.text = ""
    node.raws.left = Some(text)
    node.raws.right = Some("")
  } else {
    while b > a && is_js_space(text.at(b - 1).to_int()) {
      b -= 1
    }
    node.text = text.unsafe_substring(start=a, end=b)
    node.raws.left = Some(text.unsafe_substring(start=0, end=a))
    node.raws.right = Some(text.unsafe_substring(start=b, end=text.length()))
  }
}

///|
fn Parser::empty_rule(self : Parser, token : Token) -> Unit {
  let node = Node::make(Rule)
  node.nodes = Some([])
  self.init(node, token.start)
  node.selector = ""
  node.raws.between = Some("")
  self.open(node, token.start)
}

///|
fn Parser::other(self : Parser, start : Token) -> Unit raise CssSyntaxError {
  let mut end = false
  let mut colon = false
  let mut bracket : Token? = None
  let brackets : Array[TokType] = []
  let custom_property = start.text.has_prefix("--")
  let tokens : Array[Token] = []
  let mut token : Token? = Some(start)
  while token is Some(t) {
    let ty = t.ty
    tokens.push(t)
    if ty == OpenParen || ty == OpenSquare {
      if bracket is None {
        bracket = Some(t)
      }
      brackets.push(if ty == OpenParen { CloseParen } else { CloseSquare })
    } else if custom_property && colon && ty == OpenCurly {
      if bracket is None {
        bracket = Some(t)
      }
      brackets.push(CloseCurly)
    } else if brackets.length() == 0 {
      if ty == Semicolon {
        if colon {
          self.decl(tokens, custom_property)
          return
        } else {
          break
        }
      } else if ty == OpenCurly {
        self.rule(tokens)
        return
      } else if ty == CloseCurly {
        self.tokenizer.back(tokens.pop().unwrap())
        end = true
        break
      } else if ty == Colon {
        colon = true
      }
    } else if ty == brackets[brackets.length() - 1] {
      brackets.pop() |> ignore
      if brackets.length() == 0 {
        bracket = None
      }
    }
    token = self.tokenizer.next_token()
  }
  if self.tokenizer.end_of_file() {
    end = true
  }
  if brackets.length() > 0 {
    raise self.error("Unclosed bracket", bracket.unwrap().start)
  }
  if end && colon {
    if !custom_property {
      while tokens.length() > 0 {
        let ty = tokens[tokens.length() - 1].ty
        if ty != Space && ty != CommentTok {
          break
        }
        self.tokenizer.back(tokens.pop().unwrap())
      }
    }
    self.decl(tokens, custom_property)
  } else {
    self.unknown_word(tokens)
  }
}

///|
fn Parser::unknown_word(
  self : Parser,
  tokens : Array[Token],
) -> Unit raise CssSyntaxError {
  raise self.error("Unknown word " + tokens[0].text, tokens[0].start)
}

///|
fn Parser::rule(self : Parser, tokens : Array[Token]) -> Unit {
  tokens.pop() |> ignore
  let node = Node::make(Rule)
  node.nodes = Some([])
  let offset = tokens[0].start
  self.init(node, offset)
  node.raws.between = Some(spaces_and_comments_from_end(tokens))
  raw_value(node, "selector", tokens, false)
  self.open(node, offset)
}

///|
fn Parser::decl(
  self : Parser,
  tokens_in : Array[Token],
  custom_property : Bool,
) -> Unit raise CssSyntaxError {
  let mut tokens = tokens_in
  let node = Node::make(Decl)
  self.init(node, tokens[0].start)
  let last = tokens[tokens.length() - 1]
  if last.ty == Semicolon {
    self.semicolon = true
    tokens.pop() |> ignore
  }
  let mut before = node.raws.before.unwrap_or("")
  while tokens[0].ty != Word {
    if tokens.length() == 1 {
      self.unknown_word(tokens)
    }
    before += tokens.remove(0).text
  }
  let prop = StringBuilder()
  while tokens.length() > 0 {
    let ty = tokens[0].ty
    if ty == Colon || ty == Space || ty == CommentTok {
      break
    }
    prop.write_string(tokens.remove(0).text)
  }
  let mut prop = prop.to_string()
  let mut between = ""
  while tokens.length() > 0 {
    let token = tokens.remove(0)
    if token.ty == Colon {
      between += token.text
      break
    } else {
      if token.ty == Word && has_word_char(token.text) {
        self.unknown_word([token])
      }
      between += token.text
    }
  }
  if prop.has_prefix("_") || prop.has_prefix("*") {
    before += prop.unsafe_substring(start=0, end=1)
    prop = prop.unsafe_substring(start=1, end=prop.length())
  }
  node.prop = prop
  node.raws.before = Some(before)
  let mut first_spaces : Array[Token] = []
  while tokens.length() > 0 {
    let ty = tokens[0].ty
    if ty != Space && ty != CommentTok {
      break
    }
    first_spaces.push(tokens.remove(0))
  }
  let mut i = tokens.length() - 1
  while i >= 0 {
    let token = tokens[i]
    let lower = token.text.to_lower()
    if lower == "!important" {
      node.important = true
      let mut string = string_from(tokens, i)
      string = spaces_from_end(tokens) + string
      if string != " !important" {
        node.raws.important = Some(string)
      }
      break
    } else if lower == "important" {
      let cache = tokens.copy()
      let mut str = ""
      let mut j = i
      while j > 0 {
        let ty = cache[j].ty
        if js_trim(str).has_prefix("!") && ty != Space {
          break
        }
        str = cache.pop().unwrap().text + str
        j -= 1
      }
      if js_trim(str).has_prefix("!") {
        node.important = true
        node.raws.important = Some(str)
        tokens = cache
      }
    }
    if token.ty != Space && token.ty != CommentTok {
      break
    }
    i -= 1
  }
  let has_word = tokens.iter().any(t => t.ty != Space && t.ty != CommentTok)
  if has_word {
    for t in first_spaces {
      between += t.text
    }
    first_spaces = []
  }
  node.raws.between = Some(between)
  let all = first_spaces
  for t in tokens {
    all.push(t)
  }
  raw_value(node, "value", all, custom_property)
  if node.value.contains(":") && !custom_property {
    self.check_missed_semicolon(tokens)
  }
}

///|
fn has_word_char(s : String) -> Bool {
  for c in s {
    if (c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') ||
      (c >= '0' && c <= '9') ||
      c == '_' {
      return true
    }
  }
  false
}

///|
fn Parser::check_missed_semicolon(
  self : Parser,
  tokens : Array[Token],
) -> Unit raise CssSyntaxError {
  guard self.colon(tokens) is Some(colon) else { return }
  let mut founded = 0
  let mut token = tokens[0]
  let mut j = colon - 1
  while j >= 0 {
    token = tokens[j]
    if token.ty != Space {
      founded += 1
      if founded == 2 {
        break
      }
    }
    j -= 1
  }
  raise self.error(
    "Missed semicolon",
    if token.ty == Word {
      token.end + 1
    } else {
      token.start
    },
  )
}

///|
fn Parser::colon(
  self : Parser,
  tokens : Array[Token],
) -> Int32? raise CssSyntaxError {
  let mut brackets = 0
  let mut prev : Token? = None
  for i, token in tokens {
    let ty = token.ty
    if ty == OpenParen {
      brackets += 1
    }
    if ty == CloseParen {
      brackets -= 1
    }
    if brackets == 0 && ty == Colon {
      match prev {
        None => raise self.error("Double colon", token.start)
        Some(p) if p.ty == Word && p.text == "progid" => continue
        Some(_) => return Some(i)
      }
    }
    prev = Some(token)
  }
  None
}

///|
fn Parser::atrule(self : Parser, token : Token) -> Unit raise CssSyntaxError {
  let node = Node::make(AtRule)
  node.name = token.text.unsafe_substring(start=1, end=token.text.length())
  if node.name == "" {
    raise self.error("At-rule without name", token.start)
  }
  self.init(node, token.start)
  let mut last = false
  let mut open = false
  let params : Array[Token] = []
  let brackets : Array[TokType] = []
  while !self.tokenizer.end_of_file() {
    guard self.tokenizer.next_token() is Some(token) else { break }
    let ty = token.ty
    if ty == OpenParen || ty == OpenSquare {
      brackets.push(if ty == OpenParen { CloseParen } else { CloseSquare })
    } else if ty == OpenCurly && brackets.length() > 0 {
      brackets.push(CloseCurly)
    } else if brackets.length() > 0 && ty == brackets[brackets.length() - 1] {
      brackets.pop() |> ignore
    }
    if brackets.length() == 0 {
      if ty == Semicolon {
        self.semicolon = true
        break
      } else if ty == OpenCurly {
        open = true
        break
      } else if ty == CloseCurly {
        self.end(token)
        break
      } else {
        params.push(token)
      }
    } else {
      params.push(token)
    }
    if self.tokenizer.end_of_file() {
      last = true
      break
    }
  }
  node.raws.between = Some(spaces_and_comments_from_end(params))
  if params.length() > 0 {
    node.raws.after_name = Some(spaces_and_comments_from_start(params))
    raw_value(node, "params", params, false)
    if last {
      self.spaces = node.raws.between.unwrap_or("")
      node.raws.between = Some("")
    }
  } else {
    node.raws.after_name = Some("")
    node.params = ""
  }
  if open {
    node.nodes = Some([])
    self.open(node, token.start)
  }
}

///|
fn Parser::end(self : Parser, token : Token) -> Unit raise CssSyntaxError {
  if self.current.children().length() > 0 {
    self.current.raws.semicolon = Some(self.semicolon)
  }
  self.semicolon = false
  self.current.raws.after = Some(
    self.current.raws.after.unwrap_or("") + self.spaces,
  )
  self.spaces = ""
  match self.current.parent {
    Some(p) => {
      self.current = p
      self.starts.pop() |> ignore
    }
    None => raise self.error("Unexpected }", token.start)
  }
}

///|
fn Parser::end_file(self : Parser) -> Unit raise CssSyntaxError {
  if self.current.parent is Some(_) {
    raise self.error("Unclosed block", self.starts[self.starts.length() - 1])
  }
  if self.current.children().length() > 0 {
    self.current.raws.semicolon = Some(self.semicolon)
  }
  self.current.raws.after = Some(
    self.current.raws.after.unwrap_or("") + self.spaces,
  )
}

///|
fn Parser::free_semicolon(self : Parser, token : Token) -> Unit {
  self.spaces += token.text
  if self.current.nodes is Some(ns) && ns.length() > 0 {
    let prev = ns[ns.length() - 1]
    if prev.kind == Rule &&
      (prev.raws.own_semicolon is None || prev.raws.own_semicolon == Some("")) {
      prev.raws.own_semicolon = Some(self.spaces)
      self.spaces = ""
    }
  }
}

///|
fn spaces_and_comments_from_end(tokens : Array[Token]) -> String {
  let mut spaces = ""
  while tokens.length() > 0 {
    let ty = tokens[tokens.length() - 1].ty
    if ty != Space && ty != CommentTok {
      break
    }
    spaces = tokens.pop().unwrap().text + spaces
  }
  spaces
}

///|
fn spaces_and_comments_from_start(tokens : Array[Token]) -> String {
  let mut spaces = ""
  while tokens.length() > 0 {
    let ty = tokens[0].ty
    if ty != Space && ty != CommentTok {
      break
    }
    spaces += tokens.remove(0).text
  }
  spaces
}

///|
fn spaces_from_end(tokens : Array[Token]) -> String {
  let mut spaces = ""
  while tokens.length() > 0 {
    if tokens[tokens.length() - 1].ty != Space {
      break
    }
    spaces = tokens.pop().unwrap().text + spaces
  }
  spaces
}

///|
fn string_from(tokens : Array[Token], from : Int32) -> String {
  let sb = StringBuilder()
  for i = from; i < tokens.length(); i = i + 1 {
    sb.write_string(tokens[i].text)
  }
  while tokens.length() > from {
    tokens.pop() |> ignore
  }
  sb.to_string()
}

///|
fn raw_value(
  node : Node,
  prop : String,
  tokens : Array[Token],
  custom_property : Bool,
) -> Unit {
  let length = tokens.length()
  let value = StringBuilder()
  let mut last_char = -1
  let mut clean = true
  for i, token in tokens {
    let ty = token.ty
    if ty == Space && i == length - 1 && !custom_property {
      clean = false
    } else if ty == CommentTok {
      let prev_safe = i == 0 || tokens[i - 1].ty == Space
      let next_safe = i + 1 >= length || tokens[i + 1].ty == Space
      if !prev_safe && !next_safe {
        if last_char == ',' {
          clean = false
        } else {
          value.write_string(token.text)
          last_char = token.text.at(token.text.length() - 1).to_int()
        }
      } else {
        clean = false
      }
    } else {
      value.write_string(token.text)
      if token.text.length() > 0 {
        last_char = token.text.at(token.text.length() - 1).to_int()
      }
    }
  }
  let value = value.to_string()
  if !clean {
    let raw = StringBuilder()
    for t in tokens {
      raw.write_string(t.text)
    }
    let rv = Some({ value, raw: raw.to_string(), })
    match prop {
      "selector" => node.raws.selector = rv
      "value" => node.raws.value = rv
      _ => node.raws.params = rv
    }
  }
  match prop {
    "selector" => node.selector = value
    "value" => node.value = value
    _ => node.params = value
  }
}
