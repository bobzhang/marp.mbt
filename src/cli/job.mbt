// A resolved conversion job: what `run` converts, and how. Shared by the
// one-shot conversion, `--watch` and `--server`.

///|
priv struct Job {
  cwd : String
  /// Input file patterns (`marp a.md 'slides/**/*.md'`).
  patterns : Array[String]
  input_dir : String?
  /// `--stdin` / `--no-stdin`; `None` reads stdin unless it is a terminal.
  stdin : Bool?
  output : String?
  notes : Bool
  template : TemplateKind
  mut engine_opts : EngineOptions
  base_url : String?
  /// Theme CSS files found from `--theme-set` and the input directory.
  theme_files : Array[String]
  /// The CSS file given to `--theme`, if any.
  theme_override_path : String?
  /// Whether converted HTML observes the watch notifier.
  watch : Bool
  mut notifier : Notifier?
  /// PDF, PPTX and image conversion options.
  browser_convert : BrowserConvertOptions?
  /// Browser options also used by the server's `?pdf`, `?png`... queries.
  browser_defaults : BrowserConvertOptions
  /// The browser shared by all conversions, launched on demand.
  browser : Ref[Browser?]
  /// The task group that owns the browser connection.
  mut group : @async.TaskGroup?
}

///|
let stdin_cache : Ref[String?] = Ref(None)

///|
/// `File.stdin()`: the Markdown piped into stdin, or None when stdin is a
/// terminal or empty.
async fn read_stdin(explicit : Bool) -> String? {
  if stdin_cache.val is Some(s) {
    return if s == "" { None } else { Some(s) }
  }
  // `process.stdin.isTTY`: terminals (and /dev/null) are character devices.
  let kind = file_kind("/dev/stdin")
  let text = match kind {
    Some(CharDevice | Console) => ""
    None if !explicit => ""
    _ => {
      let notice = Ref(true)
      let mut text = ""
      @async.with_task_group(group => {
        group.spawn_bg(no_wait=true, () => {
          @async.sleep(3000)
          if notice.val {
            info(
              "Currently waiting data from stdin stream. Conversion will start after finished reading. (Pass --no-stdin option if it was not intended)",
            )
            flush_log()
          }
        })
        text = @utf8.decode(@stdio.stdin.read_all())
        notice.val = false
      })
      text
    }
  }
  stdin_cache.val = Some(text)
  if text == "" {
    None
  } else {
    Some(text)
  }
}

///|
/// The finder of marp-cli: stdin (if any) and the matching Markdown files.
async fn Job::find_files(self : Job, has_patterns : Bool) -> Array[InputFile] {
  let files : Array[InputFile] = []
  match self.input_dir {
    Some(dir) => {
      if self.patterns.length() > 0 {
        error("Cannot pass files together with input directory.")
        return []
      }
      for f in find_paths(self.cwd, [dir], markdown_extensions) {
        files.push({ path: Some(f), input_dir: Some(dir), })
      }
    }
    None => {
      if self.stdin != Some(false) {
        // reading a terminal would hang: only explicit `--stdin`, or a
        // pipe/file when patterns are given too
        if read_stdin(self.stdin == Some(true) || has_patterns) is Some(_) {
          files.push({ path: None, input_dir: None, })
        }
      }
      for f in find_paths(self.cwd, self.patterns, markdown_extensions) {
        files.push({ path: Some(f), input_dir: None, })
      }
    }
  }
  files
}

///|
/// Reloads theme CSS files (`themeSet.load`).
async fn Job::reload_themes(self : Job) -> Unit {
  let themes : Array[(String, String)] = []
  for f in self.theme_files {
    let css = @fs.read_text(f) catch { _ => continue }
    themes.insert(0, (display_path(self.cwd, f), css))
  }
  match (self.theme_override_path, self.engine_opts.global_directives.theme) {
    (Some(path), Some(uniq)) => {
      let css = @fs.read_text(path) catch { _ => "" }
      themes.push(
        (display_path(self.cwd, path), "\{css}\n/* @theme \{uniq} */"),
      )
    }
    _ => ()
  }
  self.engine_opts = { ..self.engine_opts, themes, }
}

///|
/// Converts `markdown` from `file`: (content, extension).
fn Job::render(
  self : Job,
  file : InputFile,
  markdown : String,
  notes~ : Bool = self.notes,
  notify_ws? : String,
) -> (String, String) raise CliError {
  if notes {
    let rendered = render_with_engine(self.engine_opts, Bare, markdown) catch {
      e => raise CliError("Failed converting Markdown. (\{e})", code=1)
    }
    match notes_text(rendered.comments) {
      Some(t) => (t, "txt")
      None => {
        warn("\{self.input_name(file)} contains no notes.")
        ("", "txt")
      }
    }
  } else {
    let (html, _) = convert_html(
      self.engine_opts,
      self.template,
      markdown,
      base?=self.base_url,
      notify_ws?,
    ) catch {
      e => raise CliError("Failed converting Markdown. (\{e})", code=1)
    }
    (html, "html")
  }
}

///|
fn Job::input_name(self : Job, file : InputFile) -> String {
  match file.path {
    Some(p) => display_path(self.cwd, p)
    None => "<stdin>"
  }
}

///|
/// Converts one file and writes the result. Returns the output path.
async fn Job::convert_file(self : Job, file : InputFile) -> String? {
  let markdown = match file.path {
    Some(p) => @fs.read_text(p)
    None => stdin_cache.val.unwrap_or("")
  }
  if self.browser_convert is Some(_) && !self.notes {
    return self.convert_file_with_browser(file, markdown)
  }
  let notify_ws = match (file.path, self.notifier) {
    (Some(p), Some(n)) if !self.notes => Some(n.register(p, Static))
    _ => None
  }
  let (result, ext) = self.render(file, markdown, notify_ws?)
  let input_name = self.input_name(file)
  match output_for(self.cwd, file, self.output, ext) {
    ToStdout => {
      write_stdout(result)
      info("\{input_name} => <stdout>")
      None
    }
    ToFile(out) => {
      let out = path_resolve(self.cwd, out)
      let dir = path_dirname(out)
      if path_dirname(dir) != dir {
        @fs.mkdir(dir, recursive=true, allow_existing=true)
      }
      @fs.write_text(out, result)
      info("\{input_name} => \{display_path(self.cwd, out)}")
      Some(out)
    }
  }
}
