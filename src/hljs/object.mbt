// highlight.js language definitions are dynamic JS objects that the mode
// compiler mutates and clones. They are modelled here as mutable ordered
// maps so the compiler can be ported line by line.

///|
priv enum Val {
  Null
  Bool(Bool)
  Num(Double)
  Str(String)
  Arr(Array[Val])
  Ref(Obj)
  Re(String)
  Fn(String)
  // values created by the compiler
  Regex(@jsregex.Regex)
  Keywords(Map[String, (String, Double)])
  Matcher(ResumableMultiRegex)
}

///|
priv struct Obj {
  fields : Map[String, Val]
  frozen : Bool
}

///|
fn Obj::new(frozen~ : Bool = false) -> Obj {
  { fields: Map([]), frozen, }
}

///|
fn Obj::get(self : Obj, key : String) -> Val {
  self.fields.get(key).unwrap_or(Null)
}

///|
/// Assignment; silently ignored on frozen objects (sloppy-mode JS).
fn Obj::set(self : Obj, key : String, v : Val) -> Unit {
  if !self.frozen {
    self.fields[key] = v
  }
}

///|
fn Obj::delete(self : Obj, key : String) -> Unit {
  if !self.frozen {
    self.fields.remove(key)
  }
}

///|
/// highlight.js `inherit`: a shallow, unfrozen copy with overrides.
fn inherit_obj(original : Obj, overrides : Array[Obj]) -> Obj {
  let r = Obj::new()
  for k, v in original.fields {
    r.fields[k] = v
  }
  for o in overrides {
    for k, v in o.fields {
      r.fields[k] = v
    }
  }
  r
}

///|
fn truthy(v : Val) -> Bool {
  match v {
    Null => false
    Bool(b) => b
    Num(n) => n != 0.0 && !n.is_nan()
    Str(s) => s != ""
    _ => true
  }
}

///|
fn Obj::truthy(self : Obj, key : String) -> Bool {
  truthy(self.get(key))
}

///|
fn Obj::str(self : Obj, key : String) -> String? {
  match self.get(key) {
    Str(s) => Some(s)
    _ => None
  }
}

///|
fn Obj::obj(self : Obj, key : String) -> Obj? {
  match self.get(key) {
    Ref(o) => Some(o)
    _ => None
  }
}

///|
/// highlight.js `source(re)`.
fn source(v : Val) -> String? {
  match v {
    Str(s) => Some(s)
    Re(s) => Some(s)
    Regex(r) => Some(r.source)
    _ => None
  }
}

///|
/// JS `String(value)` for the values that reach string contexts.
fn js_string(v : Val) -> String {
  match v {
    Null => "undefined"
    Bool(b) => if b { "true" } else { "false" }
    Num(n) =>
      if n == n.floor() && n.abs() < 1.0e15 {
        n.to_int64().to_string()
      } else {
        n.to_string()
      }
    Str(s) => s
    Re(s) => "/" + s + "/"
    _ => "[object Object]"
  }
}

// --- decoding the generated JSON graphs ----------------------------------

///|
fn decode_value(j : Json, nodes : Array[Obj]) -> Val {
  match j {
    Null => Null
    True => Bool(true)
    False => Bool(false)
    Number(n, ..) => Num(n)
    String(s) => Str(s)
    Array(xs) => Arr(xs.map(x => decode_value(x, nodes)))
    Object(m) =>
      match m.get("$r") {
        Some(Number(n, ..)) => Ref(nodes[n.to_int()])
        _ =>
          match m.get("$re") {
            Some(Array([String(src), _])) => Re(src)
            _ =>
              match m.get("$fn") {
                Some(String(id)) => Fn(id)
                _ => Null
              }
          }
      }
  }
}

///|
fn decode_language(src : String) -> Obj {
  let json = @json.parse(src) catch { e => abort("hljs data: \{e}") }
  guard json is Array(items) else { abort("hljs data: not an array") }
  let nodes = items.map(item => {
    let frozen = item is Object(m) && m.get("$frozen") is Some(True)
    Obj::new(frozen~)
  })
  for i, item in items {
    guard item is Object(m) else { continue }
    for k, v in m {
      if k != "$frozen" {
        nodes[i].fields[k] = decode_value(v, nodes)
      }
    }
  }
  nodes[0]
}
