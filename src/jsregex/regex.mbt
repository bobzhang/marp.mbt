// A backtracking regular expression engine with ECMAScript semantics.
//
// Patterns are matched against UTF-16 code units, like JavaScript without
// the `u` flag; with `u`, surrogate pairs are matched as one code point.
// Supported: alternation, (non-)capturing and named groups, lookahead and
// lookbehind, backreferences, greedy and lazy quantifiers, classes with
// \d \w \s and (with `u`) \p{..} escapes, anchors, \b \B, and the flags
// `i` (ignore case), `m` (multiline), `s` (dotAll), `u`, `g` and `y`
// (recorded; use `exec` / `match_at` for global and sticky matching).

///|
pub suberror RegexError {
  RegexError(String)
}

///|
priv enum ClassItem {
  Range(Int32, Int32)
  Digit(Bool)
  Word(Bool)
  Space(Bool)
  Prop(String, Bool)
}

///|
priv enum Node {
  Empty
  Char(Int32)
  Any
  Set(Array[ClassItem], Bool)
  Seq(Array[Node])
  Alt(Array[Node])
  Group(Node, Int32)
  Repeat(Node, Int32, Int32, Bool, Array[Int32])
  Bol
  Eol
  WordBoundary(Bool)
  Look(Node, Bool, Bool)
  BackRef(Int32)
  NamedBackRef(String)
}

///|
priv struct First {
  ascii : FixedArray[Bool]
  ranges : Array[(Int32, Int32)]
}

///|
pub struct Regex {
  source : String
  flags : String
  global : Bool
  sticky : Bool
  ignore_case : Bool
  multiline : Bool
  dot_all : Bool
  unicode : Bool
  priv node : Node
  priv group_count : Int32
  priv names : Map[String, Int32]
  priv first : First?
}

///|
pub struct Match {
  input : String
  index : Int32
  end : Int32
  priv caps : FixedArray[Int32]
  priv names : Map[String, Int32]
}

///|
pub fn Match::group_start(self : Match, i : Int32) -> Int32 {
  if i == 0 {
    self.index
  } else if i * 2 + 1 < self.caps.length() {
    self.caps[i * 2]
  } else {
    -1
  }
}

///|
pub fn Match::group_end(self : Match, i : Int32) -> Int32 {
  if i == 0 {
    self.end
  } else if i * 2 + 1 < self.caps.length() {
    self.caps[i * 2 + 1]
  } else {
    -1
  }
}

///|
/// The text of group `i` (0 is the whole match), or None when unmatched.
pub fn Match::group(self : Match, i : Int32) -> String? {
  let s = self.group_start(i)
  let e = self.group_end(i)
  if s < 0 || e < 0 {
    None
  } else {
    Some(self.input.unsafe_substring(start=s, end=e))
  }
}

///|
pub fn Match::named(self : Match, name : String) -> String? {
  match self.names.get(name) {
    Some(i) => self.group(i)
    None => None
  }
}

///|
pub fn Match::matched(self : Match) -> String {
  self.input.unsafe_substring(start=self.index, end=self.end)
}

///|
/// Number of capture groups.
pub fn Match::length(self : Match) -> Int32 {
  self.caps.length() / 2
}

// --- parser ---------------------------------------------------------------

///|
priv struct Parser {
  src : Array[Int32]
  mut pos : Int32
  unicode : Bool
  mut ngroups : Int32
  total_groups : Int32
  names : Map[String, Int32]
}

///|
fn code_points(s : String, unicode : Bool) -> Array[Int32] {
  let out = []
  let n = s.length()
  let mut i = 0
  while i < n {
    let c = s.code_unit_at(i).to_int()
    if unicode && c >= 0xD800 && c <= 0xDBFF && i + 1 < n {
      let d = s.code_unit_at(i + 1).to_int()
      if d >= 0xDC00 && d <= 0xDFFF {
        out.push(0x10000 + ((c - 0xD800) << 10) + (d - 0xDC00))
        i += 2
        continue
      }
    }
    out.push(c)
    i += 1
  }
  out
}

///|
fn count_groups(src : Array[Int32]) -> Int32 {
  let mut n = 0
  let mut i = 0
  let mut in_class = false
  while i < src.length() {
    let c = src[i]
    if c == '\\'.to_int() {
      i += 2
      continue
    }
    if in_class {
      if c == ']'.to_int() {
        in_class = false
      }
    } else if c == '['.to_int() {
      in_class = true
    } else if c == '('.to_int() {
      if i + 1 < src.length() && src[i + 1] == '?'.to_int() {
        if i + 2 < src.length() &&
          src[i + 2] == '<'.to_int() &&
          i + 3 < src.length() &&
          src[i + 3] != '='.to_int() &&
          src[i + 3] != '!'.to_int() {
          n += 1
        }
      } else {
        n += 1
      }
    }
    i += 1
  }
  n
}

///|
fn Parser::peek(self : Parser) -> Int32 {
  if self.pos < self.src.length() {
    self.src[self.pos]
  } else {
    -1
  }
}

///|
fn Parser::peek_at(self : Parser, off : Int32) -> Int32 {
  if self.pos + off < self.src.length() {
    self.src[self.pos + off]
  } else {
    -1
  }
}

