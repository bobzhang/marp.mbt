// Port of PostCSS `lib/tokenize.js`.

///|
#derive(Eq)
priv enum TokType {
  Space
  Word
  Str
  Brackets
  OpenParen // (
  CloseParen // )
  OpenSquare // [
  CloseSquare // ]
  OpenCurly // {
  CloseCurly // }
  Semicolon
  Colon
  AtWord
  CommentTok
}

///|
priv struct Token {
  ty : TokType
  text : String
  start : Int32
  end : Int32
}

///|
priv struct Tokenizer {
  css : String
  mut pos : Int32
  returned : Array[Token]
  buffer : Array[String]
}

///|
fn Tokenizer::Tokenizer(css : String) -> Tokenizer {
  { css, pos: 0, returned: [], buffer: [], }
}

///|
fn Tokenizer::end_of_file(self : Tokenizer) -> Bool {
  self.returned.length() == 0 && self.pos >= self.css.length()
}

///|
fn Tokenizer::back(self : Tokenizer, t : Token) -> Unit {
  self.returned.push(t)
}

///|
fn Tokenizer::code(self : Tokenizer, i : Int32) -> Int32 {
  if i >= 0 && i < self.css.length() {
    self.css.at(i).to_int()
  } else {
    -1
  }
}

///|
fn index_of_from(s : String, needle : String, from : Int32) -> Int32 {
  if from > s.length() {
    return -1
  }
  match s.clamped_view(start=from).find(needle) {
    Some(i) => i + from
    None => -1
  }
}

///|
fn is_ws_code(c : Int32) -> Bool {
  c == ' ' || c == '\n' || c == '\t' || c == '\r' || c == 0x0C
}

///|
fn is_at_end_char(c : Int32) -> Bool {
  // RE_AT_END = /[\t\n\f\r "#'()/;[\\\]{}]/g
  match c {
    '\t'
    | '\n'
    | 0x0C
    | '\r'
    | ' '
    | '"'
    | '#'
    | '\''
    | '('
    | ')'
    | '/'
    | ';'
    | '['
    | '\\'
    | ']'
    | '{'
    | '}' => true
    _ => false
  }
}

///|
fn is_word_end_char(c : Int32) -> Bool {
  // RE_WORD_END = /[\t\n\f\r !"#'(),:;@[\\\]{}]|\/(?=\*)/g
  match c {
    '\t'
    | '\n'
    | 0x0C
    | '\r'
    | ' '
    | '!'
    | '"'
    | '#'
    | '\''
    | '('
    | ')'
    | ','
    | ':'
    | ';'
    | '@'
    | '['
    | '\\'
    | ']'
    | '{'
    | '}' => true
    _ => false
  }
}

