// The `marp` command (marp-cli.ts, config.ts, file.ts, theme.ts) for the
// HTML and notes outputs.

///|
pub let cli_version : String = "4.5.1"

///|
/// The version of marp.mbt itself.
pub let version : String = "0.1.0"

///|
let markdown_extensions : Array[String] = ["md", "mdown", "markdown", "markdn"]

///|
async fn write_stderr(s : String) -> Unit {
  @stdio.stderr.write(@utf8.encode(s)) catch {
    _ => ()
  }
}

///|
async fn write_stdout(s : String) -> Unit {
  @stdio.stdout.write(@utf8.encode(s)) catch {
    _ => ()
  }
}

///|
async fn flush_log() -> Unit {
  while log_buffer.length() > 0 {
    let line = log_buffer.remove(0)
    write_stderr(line + "\n")
  }
}

///|
async fn file_kind(path : String) -> @fs.FileKind? {
  Some(@fs.kind(path)) catch {
    _ => None
  }
}

///|
/// `os-locale` (environment variables only) with `@` replaced by `-`.
fn os_locale() -> String {
  let env = @env.get_env_var
  let locale = match env("LC_ALL") {
    Some(v) if v != "" => Some(v)
    _ =>
      match env("LC_MESSAGES") {
        Some(v) if v != "" => Some(v)
        _ =>
          match env("LANG") {
            Some(v) if v != "" => Some(v)
            _ =>
              match env("LANGUAGE") {
                Some(v) if v != "" => Some(v)
                _ => None
              }
          }
      }
  }
  let locale = match locale {
    Some(l) => {
      // string.replace(/[.:].*/, '')
      let mut end = l.length()
      for i in 0..<l.length() {
        let c = l.code_unit_at(i)
        if c == '.' || c == ':' {
          end = i
          break
        }
      }
      let l = l[:end].to_owned()
      if l == "" {
        "en-US"
      } else {
        l
      }
    }
    None => "en-US"
  }
  // normaliseLocale: replace the first `_`
  let locale = match locale.find("_") {
    Some(i) => locale[:i].to_owned() + "-" + locale[i + 1:].to_owned()
    None => locale
  }
  locale.replace_all(old="@", new="-")
}

///|
/// A configuration file and its directory.
priv struct Conf {
  json : Map[String, Json]
  dir : String
}

///|
fn Conf::str(self : Conf, key : String) -> String? {
  match self.json.get(key) {
    Some(String(s)) => Some(s)
    _ => None
  }
}

///|
fn Conf::bool(self : Conf, key : String) -> Bool? {
  match self.json.get(key) {
    Some(True) => Some(true)
    Some(False) => Some(false)
    _ => None
  }
}

///|
fn Conf::path(self : Conf, key : String) -> String? {
  match self.str(key) {
    Some(p) => Some(path_resolve(self.dir, p))
    None => None
  }
}

///|
let config_search_places : Array[String] = [
  "package.json", ".marprc", ".marprc.json", ".marprc.yaml", ".marprc.yml", ".marprc.js",
  ".marprc.ts", ".marprc.mjs", ".marprc.cjs", ".config/marprc", ".config/marprc.json",
  ".config/marprc.yaml", ".config/marprc.yml", ".config/marprc.js", ".config/marprc.ts",
  ".config/marprc.mjs", ".config/marprc.cjs", "marp.config.js", "marp.config.ts",
  "marp.config.mjs", "marp.config.cjs",
]

///|
fn parse_conf_text(path : String, text : String) -> Json raise CliError {
  let ext = path_extname(path)
  if ext is (".js" | ".ts" | ".mjs" | ".cjs") {
    raise CliError(
      "Could not find or parse configuration file. (JavaScript configuration files are not supported by marp.mbt) [\{path}]",
      code=1,
    )
  }
  if ext == ".json" || path_basename(path) == "package.json" {
    @json.parse(text) catch {
      e =>
        raise CliError(
          "Could not find or parse configuration file. (\{e}) [\{path}]",
          code=1,
        )
    }
  } else {
    @yaml.load(text) catch {
      _ =>
        raise CliError(
          "Could not find or parse configuration file. (YAMLException) [\{path}]",
          code=1,
        )
    }
  }
}