///|
fn Parser::eat(self : Parser, c : Char) -> Bool {
  if self.peek() == c.to_int() {
    self.pos += 1
    true
  } else {
    false
  }
}

///|
fn Parser::error(self : Parser, msg : String) -> RegexError {
  RegexError("Invalid regular expression: \{msg} at \{self.pos}")
}

///|
fn Parser::parse_alt(self : Parser) -> Node raise RegexError {
  let alts = [self.parse_seq()]
  while self.eat('|') {
    alts.push(self.parse_seq())
  }
  if alts.length() == 1 {
    alts[0]
  } else {
    Alt(alts)
  }
}

///|
fn Parser::parse_seq(self : Parser) -> Node raise RegexError {
  let items = []
  while self.pos < self.src.length() {
    let c = self.peek()
    if c == '|'.to_int() || c == ')'.to_int() {
      break
    }
    let atom = self.parse_atom()
    items.push(self.parse_quantifier(atom))
  }
  match items.length() {
    0 => Empty
    1 => items[0]
    _ => Seq(items)
  }
}

///|
fn is_digit_cp(c : Int32) -> Bool {
  c >= '0'.to_int() && c <= '9'.to_int()
}

///|
fn Parser::parse_int(self : Parser) -> Int32? {
  let start = self.pos
  let mut v = 0
  while is_digit_cp(self.peek()) {
    v = v * 10 + (self.peek() - '0'.to_int())
    if v > 100000000 {
      v = 100000000
    }
    self.pos += 1
  }
  if self.pos == start {
    None
  } else {
    Some(v)
  }
}

///|
fn Parser::parse_quantifier(
  self : Parser,
  atom : Node,
) -> Node raise RegexError {
  let c = self.peek()
  let (min, max) = if c == '*'.to_int() {
    self.pos += 1
    (0, -1)
  } else if c == '+'.to_int() {
    self.pos += 1
    (1, -1)
  } else if c == '?'.to_int() {
    self.pos += 1
    (0, 1)
  } else if c == '{'.to_int() {
    let save = self.pos
    self.pos += 1
    match self.parse_int() {
      Some(lo) => {
        let hi = if self.eat(',') {
          match self.parse_int() {
            Some(h) => h
            None => -1
          }
        } else {
          lo
        }
        if self.eat('}') {
          (lo, hi)
        } else {
          self.pos = save
          return atom
        }
      }
      None => {
        self.pos = save
        return atom
      }
    }
  } else {
    return atom
  }
  match atom {
    Bol | Eol | WordBoundary(_) =>
      if self.unicode {
        raise self.error("nothing to repeat")
      }
    Look(_, _, _) if self.unicode => raise self.error("nothing to repeat")
    _ => ()
  }
  let greedy = !self.eat('?')
  let groups = []
  collect_groups(atom, groups)
  Repeat(atom, min, max, greedy, groups)
}

///|
fn collect_groups(node : Node, out : Array[Int32]) -> Unit {
  match node {
    Group(n, i) => {
      out.push(i)
      collect_groups(n, out)
    }
    Seq(xs) | Alt(xs) =>
      for x in xs {
        collect_groups(x, out)
      }
    Repeat(n, _, _, _, _) | Look(n, _, _) => collect_groups(n, out)
    _ => ()
  }
}

///|
fn Parser::parse_group_name(self : Parser) -> String raise RegexError {
  let buf = StringBuilder()
  while self.peek() != '>'.to_int() {
    if self.peek() < 0 {
      raise self.error("invalid capture group name")
    }
    buf.write_char(Int32::unsafe_to_char(self.peek()))
    self.pos += 1
  }
  self.pos += 1
  buf.to_string()
}

///|
fn Parser::parse_atom(self : Parser) -> Node raise RegexError {
  let c = self.peek()
  self.pos += 1
  if c == '^'.to_int() {
    Bol
  } else if c == '$'.to_int() {
    Eol
  } else if c == '.'.to_int() {
    Any
  } else if c == '('.to_int() {
    let node = if self.eat('?') {
      if self.eat(':') {
        self.parse_alt()
      } else if self.eat('=') {
        Look(self.parse_alt(), true, false)
      } else if self.eat('!') {
        Look(self.parse_alt(), true, true)
      } else if self.peek() == '<'.to_int() &&
        (self.peek_at(1) == '='.to_int() || self.peek_at(1) == '!'.to_int()) {
        self.pos += 1
        let neg = self.peek() == '!'.to_int()
        self.pos += 1
        Look(self.parse_alt(), false, neg)
      } else if self.eat('<') {
        let name = self.parse_group_name()
        self.ngroups += 1
        let idx = self.ngroups
        self.names[name] = idx
        Group(self.parse_alt(), idx)
      } else {
        raise self.error("invalid group")
      }
    } else {
      self.ngroups += 1
      let idx = self.ngroups
      Group(self.parse_alt(), idx)
    }
    if !self.eat(')') {
      raise self.error("unterminated group")
    }
    node
  } else if c == ')'.to_int() {
    raise self.error("unmatched ')'")
  } else if c == '['.to_int() {
    self.parse_class()
  } else if c == '\\'.to_int() {
    self.parse_escape()
  } else if c == '*'.to_int() || c == '+'.to_int() || c == '?'.to_int() {
    raise self.error("nothing to repeat")
  } else {
    Char(c)
  }
}

