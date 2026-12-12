// Port of marp-cli src/server.ts: `--server` serves the input directory,
// converting Markdown on request (`?notes`/`?txt` for notes; PDF, PPTX and
// images need a browser and answer 503).

///|
let directory_index : Array[String] = ["index.md", "PITCHME.md"]

///|
fn mime_type(path : String) -> String {
  match path_extname(path).to_lower() {
    ".html" | ".htm" => "text/html; charset=UTF-8"
    ".css" => "text/css; charset=UTF-8"
    ".js" | ".mjs" => "text/javascript; charset=UTF-8"
    ".json" => "application/json; charset=UTF-8"
    ".md" | ".markdown" | ".txt" => "text/plain; charset=UTF-8"
    ".svg" => "image/svg+xml"
    ".png" => "image/png"
    ".jpg" | ".jpeg" => "image/jpeg"
    ".gif" => "image/gif"
    ".webp" => "image/webp"
    ".ico" => "image/x-icon"
    ".pdf" => "application/pdf"
    ".woff" => "font/woff"
    ".woff2" => "font/woff2"
    ".ttf" => "font/ttf"
    ".mp4" => "video/mp4"
    _ => "application/octet-stream"
  }
}

///|
/// `decodeURIComponent` (invalid sequences are kept).
fn decode_uri_component(s : String) -> String {
  let bytes = []
  let mut i = 0
  let hex = (c : UInt16) => {
    let c = c.to_int()
    if c >= '0' && c <= '9' {
      c - '0'
    } else if c >= 'a' && c <= 'f' {
      c - 'a' + 10
    } else if c >= 'A' && c <= 'F' {
      c - 'A' + 10
    } else {
      -1
    }
  }
  let out = StringBuilder()
  let flush = () => {
    if bytes.length() > 0 {
      out.write_string(@utf8.decode_lossy(Bytes::from_array(bytes)))
      bytes.clear()
    }
  }
  while i < s.length() {
    let c = s.code_unit_at(i)
    if c == '%' && i + 2 < s.length() + 0 && i + 2 <= s.length() - 1 {
      let h = hex(s.code_unit_at(i + 1))
      let l = hex(s.code_unit_at(i + 2))
      if h >= 0 && l >= 0 {
        bytes.push((h * 16 + l).to_byte())
        i += 3
        continue
      }
    }
    flush()
    out.write_char(c.to_int().unsafe_to_char())
    i += 1
  }
  flush()
  out.to_string()
}

///|
/// `encodeURIComponent`.
fn encode_uri_component(s : String) -> String {
  let out = StringBuilder()
  for b in @utf8.encode(s) {
    let c = b.to_int()
    let unreserved = (c >= 'A' && c <= 'Z') ||
      (c >= 'a' && c <= 'z') ||
      (c >= '0' && c <= '9') ||
      "-_.!~*'()".contains_char(c.unsafe_to_char())
    if unreserved {
      out.write_char(c.unsafe_to_char())
    } else {
      let h = c.to_string(radix=16).to_upper()
      out.write_string("%" + (if h.length() < 2 { "0" } else { "" }) + h)
    }
  }
  out.to_string()
}

///|
fn html_escape(s : String) -> String {
  s
  .replace_all(old="&", new="&amp;")
  .replace_all(old="<", new="&lt;")
  .replace_all(old=">", new="&gt;")
  .replace_all(old="\"", new="&quot;")
}

///|
/// Lexicographic order of UTF-16 code units (`String::compare` orders by
/// length first).
fn lex_compare(a : String, b : String) -> Int32 {
  let n = a.length().min(b.length())
  for i in 0..<n {
    let c = a.code_unit_at(i).to_int() - b.code_unit_at(i).to_int()
    if c != 0 {
      return c
    }
  }
  a.length() - b.length()
}

