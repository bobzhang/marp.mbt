// Port of marp-core src/math/math.ts (the `math` plugin).

///|
#derive(Eq)
pub(all) enum MathLibrary {
  MathJax
  KaTeX
}

///|
/// marp-core `MathOptions`: `false` disables math; otherwise the preferred
/// library and KaTeX's font path (`katexFontPath`, `Some(None)` = `false`).
pub(all) struct MathOptions {
  enabled : Bool
  lib : MathLibrary?
  katex_font_path : String??
  katex_macros : Map[String, String]
}

///|
pub fn MathOptions::default() -> MathOptions {
  { enabled: true, lib: None, katex_font_path: None, katex_macros: Map([]), }
}

///|
/// Per-render state (`MathContext`).
priv struct MathState {
  mut enabled : Bool
  mut lib : MathLibrary
  mut macros : Map[String, String]
}

///|
fn has_math_tokens(tokens : Array[@md.Token]) -> Bool {
  for t in tokens {
    if t.type_ == "marp_math_block" || t.type_ == "marp_math_inline" {
      return true
    }
    if t.children is Some(c) && has_math_tokens(c) {
      return true
    }
  }
  false
}

///|
fn apply_math_plugin(marp : Marp) -> MathState? {
  let opts = marp.options.math
  if !opts.enabled {
    return None
  }
  let marpit = marp.marpit
  let default_lib = opts.lib.unwrap_or(MathJax)
  let st : MathState = { enabled: false, lib: default_lib, macros: Map([]), }
  marpit.math = true
  marpit.custom_global["math"] = fn(v) {
    match v {
      String("katex" | "mathjax") => Map([("math", v)])
      _ => Map([])
    }
  }
  marpit.rule_after("marpit_directives_global_parse", "marp_math_directive", fn(
    m,
    state,
  ) {
    if state.inline_mode {
      return
    }
    st.macros = opts.katex_macros.copy()
    st.enabled = has_math_tokens(state.tokens)
    st.lib = default_lib
    if !st.enabled {
      return
    }
    st.lib = match m.last_global_directives.get("math") {
      Some(String("katex")) => KaTeX
      Some(String("mathjax")) => MathJax
      _ => default_lib
    }
  })
  marpit.renderer.rules["marp_math_inline"] = fn(tokens, idx, _) {
    let content = tokens[idx].content
    match st.lib {
      KaTeX => @math.katex_render(content, display=false, macros=st.macros)
      MathJax => @math.mathjax_render(content, display=false).unwrap_or(content)
    }
  }
  marpit.renderer.rules["marp_math_block"] = fn(tokens, idx, _) {
    let content = tokens[idx].content
    match st.lib {
      KaTeX => {
        let mut rendered = @math.katex_render(
          content,
          display=true,
          macros=st.macros,
        )
        if marp.options.marpit.inline_svg.enabled &&
          marp.is_enabled_auto_scaling("math") &&
          rendered.has_prefix("<span") {
          rendered = "<span is=\"marp-span\" data-auto-scaling=\"downscale-only\"" +
            rendered.unsafe_substring(start=5, end=rendered.length())
        }
        "<p>" + rendered + "</p>"
      }
      MathJax =>
        "<p>" +
        @math.mathjax_render(content, display=true).unwrap_or(content) +
        "</p>"
    }
  }
  Some(st)
}

///|
/// marp-core `math.css(marpit)`: the stylesheet of the library in use, when
/// the last render used math.
fn math_css(st : MathState?, opts : MathOptions) -> String? {
  guard st is Some(st) && st.enabled else { return None }
  match st.lib {
    MathJax => Some(@math.mathjax_css)
    KaTeX =>
      match opts.katex_font_path {
        Some(None) => Some(@math.katex_css_relative())
        Some(Some(path)) => Some(@math.katex_css(font_path=path))
        None => Some(@math.katex_css())
      }
  }
}