///|
fn hex_val(c : Int32) -> Int32 {
  if c >= '0'.to_int() && c <= '9'.to_int() {
    c - '0'.to_int()
  } else if c >= 'a'.to_int() && c <= 'f'.to_int() {
    c - 'a'.to_int() + 10
  } else if c >= 'A'.to_int() && c <= 'F'.to_int() {
    c - 'A'.to_int() + 10
  } else {
    -1
  }
}

///|
fn Parser::parse_hex(self : Parser, n : Int32) -> Int32? {
  let mut v = 0
  for i in 0..<n {
    let h = hex_val(self.peek_at(i))
    if h < 0 {
      return None
    }
    v = v * 16 + h
  }
  self.pos += n
  Some(v)
}

///|
/// Parses the character escape after `\` (shared by atoms and classes).
/// Returns a code point, or a class item for \d \w \s \p.
fn Parser::parse_char_escape(
  self : Parser,
  in_class : Bool,
) -> Result[Int32, ClassItem] raise RegexError {
  let c = self.peek()
  if c < 0 {
    raise self.error("\\ at end of pattern")
  }
  self.pos += 1
  match Int32::unsafe_to_char(c) {
    'd' => Err(Digit(false))
    'D' => Err(Digit(true))
    'w' => Err(Word(false))
    'W' => Err(Word(true))
    's' => Err(Space(false))
    'S' => Err(Space(true))
    't' => Ok(9)
    'n' => Ok(10)
    'v' => Ok(11)
    'f' => Ok(12)
    'r' => Ok(13)
    'b' if in_class => Ok(8)
    '0' if !is_digit_cp(self.peek()) => Ok(0)
    'c' => {
      let l = self.peek()
      if (l >= 'a'.to_int() && l <= 'z'.to_int()) ||
        (l >= 'A'.to_int() && l <= 'Z'.to_int()) {
        self.pos += 1
        Ok(l % 32)
      } else {
        self.pos -= 1
        Ok('\\'.to_int())
      }
    }
    'x' =>
      match self.parse_hex(2) {
        Some(v) => Ok(v)
        None => Ok('x'.to_int())
      }
    'u' =>
      if self.unicode && self.peek() == '{'.to_int() {
        self.pos += 1
        let mut v = 0
        while self.peek() != '}'.to_int() {
          let h = hex_val(self.peek())
          if h < 0 {
            raise self.error("invalid unicode escape")
          }
          v = v * 16 + h
          self.pos += 1
        }
        self.pos += 1
        Ok(v)
      } else {
        match self.parse_hex(4) {
          Some(hi) => {
            if self.unicode &&
              hi >= 0xD800 &&
              hi <= 0xDBFF &&
              self.peek() == '\\'.to_int() &&
              self.peek_at(1) == 'u'.to_int() {
              let save = self.pos
              self.pos += 2
              match self.parse_hex(4) {
                Some(lo) if lo >= 0xDC00 && lo <= 0xDFFF =>
                  return Ok(0x10000 + ((hi - 0xD800) << 10) + (lo - 0xDC00))
                _ => self.pos = save
              }
            }
            Ok(hi)
          }
          None => Ok('u'.to_int())
        }
      }
    'p' | 'P' if self.unicode && self.peek() == '{'.to_int() => {
      self.pos += 1
      let buf = StringBuilder()
      while self.peek() != '}'.to_int() && self.peek() >= 0 {
        buf.write_char(Int32::unsafe_to_char(self.peek()))
        self.pos += 1
      }
      self.pos += 1
      Err(Prop(buf.to_string(), c == 'P'.to_int()))
    }
    _ => Ok(c)
  }
}

///|
fn Parser::parse_escape(self : Parser) -> Node raise RegexError {
  let c = self.peek()
  if c == 'b'.to_int() {
    self.pos += 1
    return WordBoundary(true)
  }
  if c == 'B'.to_int() {
    self.pos += 1
    return WordBoundary(false)
  }
  if c == 'k'.to_int() && self.peek_at(1) == '<'.to_int() {
    self.pos += 2
    return NamedBackRef(self.parse_group_name())
  }
  if c >= '1'.to_int() && c <= '9'.to_int() {
    let save = self.pos
    match self.parse_int() {
      Some(n) if n <= self.total_groups => return BackRef(n)
      _ => {
        self.pos = save
        // legacy octal escape
        let mut v = 0
        let mut k = 0
        while k < 3 &&
              self.peek() >= '0'.to_int() &&
              self.peek() <= '7'.to_int() &&
              v * 8 + (self.peek() - '0'.to_int()) <= 255 {
          v = v * 8 + (self.peek() - '0'.to_int())
          self.pos += 1
          k += 1
        }
        if k == 0 {
          self.pos += 1
          return Char(c)
        }
        return Char(v)
      }
    }
  }
  match self.parse_char_escape(false) {
    Ok(cp) => Char(cp)
    Err(item) => Set([item], false)
  }
}