///|
async fn load_conf(cwd : String, args : Args) -> Conf? {
  if args.get_bool("no-config-file") == Some(true) ||
    args.get_bool("config-file") == Some(false) {
    return None
  }
  let candidates = match args.get_string("config-file") {
    Some(p) => [path_resolve(cwd, p)]
    None => config_search_places.map(fn(p) { path_join(cwd, p) })
  }
  let explicit = args.get_string("config-file") is Some(_)
  for path in candidates {
    guard file_kind(path) is Some(Regular) else {
      if explicit {
        raise CliError(
          "Could not find or parse configuration file. [\{args.get_string("config-file").unwrap()}]",
          code=1,
        )
      }
      continue
    }
    let text = @fs.read_text(path) catch {
      e =>
        raise CliError(
          "Could not find or parse configuration file. (\{e}) [\{path}]",
          code=1,
        )
    }
    let json = parse_conf_text(path, text)
    let json = if path_basename(path) == "package.json" {
      match json {
        Object(o) =>
          match o.get("marp") {
            Some(m) => m
            None => continue
          }
        _ => continue
      }
    } else {
      json
    }
    match json {
      Object(o) => return Some({ json: o, dir: path_dirname(path), })
      Null => return None
      _ =>
        raise CliError(
          "Could not find or parse configuration file. [\{path}]",
          code=1,
        )
    }
  }
  None
}

///|
fn html_option_from_json(v : Json) -> @core.HTMLOption? {
  match v {
    True => Some(HTMLEnabled)
    False => Some(HTMLDisabled)
    Object(tags) => {
      let list : @core.HTMLAllowList = Map([])
      for tag, attrs in tags {
        match attrs {
          Array(a) =>
            list[tag] = a.filter_map(fn(x) {
              match x {
                String(s) => Some((s, @core.AttrRule::Allow))
                _ => None
              }
            })
          Object(o) => {
            let rules = []
            for attr, allowed in o {
              rules.push(
                (
                  attr,
                  if allowed is False {
                    @core.AttrRule::Deny
                  } else {
                    @core.AttrRule::Allow
                  },
                ),
              )
            }
            list[tag] = rules
          }
          _ => ()
        }
      }
      Some(HTMLAllow(list))
    }
    _ => None
  }
}

///|
/// Marp Core constructor options from the config's `options`.
fn marp_options_from_json(v : Json?) -> @core.MarpOptions {
  let base = @core.MarpOptions::default()
  guard v is Some(Object(o)) else { return base }
  let mut opts = base
  let mut marpit = base.marpit
  if o.get("inlineSVG") is Some(s) {
    marpit = {
      ..marpit,
      inline_svg: match s {
        False => { ..marpit.inline_svg, enabled: false, }
        Object(io) =>
          {
            enabled: io.get("enabled") != Some(Json::boolean(false)),
            backdrop_selector: io.get("backdropSelector") !=
            Some(Json::boolean(false)),
          }
        _ => { ..marpit.inline_svg, enabled: true, }
      },
    }
  }
  if o.get("looseYAML") is Some(b) {
    marpit = { ..marpit, loose_yaml: b is True, }
  }
  if o.get("cssContainerQuery") is Some(False) {
    marpit = { ..marpit, css_container_query: Off, }
  }
  if o.get("headingDivider") is Some(h) {
    marpit = { ..marpit, heading_divider: h, }
  }
  if o.get("printable") is Some(b) {
    marpit = { ..marpit, printable: b is True, }
  }
  if o.get("lang") is Some(String(l)) {
    marpit = { ..marpit, lang: Some(l), }
  }
  opts = { ..opts, marpit, }
  if o.get("minifyCSS") is Some(b) {
    opts = { ..opts, minify_css: b is True, }
  }
  if o.get("slug") is Some(b) {
    opts = { ..opts, slug: !(b is False), }
  }
  match o.get("script") {
    Some(False) => opts = { ..opts, script: ScriptDisabled, }
    Some(Object(so)) => {
      let nonce = match so.get("nonce") {
        Some(String(n)) => Some(n)
        _ => None
      }
      opts = {
        ..opts,
        script: if so.get("source") == Some(Json::string("cdn")) {
          ScriptCdn(nonce~)
        } else {
          ScriptInline(nonce~)
        },
      }
    }
    _ => ()
  }
  if o.get("html") is Some(h) && html_option_from_json(h) is Some(html) {
    opts = { ..opts, html, }
  }
  if o.get("markdown") is Some(Object(md)) && md.get("breaks") is Some(b) {
    opts = { ..opts, breaks: b is True, }
  }
  opts
}

///|
/// An input file.
priv struct InputFile {
  /// Absolute path, or `None` for stdin.
  path : String?
  input_dir : String?
}