///|
/// server/index.pug
async fn directory_listing(dir : String, url_path : String) -> String {
  let names = @fs.readdir(dir, include_hidden=false)
  names.sort_by((a, b) => lex_compare(a.to_lower(), b.to_lower()))
  let entries = []
  if url_path != "/" {
    entries.push(("..", true))
  }
  let dirs = []
  let regular = []
  for name in names {
    let full = path_join(dir, name)
    match file_kind(full) {
      Some(Directory) => dirs.push(name)
      Some(_) => regular.push(name)
      None => ()
    }
  }
  for d in dirs {
    entries.push((d, true))
  }
  for f in regular {
    entries.push((f, false))
  }
  let b = StringBuilder()
  b.write_string(
    "<!DOCTYPE html><html><head><meta charset=\"UTF-8\"><meta name=\"google\" content=\"notranslate\"><meta name=\"viewport\" content=\"width=device-width initial-scale=1.0\"><meta http-equiv=\"X-UA-Compatible\" content=\"ie=edge\"><link rel=\"icon\" type=\"image/png\" href=\"\{server_index_favicon}\"><style>\{server_index_style}</style></head><body><h1>\{html_escape(url_path)}</h1><label id=\"show-all-container\"><input class=\"toggle\" id=\"show-all\" type=\"checkbox\">\nShow all files and directories</label><ul id=\"index\">",
  )
  for entry in entries {
    let (name, is_dir) = entry
    let parent = name == ".." && is_dir
    let convertible = !parent &&
      !is_dir &&
      has_extension(name, markdown_extensions)
    let classes = []
    if convertible {
      classes.push("convertible")
    }
    if is_dir {
      classes.push("directory")
    }
    if name == "node_modules" && is_dir {
      classes.push("node-modules")
    }
    let class_attr = if classes.is_empty() {
      ""
    } else {
      " class=\"\{classes.join(" ")}\""
    }
    let href = encode_uri_component(name) + (if is_dir { "/" } else { "" })
    b.write_string(
      "<li\{class_attr}><a class=\"link file\" href=\"\{html_escape(href)}\">\{html_escape(name)}</a>",
    )
    if convertible {
      let e = html_escape(encode_uri_component(name))
      b.write_string(
        "<a class=\"link pdf\" href=\"\{e}?pdf\">PDF</a><a class=\"link pptx\" href=\"\{e}?pptx\">PPTX</a>",
      )
    }
    b.write_string("</li>")
  }
  b.write_string("</ul><script>\{server_index_script}</script></body></html>")
  b.to_string()
}

///|
async fn Job::serve_markdown(
  self : Job,
  conn : @http.ServerConnection,
  path : String,
  query : String,
) -> Unit {
  let keys = query
    .split("&")
    .map(kv => {
      match kv.find("=") {
        Some(i) => kv[:i].to_owned()
        None => kv.to_owned()
      }
    })
    .collect()
  let has = (k : String) => keys.contains(k)
  let output : BrowserOutput? = if has("pdf") {
    Some(Pdf)
  } else if has("pptx") {
    Some(Pptx)
  } else if has("png") {
    Some(Image(Png, pages=false))
  } else if has("jpg") || has("jpeg") {
    Some(Image(Jpeg, pages=false))
  } else {
    None
  }
  if output is Some(out) {
    self.serve_with_browser(conn, path, out)
    return
  }
  let notes = has("txt") || has("notes")
  let file : InputFile = { path: Some(path), input_dir: self.input_dir, }
  let result = try {
    let markdown = @fs.read_text(path)
    let notify_ws = match self.notifier {
      Some(n) if !notes => Some(n.register(path, ServerEntry))
      _ => None
    }
    let (content, _) = self.render(file, markdown, notes~, notify_ws?)
    info("\{self.input_name(file)} processed.")
    flush_log()
    Ok(content)
  } catch {
    e => Err(e)
  }
  match result {
    Ok(content) => {
      let ty = if notes {
        "text/plain; charset=UTF-8"
      } else {
        "text/html; charset=UTF-8"
      }
      conn.send_response(200, "OK", extra_headers={ "Content-Type": ty })
      conn.text.write(content)
    }
    Err(e) => {
      let msg = failure_message(e)
      error(msg)
      flush_log()
      conn.send_response(503, "Service Unavailable")
      conn.text.write("Error: \{msg}")
    }
  }
}

///|
/// Answers `?pdf`, `?pptx`, `?png` and `?jpeg` queries.
async fn Job::serve_with_browser(
  self : Job,
  conn : @http.ServerConnection,
  path : String,
  output : BrowserOutput,
) -> Unit {
  let job = {
    ..self,
    notes: false,
    browser_convert: Some({ ..self.browser_defaults, output, }),
  }
  let file : InputFile = { path: Some(path), input_dir: self.input_dir, }
  let result = try {
    let markdown = @fs.read_text(path)
    let (ext, data, _) = job.browser_outputs(file, markdown)
    info("\{self.input_name(file)} processed.")
    flush_log()
    Ok((ext, data[0]))
  } catch {
    e => Err(e)
  }
  match result {
    Ok((ext, data)) => {
      let headers : Map[@http.CaseInsensitiveString, String] = {
        "Content-Type": match ext {
          "pdf" => "application/pdf"
          "pptx" =>
            "application/vnd.openxmlformats-officedocument.presentationml.presentation"
          "png" => "image/png"
          _ => "image/jpeg"
        },
      }
      if ext == "pptx" {
        let base = path_basename(path)
        let stem = base.unsafe_substring(
          start=0,
          end=base.length() - path_extname(base).length(),
        )
        headers["Content-Disposition"] = "attachment; filename=\"\{stem}.pptx\""
      }
      conn.send_response(200, "OK", extra_headers=headers)
      conn.write(data)
    }
    Err(e) => {
      let msg = failure_message(e)
      error(msg)
      flush_log()
      conn.send_response(503, "Service Unavailable")
      conn.text.write("Error: \{msg}")
    }
  }
}