///|
fn Parser::parse_class_atom(
  self : Parser,
) -> Result[Int32, ClassItem] raise RegexError {
  let c = self.peek()
  if c < 0 {
    raise self.error("unterminated character class")
  }
  self.pos += 1
  if c == '\\'.to_int() {
    self.parse_char_escape(true)
  } else {
    Ok(c)
  }
}

///|
fn Parser::parse_class(self : Parser) -> Node raise RegexError {
  let negated = self.eat('^')
  let items = []
  while self.peek() != ']'.to_int() {
    if self.peek() < 0 {
      raise self.error("unterminated character class")
    }
    let a = self.parse_class_atom()
    if self.peek() == '-'.to_int() &&
      self.peek_at(1) != ']'.to_int() &&
      self.peek_at(1) >= 0 {
      match a {
        Ok(lo) => {
          self.pos += 1
          match self.parse_class_atom() {
            Ok(hi) => {
              if hi < lo {
                raise self.error("range out of order in character class")
              }
              items.push(Range(lo, hi))
            }
            Err(item) => {
              items.push(Range(lo, lo))
              items.push(Range('-'.to_int(), '-'.to_int()))
              items.push(item)
            }
          }
          continue
        }
        Err(_) => ()
      }
    }
    match a {
      Ok(cp) => items.push(Range(cp, cp))
      Err(item) => items.push(item)
    }
  }
  self.pos += 1
  Set(items, negated)
}

///|
fn resolve_names(
  node : Node,
  names : Map[String, Int32],
) -> Node raise RegexError {
  match node {
    NamedBackRef(n) =>
      match names.get(n) {
        Some(i) => BackRef(i)
        None => raise RegexError("Invalid named capture referenced")
      }
    Seq(xs) => Seq(xs.map(x => resolve_names(x, names)))
    Alt(xs) => Alt(xs.map(x => resolve_names(x, names)))
    Group(n, i) => Group(resolve_names(n, names), i)
    Repeat(n, a, b, g, gs) => Repeat(resolve_names(n, names), a, b, g, gs)
    Look(n, a, b) => Look(resolve_names(n, names), a, b)
    _ => node
  }
}

///|
/// Compiles `source` with JavaScript `flags` (any of "dgimsuyv").
pub fn Regex::new(
  source : String,
  flags~ : String = "",
) -> Regex raise RegexError {
  let has = (c : Char) => flags.contains_char(c)
  let unicode = has('u') || has('v')
  let ignore_case = has('i')
  let src = code_points(source, unicode)
  let p : Parser = {
    src,
    pos: 0,
    unicode,
    ngroups: 0,
    total_groups: count_groups(src),
    names: Map([]),
  }
  let node = p.parse_alt()
  if p.pos < src.length() {
    raise p.error("unmatched ')'")
  }
  let node = if p.names.is_empty() {
    node
  } else {
    resolve_names(node, p.names)
  }
  let r : Regex = {
    source,
    flags,
    global: has('g'),
    sticky: has('y'),
    ignore_case,
    multiline: has('m'),
    dot_all: has('s'),
    unicode,
    node,
    group_count: p.ngroups,
    names: p.names,
    first: None,
  }
  { ..r, first: compute_first(r, node), }
}

///|
pub fn Regex::group_count(self : Regex) -> Int32 {
  self.group_count
}

///|
pub fn Regex::group_names(self : Regex) -> Map[String, Int32] {
  self.names
}

// --- character predicates -----------------------------------------------

///|
fn is_line_terminator(c : Int32) -> Bool {
  c == 10 || c == 13 || c == 0x2028 || c == 0x2029
}

///|
fn is_word_cp(c : Int32) -> Bool {
  (c >= 'a'.to_int() && c <= 'z'.to_int()) ||
  (c >= 'A'.to_int() && c <= 'Z'.to_int()) ||
  (c >= '0'.to_int() && c <= '9'.to_int()) ||
  c == '_'.to_int()
}

///|
fn is_space_cp(c : Int32) -> Bool {
  match c {
    9
    | 10
    | 11
    | 12
    | 13
    | 32
    | 0xA0
    | 0x1680
    | 0x2028
    | 0x2029
    | 0x202F
    | 0x205F
    | 0x3000
    | 0xFEFF => true
    _ => c >= 0x2000 && c <= 0x200A
  }
}

///|
let upper_cache : Map[Int32, Int32] = Map([])

///|
let lower_cache : Map[Int32, Int32] = Map([])

///|
fn single_cp(s : String, fallback : Int32) -> Int32 {
  let cps = code_points(s, true)
  if cps.length() == 1 {
    cps[0]
  } else {
    fallback
  }
}

///|
fn to_upper_cp(c : Int32) -> Int32 {
  if c < 128 {
    if c >= 'a'.to_int() && c <= 'z'.to_int() {
      c - 32
    } else {
      c
    }
  } else if (c >= 0xD800 && c <= 0xDFFF) || c > 0x10FFFF {
    c
  } else {
    match upper_cache.get(c) {
      Some(u) => u
      None => {
        let u = single_cp(Int32::unsafe_to_char(c).to_string().to_upper(), c)
        upper_cache[c] = u
        u
      }
    }
  }
}

