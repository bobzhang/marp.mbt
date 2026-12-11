// Port of markdown/directives/directives.js and directives/yaml.js.

///|
pub type Directives = Map[String, Json]

///|
pub let global_directive_names : Array[String] = [
  "headingDivider", "style", "theme", "lang",
]

///|
pub let local_directive_names : Array[String] = [
  "backgroundColor", "backgroundImage", "backgroundPosition", "backgroundRepeat",
  "backgroundSize", "class", "color", "footer", "header", "paginate",
]

///|
pub fn builtin_directive_names() -> Array[String] {
  global_directive_names + local_directive_names
}

///|
fn one(k : String, v : Json) -> Directives {
  let m = Map([])
  m[k] = v
  m
}

///|
/// JS `Number.parseInt(String(v), 10)` (NaN as `None`).
fn js_parse_int(v : Json) -> Int32? {
  let s = match v {
    Number(n, ..) => return Some(n.to_int())
    v => js_string(v)
  }
  let s = s.trim().to_owned()
  let mut i = 0
  let mut neg = false
  if s.has_prefix("-") || s.has_prefix("+") {
    neg = s.has_prefix("-")
    i = 1
  }
  let mut n = 0
  let start = i
  while i < s.length() &&
        s.code_unit_at(i).to_int().unsafe_to_char().is_ascii_digit() {
    n = n * 10 + (s.code_unit_at(i).to_int() - 0x30)
    i += 1
  }
  if i == start {
    None
  } else if neg {
    Some(-n)
  } else {
    Some(n)
  }
}

///|
/// A built-in global directive. `has_theme` checks the theme set.
pub fn apply_builtin_global(
  key : String,
  v : Json,
  has_theme : (String) -> Bool,
) -> Directives? {
  match key {
    "headingDivider" => {
      let headings = [1, 2, 3, 4, 5, 6]
      match v {
        Array(arr) => {
          let converted = arr.filter_map(js_parse_int)
          Some(
            one(
              "headingDivider",
              Json::array(
                headings
                .filter(fn(h) { converted.contains(h) })
                .map(fn(h) { Json::number(h.to_double()) }),
              ),
            ),
          )
        }
        String("false") => Some(one("headingDivider", Json::boolean(false)))
        v =>
          match js_parse_int(v) {
            Some(n) if headings.contains(n) =>
              Some(one("headingDivider", Json::number(n.to_double())))
            _ => Some(empty_directives())
          }
      }
    }
    "style" => Some(one("style", v))
    "theme" =>
      Some(
        match v {
          String(s) if has_theme(s) => one("theme", v)
          _ => empty_directives()
        },
      )
    "lang" => Some(one("lang", v))
    _ => None
  }
}

///|
pub fn apply_builtin_local(key : String, v : Json) -> Directives? {
  match key {
    "backgroundColor"
    | "backgroundImage"
    | "backgroundPosition"
    | "backgroundRepeat"
    | "backgroundSize"
    | "color" => Some(one(key, v))
    "class" =>
      Some(
        one(
          "class",
          match v {
            Array(a) => Json::string(a.map(js_string).join(" "))
            v => v
          },
        ),
      )
    "footer" | "header" =>
      Some(
        match v {
          String(_) => one(key, v)
          _ => empty_directives()
        },
      )
    "paginate" => {
      let normalized = match v {
        String(s) => s.to_lower()
        _ => ""
      }
      if normalized == "hold" || normalized == "skip" {
        Some(one("paginate", Json::string(normalized)))
      } else {
        Some(one("paginate", Json::boolean(normalized == "true")))
      }
    }
    _ => None
  }
}

///|
fn escape_regexp_key(k : String) -> String {
  let b = StringBuilder()
  for c in k {
    if ".*+?^=!:${}()|[]\\/".contains_char(c) {
      b.write_char('\\')
    }
    b.write_char(c)
  }
  b.to_string()
}

///|
/// `convertLoose`: quote plain directive values that YAML would misread.
pub fn convert_loose(text : String, keys : Array[String]) -> String {
  let patterns : Array[String] = []
  for k in keys {
    let n = "_?" + escape_regexp_key(k)
    for p in [n, "\"" + n + "\"", "'" + n + "'"] {
      if !patterns.contains(p) {
        patterns.push(p)
      }
    }
  }
  let matcher = "^((?:" + patterns.join("|") + ")\\s*:)(.+)$"
  let special = "[\"'{|>~&*"
  let b = StringBuilder()
  let lines = re_split_keep("\\r?\\n", text)
  for i, line in lines {
    if i % 2 == 1 {
      continue
    }
    let converted = match re_match(matcher, line) {
      Some(m) => {
        let prop = m[1].unwrap()
        let value = m[2].unwrap()
        let trimmed = value.trim().to_owned()
        if trimmed.length() == 0 ||
          special.contains_char(
            trimmed.code_unit_at(0).to_int().unsafe_to_char(),
          ) {
          line
        } else {
          let spaces = value.length() - value.trim_start().length()
          prop +
          value[:spaces].to_owned() +
          "\"" +
          trimmed.replace_all(old="\"", new="\\\"") +
          "\""
        }
      }
      None => line
    }
    b.write_string(converted)
    b.write_char('\n')
  }
  b.to_string().trim().to_owned()
}

///|
/// directives/yaml.js: returns `None` for invalid YAML or non-object data.
pub fn parse_yaml_directives(
  text : String,
  loose : Array[String]?,
) -> Directives? {
  let src = match loose {
    Some(keys) => convert_loose(text, builtin_directive_names() + keys)
    None => text
  }
  let parsed = @yaml.load_failsafe(src) catch { _ => return None }
  match parsed {
    Object(o) => Some(o)
    Array(_) => Some(empty_directives())
    _ => None
  }
}

///|
fn empty_directives() -> Directives {
  Map([])
}
