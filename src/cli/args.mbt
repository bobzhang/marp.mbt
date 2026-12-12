// Command line parsing compatible with marp-cli's yargs definition.

///|
priv enum OptKind {
  Flag
  Str
  Arr
  Num
}

///|
priv struct OptDef {
  name : String
  aliases : Array[String]
  kind : OptKind
  describe : String
  group : String
}

///|
let option_defs : Array[OptDef] = [
  {
    name: "version",
    aliases: ["v"],
    kind: Flag,
    describe: "Show versions",
    group: "Basic",
  },
  {
    name: "help",
    aliases: ["h"],
    kind: Flag,
    describe: "Show help",
    group: "Basic",
  },
  {
    name: "output",
    aliases: ["o"],
    kind: Str,
    describe: "Output file path (or directory when input-dir is passed)",
    group: "Basic",
  },
  {
    name: "input-dir",
    aliases: ["I"],
    kind: Str,
    describe: "The base directory to find markdown and theme CSS",
    group: "Basic",
  },
  {
    name: "config-file",
    aliases: ["config", "c"],
    kind: Str,
    describe: "Specify path to a configuration file",
    group: "Basic",
  },
  {
    name: "no-config-file",
    aliases: ["no-config"],
    kind: Flag,
    describe: "Prevent looking up for a configuration file",
    group: "Basic",
  },
  {
    name: "stdin",
    aliases: [],
    kind: Flag,
    describe: "Read Markdown from stdin",
    group: "Basic",
  },
  {
    name: "parallel",
    aliases: ["P"],
    kind: Num,
    describe: "Number of max parallel processes for multiple conversions",
    group: "Basic",
  },
  {
    name: "watch",
    aliases: ["w"],
    kind: Flag,
    describe: "Watch input markdowns for changes",
    group: "Basic",
  },
  {
    name: "server",
    aliases: ["s"],
    kind: Flag,
    describe: "Enable server mode",
    group: "Basic",
  },
  {
    name: "preview",
    aliases: ["p"],
    kind: Flag,
    describe: "Open preview window",
    group: "Basic",
  },
  {
    name: "pdf",
    aliases: [],
    kind: Flag,
    describe: "Convert slide deck into PDF",
    group: "Converter",
  },
  {
    name: "pptx",
    aliases: [],
    kind: Flag,
    describe: "Convert slide deck into PowerPoint document",
    group: "Converter",
  },
  {
    name: "pptx-editable",
    aliases: [],
    kind: Flag,
    describe: "[EXPERIMENTAL] Generate editable PPTX when converting to PPTX (not supported by marp.mbt)",
    group: "Converter",
  },
  {
    name: "notes",
    aliases: [],
    kind: Flag,
    describe: "Convert slide deck notes into a text file",
    group: "Converter",
  },
  {
    name: "image",
    aliases: [],
    kind: Str,
    describe: "Convert the first slide page into an image file [choices: \"png\", \"jpeg\"]",
    group: "Converter",
  },
  {
    name: "images",
    aliases: [],
    kind: Str,
    describe: "Convert slide deck into multiple image files [choices: \"png\", \"jpeg\"]",
    group: "Converter",
  },
  {
    name: "image-scale",
    aliases: [],
    kind: Num,
    describe: "The scale factor for rendered images [default: 1 (or 2 for PPTX)]",
    group: "Converter",
  },
  {
    name: "jpeg-quality",
    aliases: [],
    kind: Num,
    describe: "Set JPEG image quality [default: 85]",
    group: "Converter",
  },
  {
    name: "allow-local-files",
    aliases: [],
    kind: Flag,
    describe: "Allow to access local files from Markdown while converting PDF, PPTX, or image (NOT SECURE)",
    group: "Converter",
  },
  {
    name: "template",
    aliases: [],
    kind: Str,
    describe: "Choose template [choices: \"bare\", \"bespoke\"] [default: \"bespoke\"]",
    group: "Template",
  },
  {
    name: "bespoke.osc",
    aliases: [],
    kind: Flag,
    describe: "[Bespoke] Use on-screen controller [default: true]",
    group: "Template",
  },
  {
    name: "bespoke.progress",
    aliases: [],
    kind: Flag,
    describe: "[Bespoke] Use progress bar [default: false]",
    group: "Template",
  },
  {
    name: "bespoke.transition",
    aliases: [],
    kind: Flag,
    describe: "[Bespoke] Use transitions (Only in browsers supported View Transition API) [default: true]",
    group: "Template",
  },
  {
    name: "browser",
    aliases: [],
    kind: Str,
    describe: "The kind of browser to use for PDF, PPTX, and image conversion [choices: \"auto\", \"chrome\", \"edge\"] [default: \"auto\"]",
    group: "Browser",
  },
  {
    name: "browser-path",
    aliases: [],
    kind: Str,
    describe: "Path to the browser executable (Find automatically if not set)",
    group: "Browser",
  },
  {
    name: "browser-protocol",
    aliases: [],
    kind: Str,
    describe: "Preferred protocol to use for browser connection [choices: \"cdp\"] [default: \"cdp\"]",
    group: "Browser",
  },
  {
    name: "browser-timeout",
    aliases: [],
    kind: Num,
    describe: "Timeout for each browser operation in seconds (0 to disable) [default: 30]",
    group: "Browser",
  },
  {
    name: "pdf-notes",
    aliases: [],
    kind: Flag,
    describe: "Add presenter notes to PDF as annotations",
    group: "PDF",
  },
  {
    name: "pdf-outlines",
    aliases: [],
    kind: Flag,
    describe: "Add outlines (bookmarks) to PDF",
    group: "PDF",
  },
  {
    name: "pdf-outlines.pages",
    aliases: [],
    kind: Flag,
    describe: "Make outlines from slide pages [default: true]",
    group: "PDF",
  },
  {
    name: "pdf-outlines.headings",
    aliases: [],
    kind: Flag,
    describe: "Make outlines from Markdown headings [default: true]",
    group: "PDF",
  },
  {
    name: "title",
    aliases: [],
    kind: Str,
    describe: "Define title of the slide deck",
    group: "Metadata",
  },
  {
    name: "description",
    aliases: [],
    kind: Str,
    describe: "Define description of the slide deck",
    group: "Metadata",
  },
  {
    name: "author",
    aliases: [],
    kind: Str,
    describe: "Define author of the slide deck",
    group: "Metadata",
  },
  {
    name: "keywords",
    aliases: [],
    kind: Str,
    describe: "Define comma-separated keywords for the slide deck",
    group: "Metadata",
  },
  {
    name: "url",
    aliases: [],
    kind: Str,
    describe: "Define canonical URL",
    group: "Metadata",
  },
  {
    name: "og-image",
    aliases: [],
    kind: Str,
    describe: "Define Open Graph image URL",
    group: "Metadata",
  },
  {
    name: "html",
    aliases: [],
    kind: Flag,
    describe: "Enable or disable HTML tags",
    group: "Marp / Marpit",
  },
  {
    name: "theme",
    aliases: [],
    kind: Str,
    describe: "Override theme by name or CSS file",
    group: "Marp / Marpit",
  },
  {
    name: "theme-set",
    aliases: [],
    kind: Arr,
    describe: "Path to additional theme CSS files",
    group: "Marp / Marpit",
  },
]