///|
fn to_lower_cp(c : Int32) -> Int32 {
  if c < 128 {
    if c >= 'A'.to_int() && c <= 'Z'.to_int() {
      c + 32
    } else {
      c
    }
  } else if (c >= 0xD800 && c <= 0xDFFF) || c > 0x10FFFF {
    c
  } else {
    match lower_cache.get(c) {
      Some(u) => u
      None => {
        let u = single_cp(Int32::unsafe_to_char(c).to_string().to_lower(), c)
        lower_cache[c] = u
        u
      }
    }
  }
}

///|
/// ECMAScript Canonicalize for case-insensitive matching.
fn canonicalize(c : Int32, unicode : Bool) -> Int32 {
  if unicode {
    to_lower_cp(to_upper_cp(c))
  } else {
    let u = to_upper_cp(c)
    if c >= 128 && u < 128 {
      c
    } else {
      u
    }
  }
}

///|
fn general_category_name(c : Int32) -> String {
  if c < 0 || c > 0x10FFFF || (c >= 0xD800 && c <= 0xDFFF) {
    return "Cs"
  }
  let gc = @ucd.general_category(Int32::unsafe_to_char(c))
  match gc {
    Lu => "Lu"
    Ll => "Ll"
    Lt => "Lt"
    Lm => "Lm"
    Lo => "Lo"
    Mn => "Mn"
    Mc => "Mc"
    Me => "Me"
    Nd => "Nd"
    Nl => "Nl"
    No => "No"
    Pc => "Pc"
    Pd => "Pd"
    Ps => "Ps"
    Pe => "Pe"
    Pi => "Pi"
    Pf => "Pf"
    Po => "Po"
    Sm => "Sm"
    Sc => "Sc"
    Sk => "Sk"
    So => "So"
    Zs => "Zs"
    Zl => "Zl"
    Zp => "Zp"
    Cc => "Cc"
    Cf => "Cf"
    Cs => "Cs"
    Co => "Co"
    _ => "Cn"
  }
}

///|
fn prop_matches(name : String, c : Int32) -> Bool {
  let name = if name.has_prefix("General_Category=") {
    name.unsafe_substring(start=17, end=name.length())
  } else if name.has_prefix("gc=") {
    name.unsafe_substring(start=3, end=name.length())
  } else {
    name
  }
  let gc = general_category_name(c)
  match name {
    "L" | "Letter" => gc.has_prefix("L")
    "Lu" | "Uppercase_Letter" => gc == "Lu"
    "Ll" | "Lowercase_Letter" => gc == "Ll"
    "LC" | "Cased_Letter" => gc == "Lu" || gc == "Ll" || gc == "Lt"
    "M" | "Mark" => gc.has_prefix("M")
    "N" | "Number" => gc.has_prefix("N")
    "Nd" | "Decimal_Number" | "digit" => gc == "Nd"
    "P" | "Punctuation" | "punct" => gc.has_prefix("P")
    "S" | "Symbol" => gc.has_prefix("S")
    "Z" | "Separator" => gc.has_prefix("Z")
    "C" | "Other" => gc.has_prefix("C")
    "Alphabetic" | "Alpha" => @ucd.is_alphabetic(Int32::unsafe_to_char(c))
    "White_Space" | "space" => @ucd.is_white_space(Int32::unsafe_to_char(c))
    "Uppercase" | "Upper" => @ucd.is_uppercase(Int32::unsafe_to_char(c))
    "Lowercase" | "Lower" => @ucd.is_lowercase(Int32::unsafe_to_char(c))
    "ID_Start" | "IDS" | "XID_Start" | "XIDS" =>
      @ucd.is_xid_start(Int32::unsafe_to_char(c))
    "ID_Continue" | "IDC" | "XID_Continue" | "XIDC" =>
      @ucd.is_xid_continue(Int32::unsafe_to_char(c))
    "Extended_Pictographic" | "ExtPict" =>
      @ucd.is_extended_pictographic(Int32::unsafe_to_char(c))
    "Emoji_Presentation" | "EPres" =>
      @ucd.is_emoji_presentation(Int32::unsafe_to_char(c))
    "Emoji_Modifier" | "EMod" =>
      @ucd.is_emoji_modifier(Int32::unsafe_to_char(c))
    "Emoji_Modifier_Base" | "EBase" =>
      @ucd.is_emoji_modifier_base(Int32::unsafe_to_char(c))
    "Regional_Indicator" | "RI" =>
      @ucd.is_regional_indicator(Int32::unsafe_to_char(c))
    "Any" => true
    "ASCII" => c < 128
    _ => gc == name
  }
}

///|
fn item_matches(item : ClassItem, c : Int32) -> Bool {
  match item {
    Range(lo, hi) => c >= lo && c <= hi
    Digit(neg) => is_digit_cp(c) != neg
    Word(neg) => is_word_cp(c) != neg
    Space(neg) => is_space_cp(c) != neg
    Prop(name, neg) => prop_matches(name, c) != neg
  }
}

