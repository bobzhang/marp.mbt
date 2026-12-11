///|
/// Port of element.js: a tag with attributes, used for containers.
pub(all) struct Element {
  tag : String
  attrs : Array[(String, String)]
}

///|
pub fn Element::get(self : Element, name : String) -> String? {
  for a in self.attrs {
    if a.0 == name {
      return Some(a.1)
    }
  }
  None
}

///|
pub let marpit_container : Element = {
  tag: "div",
  attrs: [("class", "marpit")],
}

///|
/// `buildSelector` from postcss/pseudo_selector/replace.js.
pub fn build_selector(elms : Array[Element]) -> String {
  elms
  .map(fn(e) {
    let parts = [e.tag]
    for c in e.get("class").unwrap_or("").split(" ") {
      let c = c.to_owned()
      if c != "" && !parts[1:].contains(c) {
        parts.push(c)
      }
    }
    let mut element = parts.map(@css.cssesc_identifier).join(".")
    if e.get("id") is Some(id) {
      element = element + "#" + @css.cssesc_identifier(id)
    }
    element
  })
  .join(" > ")
}