///|
async fn walk_files(dir : String, out : Array[String]) -> Unit {
  let names = @fs.readdir(dir, sort=true) catch { _ => return }
  for name in names {
    if name.has_prefix(".") || name == "node_modules" {
      continue
    }
    let p = path_join(dir, name)
    match file_kind(p) {
      Some(Directory) => walk_files(p, out)
      Some(Regular) => out.push(p)
      _ => ()
    }
  }
}

///|
fn has_extension(path : String, exts : Array[String]) -> Bool {
  let ext = path_extname(path).to_lower()
  ext.length() > 1 && exts.contains(ext[1:].to_owned())
}

///|
/// `File.findPath`: explicit files, files in directories that match the
/// extensions, and glob patterns.
async fn find_paths(
  cwd : String,
  paths : Array[String],
  exts : Array[String],
) -> Array[String] {
  let found : Array[String] = []
  let add = fn(p : String) { if !found.contains(p) { found.push(p) } }
  for p in paths {
    let abs = path_resolve(cwd, p)
    match file_kind(abs) {
      Some(Regular) => {
        add(abs)
        continue
      }
      Some(Directory) => {
        let files = []
        walk_files(abs, files)
        for f in files {
          if has_extension(f, exts) {
            add(f)
          }
        }
        continue
      }
      _ => ()
    }
    if !is_dynamic_pattern(p) {
      continue
    }
    // Glob: walk from the longest static prefix.
    let segs = abs.split("/").map(fn(s) { s.to_owned() }).collect()
    let mut k = 0
    while k < segs.length() && !is_dynamic_pattern(segs[k]) {
      k += 1
    }
    let base = path_normalize("/" + segs[:k].join("/"))
    let pattern = segs[k:].join("/")
    let files = []
    walk_files(base, files)
    for f in files {
      if glob_match(pattern, path_relative(base, f)) {
        add(f)
      }
    }
  }
  found
}

///|
fn convert_name(path : String, extension : String?) -> String {
  match extension {
    Some(ext) => {
      let base = path_basename(path)
      let e = path_extname(base)
      let stem = base[:base.length() - e.length()].to_owned()
      let dir = path_dirname(path)
      if dir == "." && !path.has_prefix("./") {
        "\{stem}.\{ext}"
      } else {
        path_join(dir, "\{stem}.\{ext}")
      }
    }
    None => path
  }
}

///|
priv enum OutputTarget {
  ToFile(String)
  ToStdout
}

///|
/// `File#convert`.
fn output_for(
  cwd : String,
  file : InputFile,
  output : String?,
  extension : String,
) -> OutputTarget {
  match (output, file.path) {
    (Some("-"), _) | (None, None) => ToStdout
    (None, Some(p)) => ToFile(convert_name(p, Some(extension)))
    (Some(out), Some(p)) =>
      match file.input_dir {
        Some(dir) =>
          ToFile(
            convert_name(
              path_join(path_resolve(cwd, out), path_relative(dir, p)),
              Some(extension),
            ),
          )
        None => ToFile(path_resolve(cwd, out))
      }
    (Some(out), None) => ToFile(path_resolve(cwd, out))
  }
}

///|
/// A unique name like `Math.random().toString(36).slice(2)` × 4.
fn gen_uniq_name() -> String {
  let chars = "0123456789abcdefghijklmnopqrstuvwxyz"
  let bytes = match @env.rand(32) {
    Some(b) => b
    None => {
      let now = @env.now()
      Bytes::makei(32, fn(i) {
        ((now >> (i % 8 * 8)) + i.to_uint64() * 31).to_byte()
      })
    }
  }
  let b = StringBuilder()
  for i in 0..<bytes.length() {
    b.write_char(
      chars.code_unit_at(bytes[i].to_int() % 36).to_int().unsafe_to_char(),
    )
  }
  b.to_string()
}

///|
fn display_path(cwd : String, p : String) -> String {
  if path_is_absolute(p) {
    path_relative(cwd, p)
  } else {
    p
  }
}

///|
/// Runs the `marp` command. Returns the exit code.
pub async fn run(argv : Array[String]) -> Int32 {
  let code = run_inner(argv) catch {
    CliError(msg, code~) => {
      error(msg)
      code
    }
    e => {
      error("\{e}")
      1
    }
  }
  flush_log()
  code
}