///|
fn Regex::set_matches(
  self : Regex,
  items : Array[ClassItem],
  negated : Bool,
  c : Int32,
) -> Bool {
  let mut hit = false
  for item in items {
    if item_matches(item, c) {
      hit = true
      break
    }
  }
  if !hit && self.ignore_case {
    let u = to_upper_cp(c)
    let l = to_lower_cp(c)
    for item in items {
      match item {
        Range(_, _) =>
          if (u != c && item_matches(item, u)) ||
            (l != c && item_matches(item, l)) {
            hit = true
            break
          }
        _ => ()
      }
    }
  }
  hit != negated
}

// --- first-character filter ----------------------------------------------

///|
fn First::add(self : First, lo : Int32, hi : Int32) -> Unit {
  let mut lo = lo
  while lo <= hi && lo < 128 {
    self.ascii[lo] = true
    lo += 1
  }
  if lo <= hi {
    self.ranges.push((lo, hi))
  }
}

///|
fn First::accepts(self : First, c : Int32) -> Bool {
  if c < 128 {
    return self.ascii[c]
  }
  for r in self.ranges {
    if c >= r.0 && c <= r.1 {
      return true
    }
  }
  false
}

///|
/// Collects the code units that can start a match into `f`.
/// Returns Some(nullable) or None when any character may start a match.
fn Regex::collect_first(self : Regex, node : Node, f : First) -> Bool? {
  match node {
    Empty | Bol | Eol | WordBoundary(_) | Look(_, _, _) => Some(true)
    Char(c) => {
      let add = (cp : Int32) => {
        if cp > 0xFFFF {
          // first code unit of the surrogate pair
          let hi = 0xD800 + ((cp - 0x10000) >> 10)
          f.add(hi, hi)
        } else {
          f.add(cp, cp)
        }
      }
      add(c)
      if self.ignore_case {
        add(to_upper_cp(c))
        add(to_lower_cp(c))
        add(canonicalize(c, self.unicode))
      }
      Some(false)
    }
    Set(items, false) if !self.ignore_case => {
      for item in items {
        match item {
          Range(lo, hi) =>
            if hi > 0xFFFF {
              if lo > 0xFFFF {
                f.add(
                  0xD800 + ((lo - 0x10000) >> 10),
                  0xD800 + ((hi - 0x10000) >> 10),
                )
              } else {
                f.add(lo, 0xFFFF)
                f.add(0xD800, 0xDBFF)
              }
            } else {
              f.add(lo, hi)
            }
          Digit(false) => f.add('0'.to_int(), '9'.to_int())
          _ => return None
        }
      }
      Some(false)
    }
    Seq(xs) => {
      for x in xs {
        match self.collect_first(x, f) {
          None => return None
          Some(false) => return Some(false)
          Some(true) => ()
        }
      }
      Some(true)
    }
    Alt(xs) => {
      let mut nullable = false
      for x in xs {
        match self.collect_first(x, f) {
          None => return None
          Some(true) => nullable = true
          Some(false) => ()
        }
      }
      Some(nullable)
    }
    Group(n, _) => self.collect_first(n, f)
    Repeat(n, min, _, _, _) =>
      match self.collect_first(n, f) {
        None => None
        Some(nullable) => Some(nullable || min == 0)
      }
    _ => None
  }
}

///|
fn compute_first(r : Regex, node : Node) -> First? {
  let f : First = { ascii: FixedArray::make(128, false), ranges: [], }
  match r.collect_first(node, f) {
    Some(false) => Some(f)
    _ => None
  }
}

// --- matcher --------------------------------------------------------------

///|
priv struct Ctx {
  re : Regex
  input : String
  len : Int32
  caps : FixedArray[Int32]
}

///|
fn Ctx::unit(self : Ctx, i : Int32) -> Int32 {
  self.input.code_unit_at(i).to_int()
}

///|
/// Reads the character at `pos`: (code point, width), or (-1, 0) at end.
fn Ctx::char_at(self : Ctx, pos : Int32) -> (Int32, Int32) {
  if pos >= self.len {
    return (-1, 0)
  }
  let c = self.unit(pos)
  if self.re.unicode && c >= 0xD800 && c <= 0xDBFF && pos + 1 < self.len {
    let d = self.unit(pos + 1)
    if d >= 0xDC00 && d <= 0xDFFF {
      return (0x10000 + ((c - 0xD800) << 10) + (d - 0xDC00), 2)
    }
  }
  (c, 1)
}

///|
/// Width of a single-character node match at `pos`, or -1.
fn Ctx::single(self : Ctx, node : Node, pos : Int32) -> Int32 {
  let (c, w) = self.char_at(pos)
  if c < 0 {
    return -1
  }
  let ok = match node {
    Char(p) =>
      c == p ||
      (
        self.re.ignore_case &&
        canonicalize(c, self.re.unicode) == canonicalize(p, self.re.unicode)
      )
    Any => self.re.dot_all || !is_line_terminator(c)
    Set(items, neg) => self.re.set_matches(items, neg, c)
    _ => false
  }
  if ok {
    w
  } else {
    -1
  }
}