///|
async fn Job::handle_request(
  self : Job,
  root : String,
  request : @http.RequestHeader,
  conn : @http.ServerConnection,
) -> Unit {
  let (raw_path, query) = match request.path.find("?") {
    Some(i) =>
      (
        request.path.unsafe_substring(start=0, end=i),
        request.path.unsafe_substring(start=i + 1, end=request.path.length()),
      )
    None => (request.path, "")
  }
  // WebSocket for the watch notifier
  if raw_path.has_prefix("/\{notifier_entrypoint}/") {
    match (self.notifier, request.headers.get("Upgrade")) {
      (Some(n), Some(_)) => n.accept(request, conn)
      _ => {
        conn.send_response(426, "Upgrade Required")
        conn.text.write("Upgrade Required")
      }
    }
    return
  }
  let rel = decode_uri_component(raw_path)
  let target = path_normalize(path_join(root, "." + rel))
  // Prevent directory traversal
  if !(target == root || target.has_prefix(root + "/")) {
    conn.send_response(403, "Forbidden")
    return
  }
  let kind = file_kind(target)
  if kind is Some(Regular) && has_extension(target, markdown_extensions) {
    self.serve_markdown(conn, target, query)
    return
  }
  if kind is Some(Directory) {
    if !raw_path.has_suffix("/") {
      conn.send_response(301, "Moved Permanently", extra_headers={
        "Location": raw_path + "/",
      })
      return
    }
    for idx in directory_index {
      let p = path_join(target, idx)
      if file_kind(p) is Some(Regular) {
        self.serve_markdown(conn, p, query)
        return
      }
    }
    let html = directory_listing(target, rel)
    conn.send_response(200, "OK", extra_headers={
      "Content-Type": "text/html; charset=UTF-8",
    })
    conn.text.write(html)
    return
  }
  if kind is Some(Regular) {
    let data = @fs.read_binary(target)
    conn.send_response(200, "OK", extra_headers={
      "Content-Type": mime_type(target),
    })
    conn.write(data)
    return
  }
  conn.send_response(404, "Not Found", extra_headers={
    "Content-Type": "text/html; charset=utf-8",
  })
  conn.text.write(
    "<!DOCTYPE html>\n<html lang=\"en\">\n<head>\n<meta charset=\"utf-8\">\n<title>Error</title>\n</head>\n<body>\n<pre>Cannot GET \{html_escape(raw_path)}</pre>\n</body>\n</html>\n",
  )
}

///|
/// `--server`.
async fn Job::serve(self : Job, preview~ : Bool) -> Int32 {
  guard self.input_dir is Some(root) else {
    write_stdout(help_text())
    return 0
  }
  let notifier = Notifier::new()
  self.notifier = Some(notifier)
  let port = match @env.get_env_var("PORT") {
    Some(p) => @string.parse_int(p) catch { _ => 8080 }
    None => 8080
  }
  let server = @http.Server(
    @socket.Addr::parse("[::]:\{port}"),
    reuse_addr=true,
  ) catch {
    _ =>
      raise CliError(
        "Listen port \{port} is already used in the other process. Try again after closing the relevant process, or specify another port number through PORT env.",
        code=1,
      )
  }
  let url = "http://localhost:\{port}"
  info("[Server mode] Start server listened at \{url}/ ...")
  flush_log()
  @async.with_task_group(group => {
    self.group = Some(group)
    defer @async.protect_from_cancel(() => self.close_browser())
    group.spawn_bg(no_wait=true, () => {
      server.run_forever(allow_failure=true, (request, conn) => {
        self.handle_request(root, request, conn)
      })
    })
    if preview {
      open_preview(url)
    }
    // notify observers when Markdown changes
    let mtimes : Map[String, @fs.Timestamp] = Map([])
    while true {
      for f in self.find_files(false) {
        guard f.path is Some(p) else { continue }
        let t = mtime_of(p)
        if t is Some(t) && !same_time(mtimes.get(p), t) {
          if mtimes.contains(p) {
            notifier.send_to(p, "reload")
          }
          mtimes[p] = t
        }
      }
      @async.sleep(300)
    }
  })
  0
}