///|
async fn run_inner(argv : Array[String]) -> Int32 {
  let args = parse_args(argv)
  if args.get_bool("help") == Some(true) {
    write_stdout(help_text())
    return 0
  }
  let cwd = @env.current_dir().unwrap_or("/")
  let conf = load_conf(cwd, args)
  let conf : Conf = match conf {
    Some(c) => c
    None => { json: Map([]), dir: cwd, }
  }
  if args.get_bool("version") == Some(true) {
    write_stdout(
      "marp.mbt v\{version} (port of @marp-team/marp-cli v\{cli_version} w/ @marp-team/marp-core v\{@core.version})\n",
    )
    return 0
  }
  // Unsupported features
  let unsupported = fn(name : String) {
    args.get_bool(name) == Some(true) || conf.bool(name) == Some(true)
  }
  for name in ["pdf", "pptx", "watch", "server", "preview"] {
    if unsupported(name) {
      raise CliError(
        "--\{name} is not supported yet by marp.mbt (HTML and notes outputs only).",
        code=1,
      )
    }
  }
  if args.get_string("image") is Some(_) ||
    args.get_string("images") is Some(_) ||
    conf.json.contains("image") ||
    conf.json.contains("images") {
    raise CliError(
      "Image conversion is not supported yet by marp.mbt (HTML and notes outputs only).",
      code=1,
    )
  }
  // Output and type
  let output = match args.get_string("output") {
    Some(o) => Some(o)
    None =>
      match conf.json.get("output") {
        Some(String("-")) => Some("-")
        Some(String(o)) => Some(path_resolve(conf.dir, o))
        _ => None
      }
  }
  let notes = args.get_bool("notes") == Some(true) ||
    conf.bool("notes") == Some(true) ||
    (output is Some(o) && o.to_lower().has_suffix(".txt"))
  if output is Some(o) {
    let lower = o.to_lower()
    for ext in [".pdf", ".png", ".pptx", ".jpg", ".jpeg"] {
      if lower.has_suffix(ext) {
        raise CliError(
          "Output to \"\{ext}\" is not supported yet by marp.mbt (HTML and notes outputs only).",
          code=1,
        )
      }
    }
  }
  // Template
  let template_name = match args.get_string("template") {
    Some(t) if t != "" => t
    _ => conf.str("template").unwrap_or("bespoke")
  }
  let template : TemplateKind = match template_name {
    "bare" => Bare
    "bespoke" => {
      let bespoke = match conf.json.get("bespoke") {
        Some(Object(b)) => b
        _ => Map([])
      }
      let opt = fn(name : String, default : Bool) {
        match args.get_bool("bespoke.\{name}") {
          Some(v) => v
          None =>
            match bespoke.get(name) {
              Some(True) => true
              Some(False) => false
              _ => default
            }
        }
      }
      Bespoke({
        osc: opt("osc", true),
        progress: opt("progress", false),
        transition: opt("transition", true),
      })
    }
    t => raise CliError("Template \"\{t}\" is not found.", code=1)
  }
  // Input directory
  let input_dir = match args.get_string("input-dir") {
    Some(d) => Some(path_resolve(cwd, d))
    None => conf.path("inputDir")
  }
  if input_dir is Some(d) && !(file_kind(d) is Some(Directory)) {
    raise CliError(
      if file_kind(d) is None {
        "Input directory \"\{d}\" is not found."
      } else {
        "\"\{d}\" is not directory."
      },
      code=1,
    )
  }
  // Themes
  let mut theme_override : String? = None
  let themes : Array[(String, String)] = []
  let theme_arg = match args.get_string("theme") {
    Some(t) => Some((t, path_resolve(cwd, t), "--theme-set", "--theme"))
    None =>
      match conf.str("theme") {
        Some(t) => Some((t, path_resolve(conf.dir, t), "themeSet", "theme"))
        None => None
      }
  }
  if theme_arg is Some((name, path, use_, instead)) {
    match file_kind(path) {
      Some(Regular) => {
        let uniq = gen_uniq_name()
        let css = @fs.read_text(path)
        themes.push((display_path(cwd, path), "\{css}\n/* @theme \{uniq} */"))
        theme_override = Some(uniq)
      }
      Some(Directory) => {
        info(
          "Please use \{use_} option instead of \{instead} to make theme CSS available from directory.",
        )
        raise CliError(
          "Directory cannot pass to theme option. (\{path})",
          code=1,
        )
      }
      _ => theme_override = Some(name)
    }
  }
  let theme_set_paths = match args.get_strings("theme-set") {
    Some(t) => t.map(fn(p) { path_resolve(cwd, p) })
    None =>
      match conf.json.get("themeSet") {
        Some(String(s)) => [path_resolve(conf.dir, s)]
        Some(Array(a)) =>
          a.filter_map(fn(v) {
            match v {
              String(s) => Some(path_resolve(conf.dir, s))
              _ => None
            }
          })
        _ => []
      }
  }
  let theme_sources = match input_dir {
    Some(d) => [d] + theme_set_paths
    None => theme_set_paths
  }
  let css_files = find_paths(cwd, theme_sources, ["css"])
  for f in css_files {
    themes.insert(0, (display_path(cwd, f), @fs.read_text(f)))
  }
  if css_files.is_empty() && theme_set_paths.length() > 0 {
    warn("Not found additional theme CSS files.")
  }
  // HTML option and engine options
  let html = match args.get_bool("html") {
    Some(true) => Some(@core.HTMLOption::HTMLEnabled)
    Some(false) => Some(@core.HTMLOption::HTMLDisabled)
    None =>
      match conf.json.get("html") {
        Some(h) => html_option_from_json(h)
        None => None
      }
  }
  let keywords = match args.get_string("keywords") {
    Some(k) => keywords_as_array(Json::string(k))
    None =>
      match conf.json.get("keywords") {
        Some(k) => keywords_as_array(k)
        None => None
      }
  }
  let pick = fn(arg : String, key : String) {
    match args.get_string(arg) {
      Some(v) => Some(v)
      None => conf.str(key)
    }
  }
  let engine_opts : EngineOptions = {
    html,
    lang: Some(
      match conf.str("lang") {
        Some(l) if l != "" => l
        _ => os_locale()
      },
    ),
    base: marp_options_from_json(conf.json.get("options")),
    global_directives: {
      author: pick("author", "author"),
      description: pick("description", "description"),
      image: pick("og-image", "ogImage"),
      keywords,
      theme: theme_override,
      title: pick("title", "title"),
      url: pick("url", "url"),
    },
    themes,
  }
  let base_url = match args.get_string("base-url") {
    Some(u) => Some(u)
    None => conf.str("baseUrl")
  }
  // Find files
  let files : Array[InputFile] = []
  match input_dir {
    Some(dir) => {
      if args.files.length() > 0 {
        error("Cannot pass files together with input directory.")
        return 1
      }
      for f in find_paths(cwd, [dir], markdown_extensions) {
        files.push({ path: Some(f), input_dir: Some(dir), })
      }
    }
    None => {
      if args.get_bool("stdin") == Some(true) {
        files.push({ path: None, input_dir: None, })
      }
      for f in find_paths(cwd, args.files, markdown_extensions) {
        files.push({ path: Some(f), input_dir: None, })
      }
    }
  }
  if files.is_empty() {
    if args.files.length() > 0 {
      warn("Not found processable Markdown file(s).\n")
      flush_log()
      write_stderr(help_text())
      return 1
    }
    write_stdout(help_text())
    return 0
  }
  if input_dir is None && output is Some(o) && o != "-" && files.length() > 1 {
    raise CliError(
      "Failed converting Markdown. (Output path cannot specify with processing multiple files.)",
      code=1,
    )
  }
  let n = files.length()
  info("Converting \{n} markdown\{if n > 1 { "s" } else { "" }}...")
  flush_log()
  for file in files {
    let markdown = match file.path {
      Some(p) => @fs.read_text(p)
      None => @utf8.decode(@stdio.stdin.read_all())
    }
    let (result, ext) = if notes {
      let rendered = render_with_engine(engine_opts, Bare, markdown) catch {
        e => raise CliError("Failed converting Markdown. (\{e})", code=1)
      }
      match notes_text(rendered.comments) {
        Some(t) => (t, "txt")
        None => {
          let name = match file.path {
            Some(p) => display_path(cwd, p)
            None => "<stdin>"
          }
          warn("\{name} contains no notes.")
          ("", "txt")
        }
      }
    } else {
      let (html, _) = convert_html(
        engine_opts,
        template,
        markdown,
        base?=base_url,
      ) catch {
        e => raise CliError("Failed converting Markdown. (\{e})", code=1)
      }
      (html, "html")
    }
    let input_name = match file.path {
      Some(p) => display_path(cwd, p)
      None => "<stdin>"
    }
    match output_for(cwd, file, output, ext) {
      ToStdout => {
        write_stdout(result)
        info("\{input_name} => <stdout>")
      }
      ToFile(out) => {
        let out = path_resolve(cwd, out)
        let dir = path_dirname(out)
        if path_dirname(dir) != dir {
          @fs.mkdir(dir, recursive=true, allow_existing=true)
        }
        @fs.write_text(out, result)
        info("\{input_name} => \{display_path(cwd, out)}")
      }
    }
    flush_log()
  }
  0
}