///|
fn is_single(node : Node) -> Bool {
  match node {
    Char(_) | Any | Set(_, _) => true
    _ => false
  }
}

///|
fn Ctx::is_word_at(self : Ctx, pos : Int32) -> Bool {
  pos >= 0 && pos < self.len && is_word_cp(self.unit(pos))
}

///|
fn Ctx::m(self : Ctx, node : Node, pos : Int32, k : (Int32) -> Bool) -> Bool {
  match node {
    Empty => k(pos)
    Char(_) | Any | Set(_, _) => {
      let w = self.single(node, pos)
      w >= 0 && k(pos + w)
    }
    Seq(xs) => self.seq(xs, 0, pos, k)
    Alt(xs) => {
      for x in xs {
        if self.m(x, pos, k) {
          return true
        }
      }
      false
    }
    Group(n, i) =>
      self.m(n, pos, fn(e) {
        let ps = self.caps[i * 2]
        let pe = self.caps[i * 2 + 1]
        self.caps[i * 2] = pos
        self.caps[i * 2 + 1] = e
        if k(e) {
          true
        } else {
          self.caps[i * 2] = ps
          self.caps[i * 2 + 1] = pe
          false
        }
      })
    Repeat(n, min, max, greedy, groups) =>
      if is_single(n) {
        self.repeat_single(n, min, max, greedy, pos, k)
      } else {
        self.repeat(n, min, max, greedy, groups, 0, pos, k)
      }
    Bol =>
      (
        pos == 0 ||
        (self.re.multiline && is_line_terminator(self.unit(pos - 1)))
      ) &&
      k(pos)
    Eol =>
      (
        pos == self.len ||
        (self.re.multiline && is_line_terminator(self.unit(pos)))
      ) &&
      k(pos)
    WordBoundary(want) => {
      let a = self.is_word_at(pos - 1)
      let b = self.is_word_at(pos)
      (a != b) == want && k(pos)
    }
    Look(n, ahead, negated) => {
      let saved = self.caps.copy()
      let hit = if ahead {
        self.m(n, pos, fn(_) { true })
      } else {
        let mut found = false
        let mut start = pos
        while start >= 0 {
          if self.m(n, start, fn(e) { e == pos }) {
            found = true
            break
          }
          start -= 1
        }
        found
      }
      if negated {
        saved.blit_to(self.caps, len=saved.length())
        !hit && k(pos)
      } else if hit {
        if k(pos) {
          true
        } else {
          saved.blit_to(self.caps, len=saved.length())
          false
        }
      } else {
        saved.blit_to(self.caps, len=saved.length())
        false
      }
    }
    BackRef(i) => {
      let s = self.caps[i * 2]
      let e = self.caps[i * 2 + 1]
      if s < 0 || e < 0 {
        return k(pos)
      }
      let n = e - s
      if pos + n > self.len {
        return false
      }
      for j in 0..<n {
        let a = self.unit(s + j)
        let b = self.unit(pos + j)
        if a != b &&
          !(self.re.ignore_case &&
          canonicalize(a, false) == canonicalize(b, false)) {
          return false
        }
      }
      k(pos + n)
    }
    NamedBackRef(_) => k(pos)
  }
}

///|
fn Ctx::seq(
  self : Ctx,
  xs : Array[Node],
  i : Int32,
  pos : Int32,
  k : (Int32) -> Bool,
) -> Bool {
  if i == xs.length() {
    k(pos)
  } else if is_single(xs[i]) {
    // iterate through runs of single characters without extra closures
    let w = self.single(xs[i], pos)
    w >= 0 && self.seq(xs, i + 1, pos + w, k)
  } else {
    self.m(xs[i], pos, fn(p) { self.seq(xs, i + 1, p, k) })
  }
}

///|
fn Ctx::repeat_single(
  self : Ctx,
  n : Node,
  min : Int32,
  max : Int32,
  greedy : Bool,
  pos : Int32,
  k : (Int32) -> Bool,
) -> Bool {
  // positions[i] = position after i matches
  let positions = [pos]
  let mut p = pos
  while max < 0 || positions.length() - 1 < max {
    let w = self.single(n, p)
    if w < 0 {
      break
    }
    p += w
    positions.push(p)
    if !greedy && positions.length() - 1 >= min {
      // lazy: try the continuation as soon as possible
      ()
    }
  }
  let count = positions.length() - 1
  if count < min {
    return false
  }
  if greedy {
    let mut i = count
    while i >= min {
      if k(positions[i]) {
        return true
      }
      i -= 1
    }
    false
  } else {
    for i in min..<=count {
      if k(positions[i]) {
        return true
      }
    }
    false
  }
}

