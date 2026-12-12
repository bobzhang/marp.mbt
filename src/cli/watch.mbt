// Port of marp-cli src/watcher.ts: `--watch` and the WebSocket notifier that
// reloads converted HTML in the browser. Files are polled for changes
// (marp-cli uses chokidar).

///|
priv enum EntrypointType {
  Static
  ServerEntry
}

///|
let notifier_entrypoint : String = ".__marp-cli-watch-notifier__"

///|
priv struct Notifier {
  listeners : Map[String, Array[@websocket.Conn]]
  mut port : Int32
}

///|
fn Notifier::new() -> Notifier {
  { listeners: Map([]), port: 37717, }
}

///|
/// `WatchNotifier#register`: the WebSocket URL a converted file observes.
fn Notifier::register(
  self : Notifier,
  path : String,
  ty : EntrypointType,
) -> String {
  let id = sha256_hex(path)
  if !self.listeners.contains(id) {
    self.listeners[id] = []
  }
  match ty {
    ServerEntry => "/\{notifier_entrypoint}/\{id}"
    Static => "ws://localhost:\{self.port}/\{id}"
  }
}

///|
/// `WatchNotifier#sendTo`.
async fn Notifier::send_to(
  self : Notifier,
  path : String,
  command : String,
) -> Unit {
  guard self.listeners.get(sha256_hex(path)) is Some(sockets) else { return }
  for ws in sockets.copy() {
    ws.send_text(command) catch {
      _ => ()
    }
  }
}

///|
/// Handles a WebSocket connection to the notifier: registered identifiers
/// get "ready" and later "reload" messages, others are closed.
async fn Notifier::accept(
  self : Notifier,
  request : @http.RequestHeader,
  conn : @http.ServerConnection,
) -> Unit {
  let path = request.path
  let path = match path.find("?") {
    Some(i) => path.unsafe_substring(start=0, end=i)
    None => path
  }
  let id = match path.rev_find("/") {
    Some(i) => path.unsafe_substring(start=i + 1, end=path.length())
    None => path
  }
  let ws = @websocket.Conn::from_http_server(request, conn)
  defer ws.close()
  guard self.listeners.get(id) is Some(sockets) else {
    ws.send_close() catch {
      _ => ()
    }
    return
  }
  sockets.push(ws)
  defer (match sockets.search_by(s => physical_equal(s, ws)) {
    Some(i) => sockets.remove(i) |> ignore
    None => ()
  })
  ws.send_text("ready")
  // keep the connection until the client goes away
  while true {
    let msg = ws.recv() catch { _ => break }
    msg.drop_all() |> ignore
  }
}

///|
/// Starts an HTTP server on the first free port from `port` up.
async fn listen_from(port : Int32) -> (@http.Server, Int32) {
  let mut p = port
  while true {
    let addr = @socket.Addr::parse("[::]:\{p}")
    let server = @http.Server(addr, reuse_addr=false) catch {
      e => {
        if p - port >= 100 {
          raise e
        }
        p += 1
        continue
      }
    }
    return (server, p)
  }
  abort("unreachable")
}

///|
/// Opens `target` (a URL or file path) with the system's default browser.
/// marp-cli opens a Chrome window; marp.mbt hands it to `open`/`xdg-open`.
async fn open_preview(target : String) -> Unit {
  info(
    "[Preview] Opening \{target.unsafe_substring(start=0, end=target.length().min(50))}...",
  )
  flush_log()
  let opener = match @env.get_env_var("MARP_PREVIEW_OPENER") {
    Some(o) => o
    None =>
      if @env.get_env_var("WINDIR") is Some(_) {
        "explorer"
      } else if file_kind("/usr/bin/open") is Some(_) {
        "open"
      } else {
        "xdg-open"
      }
  }
  (@process.spawn_orphan(opener, [target]) |> ignore) catch {
    e => error("Failed to open preview (\{opener}): \{e}")
  }
}

///|
/// A file's modification time, or None when it is gone.
async fn mtime_of(path : String) -> @fs.Timestamp? {
  Some(@fs.mtime(path)) catch {
    _ => None
  }
}

///|
fn same_time(a : @fs.Timestamp?, b : @fs.Timestamp) -> Bool {
  a is Some(a) && a.compare(b) == 0
}

///|
/// `--watch`: converts `files`, then reconverts Markdown when it changes and
/// tells observing browsers to reload.
async fn Job::watch_and_convert(
  self : Job,
  files : Array[InputFile],
  preview~ : Bool,
) -> Int32 {
  let notifier = Notifier::new()
  let (server, port) = listen_from(notifier.port)
  notifier.port = port
  self.notifier = Some(notifier)
  @async.with_task_group(group => {
    self.group = Some(group)
    defer @async.protect_from_cancel(() => self.close_browser())
    let n = files.length()
    info("Converting \{n} markdown\{if n > 1 { "s" } else { "" }}...")
    flush_log()
    let outputs = []
    for file in files {
      let out = self.convert_file(file) catch {
        e => {
          error(failure_message(e))
          None
        }
      }
      if out is Some(o) {
        outputs.push(o)
      }
      flush_log()
    }
    group.spawn_bg(no_wait=true, () => {
      server.run_forever(allow_failure=true, (request, conn) => {
        notifier.accept(request, conn)
      })
    })
    info("[Watch mode] Start watching...")
    flush_log()
    if preview {
      for out in outputs {
        open_preview(out)
      }
    }
    // poll for changes
    let mtimes : Map[String, @fs.Timestamp] = Map([])
    let snapshot = async fn() -> Array[String] {
      let changed = []
      let paths = []
      for f in self.find_files(false) {
        if f.path is Some(p) {
          paths.push(p)
        }
      }
      for p in self.theme_files {
        paths.push(p)
      }
      if self.theme_override_path is Some(p) {
        paths.push(p)
      }
      for p in paths {
        let t = mtime_of(p)
        if t is Some(t) && !same_time(mtimes.get(p), t) {
          if mtimes.contains(p) ||
            !(files.iter().any(f => f.path == Some(p)) ||
            self.theme_files.contains(p)) {
            changed.push(p)
          }
          mtimes[p] = t
        }
      }
      changed
    }
    snapshot() |> ignore
    while true {
      @async.sleep(300)
      let changed = snapshot()
      guard !changed.is_empty() else { continue }
      let themes_changed = changed.iter().any(p => p.has_suffix(".css"))
      if themes_changed {
        self.reload_themes()
      }
      let targets = []
      for f in self.find_files(false) {
        match f.path {
          Some(p) if themes_changed || changed.contains(p) => targets.push(f)
          _ => ()
        }
      }
      for f in targets {
        try self.convert_file(f) catch {
          e => error(failure_message(e))
        } noraise {
          _ => if f.path is Some(p) { notifier.send_to(p, "reload") }
        }
        flush_log()
      }
    }
  })
  0
}

///|
fn failure_message(e : Error) -> String {
  match e {
    CliError(msg, ..) => msg
    e => "Failed converting Markdown. (\{e})"
  }
}