///|
pub suberror CliError {
  CliError(String, code~ : Int32)
}

///|
/// Parsed command line: option values by canonical name, and positionals.
pub(all) struct Args {
  values : Map[String, Json]
  files : Array[String]
}

///|
fn find_def(name : String) -> OptDef? {
  for d in option_defs {
    if d.name == name || d.aliases.contains(name) {
      return Some(d)
    }
  }
  None
}

///|
pub fn parse_args(argv : Array[String]) -> Args raise CliError {
  let values : Map[String, Json] = Map([])
  let files = []
  let mut i = 0
  let next_value = fn(j : Int32) -> String? {
    match argv.get(j) {
      Some(v) if !(v.has_prefix("-") && v.length() > 1) => Some(v)
      _ => None
    }
  }
  while i < argv.length() {
    let arg = argv[i]
    i += 1
    if arg == "--" {
      for j in i..<argv.length() {
        files.push(argv[j])
      }
      break
    }
    if !arg.has_prefix("-") || arg == "-" {
      files.push(arg)
      continue
    }
    let long = arg.has_prefix("--")
    let body = if long { arg[2:].to_owned() } else { arg[1:].to_owned() }
    let (key, inline) = match body.find("=") {
      Some(k) => (body[:k].to_owned(), Some(body[k + 1:].to_owned()))
      None => (body, None)
    }
    // Combined short flags (-wp)
    if !long && key.length() > 1 && inline is None {
      for c in key {
        match find_def(c.to_string()) {
          Some(d) if d.kind is Flag => values[d.name] = Json::boolean(true)
          Some(d) =>
            match next_value(i) {
              Some(v) => {
                values[d.name] = Json::string(v)
                i += 1
              }
              None => values[d.name] = Json::string("")
            }
          None => ()
        }
      }
      continue
    }
    let (def, negated) = match find_def(key) {
      Some(d) => (Some(d), false)
      None if key.has_prefix("no-") => (find_def(key[3:].to_owned()), true)
      None => (None, false)
    }
    guard def is Some(d) else { continue }
    if negated {
      values[d.name] = Json::boolean(false)
      continue
    }
    match d.kind {
      Flag =>
        match inline {
          Some(v) => values[d.name] = Json::boolean(v != "false")
          None =>
            match argv.get(i) {
              Some("true") => {
                values[d.name] = Json::boolean(true)
                i += 1
              }
              Some("false") => {
                values[d.name] = Json::boolean(false)
                i += 1
              }
              _ => values[d.name] = Json::boolean(true)
            }
        }
      Str | Num => {
        let v = match inline {
          Some(v) => v
          None =>
            // `output` has `nargs: 1` so that `--output -` works.
            if d.name == "output" && argv.get(i) is Some(v) {
              i += 1
              v
            } else {
              match next_value(i) {
                Some(v) => {
                  i += 1
                  v
                }
                None => ""
              }
            }
        }
        if d.kind is Num {
          let n = @string.parse_double(v) catch {
            _ => raise CliError("Invalid number for --\{d.name}: \{v}", code=1)
          }
          values[d.name] = Json::number(n)
        } else {
          values[d.name] = Json::string(v)
        }
      }
      Arr => {
        let arr = match values.get(d.name) {
          Some(Array(a)) => a
          _ => []
        }
        match inline {
          Some(v) => arr.push(Json::string(v))
          None =>
            while next_value(i) is Some(v) {
              arr.push(Json::string(v))
              i += 1
            }
        }
        values[d.name] = Json::array(arr)
      }
    }
  }
  { values, files, }
}