///|
fn Ctx::repeat(
  self : Ctx,
  n : Node,
  min : Int32,
  max : Int32,
  greedy : Bool,
  groups : Array[Int32],
  count : Int32,
  pos : Int32,
  k : (Int32) -> Bool,
) -> Bool {
  if max >= 0 && count >= max {
    return k(pos)
  }
  let try_more = () => {
    // captures inside the atom are cleared at each iteration
    let saved = groups.map(i => (self.caps[i * 2], self.caps[i * 2 + 1]))
    for i in groups {
      self.caps[i * 2] = -1
      self.caps[i * 2 + 1] = -1
    }
    let ok = self.m(n, pos, fn(p) {
      if p == pos && count >= min {
        false
      } else {
        self.repeat(n, min, max, greedy, groups, count + 1, p, k)
      }
    })
    if !ok {
      for j, i in groups {
        self.caps[i * 2] = saved[j].0
        self.caps[i * 2 + 1] = saved[j].1
      }
    }
    ok
  }
  if greedy {
    try_more() || (count >= min && k(pos))
  } else {
    (count >= min && k(pos)) || try_more()
  }
}

///|
fn Regex::try_at(self : Regex, ctx : Ctx, pos : Int32) -> Int32 {
  ctx.caps.fill(-1)
  let mut end = -1
  if ctx.m(self.node, pos, fn(e) {
      end = e
      true
    }) {
    end
  } else {
    -1
  }
}

///|
fn Regex::new_ctx(self : Regex, input : String) -> Ctx {
  {
    re: self,
    input,
    len: input.length(),
    caps: FixedArray::make((self.group_count + 1) * 2, -1),
  }
}

///|
fn Regex::make_match(
  self : Regex,
  ctx : Ctx,
  pos : Int32,
  end : Int32,
) -> Match {
  ctx.caps[0] = pos
  ctx.caps[1] = end
  {
    input: ctx.input,
    index: pos,
    end,
    caps: ctx.caps.copy(),
    names: self.names,
  }
}

///|
/// Matches only at `pos` (like a sticky regex).
pub fn Regex::match_at(self : Regex, input : String, pos : Int32) -> Match? {
  if pos < 0 || pos > input.length() {
    return None
  }
  let ctx = self.new_ctx(input)
  let end = self.try_at(ctx, pos)
  if end >= 0 {
    Some(self.make_match(ctx, pos, end))
  } else {
    None
  }
}

///|
/// Finds the leftmost match starting at or after `start`.
pub fn Regex::exec(self : Regex, input : String, start~ : Int32 = 0) -> Match? {
  if self.sticky {
    return self.match_at(input, start)
  }
  let ctx = self.new_ctx(input)
  let len = input.length()
  let mut pos = if start < 0 { 0 } else { start }
  while pos <= len {
    let ok = match self.first {
      Some(f) => pos < len && f.accepts(ctx.unit(pos))
      None => true
    }
    if ok {
      let end = self.try_at(ctx, pos)
      if end >= 0 {
        return Some(self.make_match(ctx, pos, end))
      }
    }
    // advance by one code point in unicode mode
    if self.unicode && pos < len {
      let (_, w) = ctx.char_at(pos)
      pos += w
    } else {
      pos += 1
    }
  }
  None
}

///|
pub fn Regex::is_match(self : Regex, input : String) -> Bool {
  self.exec(input) is Some(_)
}

///|
/// All non-overlapping matches (like `String.prototype.matchAll`).
pub fn Regex::find_all(self : Regex, input : String) -> Array[Match] {
  let out = []
  let mut pos = 0
  while pos <= input.length() {
    match self.exec(input, start=pos) {
      Some(m) => {
        out.push(m)
        pos = if m.end == m.index { m.end + 1 } else { m.end }
      }
      None => break
    }
  }
  out
}

///|
/// `String.prototype.replace` with a callback; replaces every match when
/// `all` is true (a global regex), else only the first.
pub fn Regex::replace_by(
  self : Regex,
  input : String,
  f : (Match) -> String,
  all~ : Bool = true,
) -> String {
  let buf = StringBuilder()
  let mut last = 0
  let mut pos = 0
  while pos <= input.length() {
    match self.exec(input, start=pos) {
      Some(m) => {
        buf.write_string(input.unsafe_substring(start=last, end=m.index))
        buf.write_string(f(m))
        last = m.end
        if !all {
          break
        }
        pos = if m.end == m.index { m.end + 1 } else { m.end }
      }
      None => break
    }
  }
  buf.write_string(input.unsafe_substring(start=last, end=input.length()))
  buf.to_string()
}

///|
/// `String.prototype.split` with this regex as the separator. Captured
/// groups are included; unmatched groups are None.
pub fn Regex::split(self : Regex, input : String) -> Array[String?] {
  let size = input.length()
  if size == 0 {
    return if self.match_at(input, 0) is Some(_) { [] } else { [Some(input)] }
  }
  let out : Array[String?] = []
  let mut p = 0
  let mut q = p
  while q < size {
    match self.match_at(input, q) {
      None => q += 1
      Some(m) => {
        let e = m.end
        if e == p || e > size {
          q += 1
        } else {
          out.push(Some(input.unsafe_substring(start=p, end=q)))
          for i in 1..<m.length() {
            out.push(m.group(i))
          }
          p = e
          q = p
        }
      }
    }
  }
  out.push(Some(input.unsafe_substring(start=p, end=size)))
  out
}

///|
pub impl Show for RegexError with fn output(self, logger) {
  match self {
    RegexError(msg) => logger.write_string(msg)
  }
}
