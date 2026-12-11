// YAML loading on top of `moonbit-community/yaml`, producing `Json` values
// shaped like js-yaml's output.
//
// - `load_failsafe` mirrors `load(text, { schema: FAILSAFE_SCHEMA })`, which
//   Marpit uses for front matter and directive comments: every scalar is a
//   string, and only an empty value is `null`.
// - `load` mirrors js-yaml's default (core) schema, used for config files.

///|

///|
priv struct FailsafeLoader {
  docs : Array[Json]
  stack : Array[(Json, Int32)]
  keys : Array[String?]
  anchors : Map[Int32, Json]
  mut error : @yml.YamlError?
}

///|
impl @yml.MarkedEventReceiver for FailsafeLoader with fn on_event(
  self,
  ev,
  mark,
) {
  if self.error is Some(_) {
    return
  }
  self.handle(ev, mark) catch {
    e => self.error = Some(e)
  }
}

///|
fn FailsafeLoader::handle(
  self : FailsafeLoader,
  ev : @yml.Event,
  mark : @yml.Marker,
) -> Unit raise @yml.YamlError {
  match ev {
    DocumentStart | StreamStart | StreamEnd => ()
    DocumentEnd =>
      match self.stack.pop() {
        Some((v, _)) => self.docs.push(v)
        None => self.docs.push(Json::null())
      }
    SequenceStart(id~, ..) => self.stack.push((Json::array([]), id))
    MappingStart(id~, ..) => {
      self.stack.push((Json::object(Map([])), id))
      self.keys.push(None)
    }
    SequenceEnd => {
      let node = self.stack.pop().unwrap()
      self.insert(node, mark)
    }
    MappingEnd => {
      self.keys.pop() |> ignore
      let node = self.stack.pop().unwrap()
      self.insert(node, mark)
    }
    Scalar(value~, style~, id~, ..) => {
      let v = if style is Plain && value == "" {
        Json::null()
      } else {
        Json::string(value)
      }
      self.insert((v, id), mark)
    }
    Alias(id~) => {
      let v = self.anchors.get(id).unwrap_or(Json::null())
      self.insert((v, 0), mark)
    }
  }
}

///|
fn FailsafeLoader::insert(
  self : FailsafeLoader,
  node : (Json, Int32),
  mark : @yml.Marker,
) -> Unit raise @yml.YamlError {
  if node.1 > 0 {
    self.anchors[node.1] = node.0
  }
  guard self.stack.last() is Some((parent, _)) else {
    self.stack.push(node)
    return
  }
  match parent {
    Array(arr) => arr.push(node.0)
    Object(obj) => {
      let last = self.keys.length() - 1
      match self.keys[last] {
        None => {
          // js-yaml stringifies non-string keys; a null key becomes "null".
          let key = match node.0 {
            String(s) => s
            Null => "null"
            other => other.stringify()
          }
          self.keys[last] = Some(key)
        }
        Some(key) => {
          self.keys[last] = None
          if obj.contains(key) {
            raise @yml.YamlError(mark~, info="duplicated mapping key")
          }
          obj[key] = node.0
        }
      }
    }
    _ => panic()
  }
}

///|
/// Load the first document of `text` with js-yaml's FAILSAFE schema.
/// An empty document yields `null`.
pub fn load_failsafe(text : String) -> Json raise @yml.YamlError {
  let loader : FailsafeLoader = {
    docs: [],
    stack: [],
    keys: [],
    anchors: {},
    error: None,
  }
  let parser = @yml.Parser(text, lenient_quoted_scalar_indentation=true)
  parser.load(loader, false)
  if loader.error is Some(e) {
    raise e
  }
  loader.docs.get(0).unwrap_or(Json::null())
}

///|
/// Load the first document of `text` with the core schema (js-yaml's
/// default). An empty document yields `null`.
pub fn load(text : String) -> Json raise @yml.YamlError {
  let docs = @yml.Yaml::load_from_string(
    text,
    lenient_quoted_scalar_indentation=true,
  )
  match docs.get(0) {
    None | Some(BadValue) => Json::null()
    Some(doc) => doc.to_json()
  }
}