///|
pub fn Args::get_bool(self : Args, name : String) -> Bool? {
  match self.values.get(name) {
    Some(True) => Some(true)
    Some(False) => Some(false)
    _ => None
  }
}

///|
pub fn Args::get_string(self : Args, name : String) -> String? {
  match self.values.get(name) {
    Some(String(s)) => Some(s)
    _ => None
  }
}

///|
pub fn Args::get_strings(self : Args, name : String) -> Array[String]? {
  match self.values.get(name) {
    Some(Array(a)) =>
      Some(
        a.filter_map(fn(v) {
          match v {
            String(s) => Some(s)
            _ => None
          }
        }),
      )
    _ => None
  }
}

///|
pub fn help_text() -> String {
  let b = StringBuilder()
  b.write_string(
    "Usage:\n  marp [options] <files...>\n  marp [options] -I <dir>\n",
  )
  let groups = [
    "Basic", "Converter", "Template", "Browser", "PDF", "Metadata", "Marp / Marpit",
  ]
  for g in groups {
    b.write_string("\n\{g} Options:\n")
    for d in option_defs {
      if d.group != g {
        continue
      }
      let names = d.aliases.map(fn(a) {
        if a.length() == 1 {
          "-\{a}"
        } else {
          "--\{a}"
        }
      })
      names.push("--\{d.name}")
      let kind = match d.kind {
        Flag => "[boolean]"
        Str => "[string]"
        Arr => "[array]"
        Num => "[number]"
      }
      let head = names.join(", ")
      let pad = if head.length() < 26 {
        " ".repeat(26 - head.length())
      } else {
        "  "
      }
      b.write_string("  \{head}\{pad}\{d.describe} \{kind}\n")
    }
  }
  b.to_string()
}