///|
fn is_hex_code(c : Int32) -> Bool {
  (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')
}

///|
fn Tokenizer::unclosed(
  self : Tokenizer,
  what : String,
) -> Unit raise CssSyntaxError {
  raise syntax_error(self.css, "Unclosed " + what, self.pos)
}

///|
fn Tokenizer::next_token(self : Tokenizer) -> Token? raise CssSyntaxError {
  if self.returned.length() > 0 {
    return self.returned.pop()
  }
  let css = self.css
  let length = css.length()
  if self.pos >= length {
    return None
  }
  let pos = self.pos
  let code = self.code(pos)
  let token = match code {
    '\n' | ' ' | '\t' | '\r' | 0x0C => {
      let mut next = pos
      while true {
        next += 1
        if !is_ws_code(self.code(next)) {
          break
        }
      }
      self.pos = next - 1
      {
        ty: Space,
        text: css.unsafe_substring(start=pos, end=next),
        start: pos,
        end: next - 1,
      }
    }
    '[' => { ty: OpenSquare, text: "[", start: pos, end: pos, }
    ']' => { ty: CloseSquare, text: "]", start: pos, end: pos, }
    '{' => { ty: OpenCurly, text: "{", start: pos, end: pos, }
    '}' => { ty: CloseCurly, text: "}", start: pos, end: pos, }
    ':' => { ty: Colon, text: ":", start: pos, end: pos, }
    ';' => { ty: Semicolon, text: ";", start: pos, end: pos, }
    ')' => { ty: CloseParen, text: ")", start: pos, end: pos, }
    '(' => {
      let prev = match self.buffer.pop() {
        Some(p) => p
        None => ""
      }
      let n = self.code(pos + 1)
      if prev == "url" &&
        n != '\'' &&
        n != '"' &&
        n != ' ' &&
        n != '\n' &&
        n != '\t' &&
        n != 0x0C &&
        n != '\r' {
        let mut next = pos
        while true {
          let mut escaped = false
          next = index_of_from(css, ")", next + 1)
          if next == -1 {
            self.unclosed("bracket")
            next = pos
            break
          }
          let mut escape_pos = next
          while self.code(escape_pos - 1) == '\\' {
            escape_pos -= 1
            escaped = !escaped
          }
          if !escaped {
            break
          }
        }
        self.pos = next
        {
          ty: Brackets,
          text: css.unsafe_substring(start=pos, end=next + 1),
          start: pos,
          end: next,
        }
      } else {
        let next = index_of_from(css, ")", pos + 1)
        if next == -1 {
          { ty: OpenParen, text: "(", start: pos, end: pos, }
        } else {
          let content = css.unsafe_substring(start=pos, end=next + 1)
          if is_bad_bracket(content) {
            { ty: OpenParen, text: "(", start: pos, end: pos, }
          } else {
            self.pos = next
            { ty: Brackets, text: content, start: pos, end: next, }
          }
        }
      }
    }
    '\'' | '"' => {
      let quote = if code == '\'' { "'" } else { "\"" }
      let mut next = pos
      while true {
        let mut escaped = false
        next = index_of_from(css, quote, next + 1)
        if next == -1 {
          self.unclosed("string")
          next = pos + 1
          break
        }
        let mut escape_pos = next
        while self.code(escape_pos - 1) == '\\' {
          escape_pos -= 1
          escaped = !escaped
        }
        if !escaped {
          break
        }
      }
      self.pos = next
      {
        ty: Str,
        text: css.unsafe_substring(start=pos, end=next + 1),
        start: pos,
        end: next,
      }
    }
    '@' => {
      let mut next = pos + 1
      while next < length && !is_at_end_char(self.code(next)) {
        next += 1
      }
      // `next` is the index of the terminating char (or length)
      let next = next - 1
      let next = if next < pos { pos } else { next }
      self.pos = next
      {
        ty: AtWord,
        text: css.unsafe_substring(start=pos, end=next + 1),
        start: pos,
        end: next,
      }
    }
    '\\' => {
      let mut next = pos
      let mut escape = true
      while self.code(next + 1) == '\\' {
        next += 1
        escape = !escape
      }
      let c = self.code(next + 1)
      if escape &&
        c != '/' &&
        c != ' ' &&
        c != '\n' &&
        c != '\t' &&
        c != '\r' &&
        c != 0x0C &&
        c != -1 {
        next += 1
        if is_hex_code(self.code(next)) {
          while is_hex_code(self.code(next + 1)) {
            next += 1
          }
          if self.code(next + 1) == ' ' {
            next += 1
          }
        }
      }
      self.pos = next
      {
        ty: Word,
        text: css.unsafe_substring(start=pos, end=next + 1),
        start: pos,
        end: next,
      }
    }
    _ =>
      if code == '/' && self.code(pos + 1) == '*' {
        let found = index_of_from(css, "*/", pos + 2)
        let next = if found == -1 {
          self.unclosed("comment")
          length - 1
        } else {
          found + 1
        }
        self.pos = next
        {
          ty: CommentTok,
          text: css.unsafe_substring(start=pos, end=next + 1),
          start: pos,
          end: next,
        }
      } else {
        let mut next = pos + 1
        while next < length {
          let c = self.code(next)
          if is_word_end_char(c) || (c == '/' && self.code(next + 1) == '*') {
            break
          }
          next += 1
        }
        let next = next - 1
        self.pos = next
        let t = {
          ty: Word,
          text: css.unsafe_substring(start=pos, end=next + 1),
          start: pos,
          end: next,
        }
        self.buffer.push(t.text)
        t
      }
  }
  self.pos += 1
  Some(token)
}

///|
/// RE_BAD_BRACKET = /.[\r\n"'(/\\]/
fn is_bad_bracket(content : String) -> Bool {
  for i = 1; i < content.length(); i = i + 1 {
    match content.at(i).to_int() {
      '\r' | '\n' | '"' | '\'' | '(' | '/' | '\\' => return true
      _ => ()
    }
  }
  false
}
