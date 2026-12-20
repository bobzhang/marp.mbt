// Port of helpers/inline_style.js.

///|
pub struct InlineStyle {
  decls : Map[String, String]
}

///|
pub fn InlineStyle::InlineStyle(init? : String) -> InlineStyle {
  let decls = Map([])
  if init is Some(s) {
    let root = @css.parse(s) catch { _ => @css.Node::root() }
    root.each(fn(node) {
      if node.kind is Decl {
        decls[node.prop] = node.value
      }
    })
  }
  { decls, }
}

///|
pub fn InlineStyle::from_pairs(pairs : Array[(String, String)]) -> InlineStyle {
  let decls = Map([])
  for p in pairs {
    decls[p.0] = p.1
  }
  { decls, }
}

///|
pub fn InlineStyle::set(
  self : InlineStyle,
  prop : String,
  value : String,
) -> InlineStyle {
  self.decls[prop] = value
  self
}

///|
pub fn InlineStyle::delete(self : InlineStyle, prop : String) -> InlineStyle {
  self.decls.remove(prop)
  self
}

///|
pub fn InlineStyle::to_string(self : InlineStyle) -> String {
  let b = StringBuilder()
  for prop, value in self.decls {
    let parsed = @css.parse("\{prop}:\{value}") catch { _ => continue }
    let remove = []
    parsed.each(fn(node) {
      if !(node.kind is Decl) || node.prop != prop {
        remove.push(node)
      }
    })
    for n in remove {
      n.remove()
    }
    b.write_string(parsed.to_string())
    b.write_char(';')
  }
  b.to_string()
}

///|
pub impl Show for InlineStyle with fn output(self, logger) {
  logger.write_string(self.to_string())
}
