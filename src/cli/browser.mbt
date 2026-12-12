// Browser integration for PDF, PPTX and image conversion (port of marp-cli
// src/browser): finds Chrome or Edge, launches it headless and drives it
// through the Chrome DevTools Protocol over a WebSocket.

///|
/// Browser options (`--browser`, `--browser-path`, `--browser-timeout`).
priv struct BrowserOptions {
  kinds : Array[String]
  path : String?
  timeout_ms : Int32
}

///|
/// `normalizeDarwinAppPath`: `Foo.app` → its main executable.
async fn normalize_app_path(path : String) -> String {
  guard path.has_suffix(".app") && file_kind(path) is Some(Directory) else {
    return path
  }
  let macos = path_join(path, "Contents/MacOS")
  let name = path_basename(path).unsafe_substring(
    start=0,
    end=path_basename(path).length() - 4,
  )
  let exe = path_join(macos, name)
  if file_kind(exe) is Some(_) {
    return exe
  }
  let entries = @fs.readdir(macos) catch { _ => [] }
  match entries.get(0) {
    Some(e) => path_join(macos, e)
    None => path
  }
}

///|
async fn first_existing(candidates : Array[String]) -> String? {
  for c in candidates {
    if file_kind(c) is Some(Regular | SymLink) {
      return Some(c)
    }
  }
  None
}

///|
async fn which(names : Array[String]) -> String? {
  let dirs = match @env.get_env_var("PATH") {
    Some(p) => p.split(":").map(s => s.to_owned()).collect()
    None => ["/usr/bin", "/usr/local/bin"]
  }
  for name in names {
    for dir in dirs {
      if dir != "" && file_kind(path_join(dir, name)) is Some(Regular | SymLink) {
        return Some(path_join(dir, name))
      }
    }
  }
  None
}

///|
async fn find_chrome() -> String? {
  if file_kind("/Applications") is Some(Directory) {
    let home = @env.get_env_var("HOME").unwrap_or("")
    let apps = [
      "Google Chrome.app/Contents/MacOS/Google Chrome", "Google Chrome Canary.app/Contents/MacOS/Google Chrome Canary",
      "Chromium.app/Contents/MacOS/Chromium",
    ]
    let candidates = []
    for app in apps {
      candidates.push("/Applications/" + app)
      candidates.push(home + "/Applications/" + app)
    }
    return first_existing(candidates)
  }
  match
    which([
      "google-chrome-stable", "google-chrome", "chromium-browser", "chromium",
    ]) {
    Some(p) => Some(p)
    None =>
      first_existing([
        "C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe", "C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe",
      ])
  }
}

///|
async fn find_edge() -> String? {
  if file_kind("/Applications") is Some(Directory) {
    return first_existing([
      "/Applications/Microsoft Edge Canary.app/Contents/MacOS/Microsoft Edge Canary",
      "/Applications/Microsoft Edge Dev.app/Contents/MacOS/Microsoft Edge Dev", "/Applications/Microsoft Edge Beta.app/Contents/MacOS/Microsoft Edge Beta",
      "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
    ])
  }
  match
    which([
      "microsoft-edge-stable", "microsoft-edge", "microsoft-edge-beta", "microsoft-edge-dev",
    ]) {
    Some(p) => Some(p)
    None =>
      first_existing([
        "C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe", "C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe",
      ])
  }
}

///|
/// `findBrowser`.
async fn find_browser(opts : BrowserOptions) -> String {
  match opts.path {
    Some(p) => return normalize_app_path(p)
    None => ()
  }
  if @env.get_env_var("CHROME_PATH") is Some(p) && p != "" {
    return normalize_app_path(p)
  }
  for kind in opts.kinds {
    let found = match kind {
      "chrome" => find_chrome()
      "edge" => find_edge()
      _ => None
    }
    if found is Some(p) {
      return p
    }
  }
  raise CliError(
    "No suitable browser found. Please ensure one of the following browsers is installed: \{opts.kinds.join(", ")}",
    code=1,
  )
}

///|
/// A Chrome DevTools Protocol connection.
priv struct Cdp {
  ws : @websocket.Conn
  incoming : @aqueue.Queue[Json]
  events : Array[Json]
  mut next_id : Int32
  timeout_ms : Int32
  /// URLs of requests, to report failed local file accesses.
  request_urls : Map[String, String]
  /// Failed `file:` requests: (url, errorText).
  failed_files : Array[(String, String)]
}

///|
async fn Cdp::send(
  self : Cdp,
  name : String,
  params~ : Json = {},
  session? : String,
) -> Int32 {
  self.next_id += 1
  let id = self.next_id
  let msg : Map[String, Json] = {
    "id": Json::number(id.to_double()),
    "method": Json::string(name),
    "params": params,
  }
  if session is Some(s) {
    msg["sessionId"] = Json::string(s)
  }
  self.ws.send_text(Json::object(msg).stringify())
  id
}

///|
async fn Cdp::next_message(self : Cdp, timeout_ms : Int32) -> Json? {
  if timeout_ms <= 0 {
    return Some(self.incoming.get())
  }
  @async.with_timeout_opt(timeout_ms, () => self.incoming.get())
}

///|
/// Sends a command and waits for its result. Events received meanwhile are
/// buffered for `wait_event`.
async fn Cdp::call(
  self : Cdp,
  name : String,
  params~ : Json = {},
  session? : String,
) -> Json {
  let id = self.send(name, params~, session?)
  while true {
    guard self.next_message(self.timeout_ms) is Some(msg) else {
      raise CliError(
        "Timed out waiting for the browser (\{name}). Try to increase the timeout with --browser-timeout.",
        code=1,
      )
    }
    match msg {
      { "id": Number(n, ..), .. } if n.to_int() == id =>
        match msg {
          { "error": { "message": String(m), .. }, .. } =>
            raise CliError("Browser error in \{name}: \{m}", code=1)
          { "result": result, .. } => return result
          _ => return Json::object({})
        }
      { "method": _, .. } => self.events.push(msg)
      _ => ()
    }
  }
  abort("unreachable")
}

///|
fn event_session(ev : Json) -> String? {
  match ev {
    { "sessionId": String(s), .. } => Some(s)
    _ => None
  }
}

///|
/// Waits until no network request of `session` is in flight for `idle_ms`
/// (`page.waitForNetworkIdle()`).
async fn Cdp::wait_network_idle(
  self : Cdp,
  session : String,
  idle_ms~ : Int32 = 500,
) -> Unit {
  let inflight : Map[String, Bool] = Map([])
  let started = @async.now()
  let mut last_change = @async.now()
  let handle = (ev : Json) => {
    guard event_session(ev) == Some(session) else { return }
    match ev {
      {
        "method": String("Network.requestWillBeSent"),
        "params": { "requestId": String(id), "request": request, .. },
        ..
      } => {
        if request is { "url": String(url), .. } {
          self.request_urls[id] = url
        }
        inflight[id] = true
        last_change = @async.now()
      }
      {
        "method": String("Network.loadingFailed"),
        "params": { "requestId": String(id), .. } as params,
        ..
      } => {
        if self.request_urls.get(id) is Some(url) && url.has_prefix("file:") {
          let text = match params {
            { "errorText": String(t), .. } => t
            _ => ""
          }
          self.failed_files.push((url, text))
        }
        inflight.remove(id)
        last_change = @async.now()
      }
      {
        "method": String("Network.loadingFinished"),
        "params": { "requestId": String(id), .. },
        ..
      } => {
        inflight.remove(id)
        last_change = @async.now()
      }
      _ => ()
    }
  }
  for ev in self.events {
    handle(ev)
  }
  self.events.clear()
  while true {
    let now = @async.now()
    if inflight.is_empty() && now - last_change >= idle_ms.to_int64() {
      return
    }
    if self.timeout_ms > 0 && now - started > self.timeout_ms.to_int64() {
      raise CliError(
        "Timed out waiting for network idle. Try to increase the timeout with --browser-timeout.",
        code=1,
      )
    }
    let wait = if inflight.is_empty() {
      (idle_ms.to_int64() - (now - last_change)).to_int()
    } else {
      100
    }
    match self.next_message(wait.max(1)) {
      Some({ "method": _, .. } as ev) => handle(ev)
      _ => ()
    }
  }
}

///|
/// A launched headless browser.
priv struct Browser {
  cdp : Cdp
  process : @process.Process
  user_data_dir : String
}

///|
async fn read_devtools_port(dir : String, timeout_ms : Int32) -> String {
  let file = path_join(dir, "DevToolsActivePort")
  let started = @async.now()
  while true {
    let text = @fs.read_text(file) catch { _ => "" }
    let lines = text.split("\n").map(s => s.to_owned()).collect()
    if lines.length() >= 2 && lines[0] != "" && lines[1] != "" {
      return "ws://127.0.0.1:\{lines[0]}\{lines[1]}"
    }
    if @async.now() - started > timeout_ms.to_int64() {
      raise CliError("Timed out waiting for the browser to start.", code=1)
    }
    @async.sleep(50)
  }
  abort("unreachable")
}

///|
/// Launches a headless browser. The connection's reader runs in `group`.
async fn Browser::launch(
  group : @async.TaskGroup,
  opts : BrowserOptions,
) -> Browser {
  let exe = find_browser(opts)
  let user_data_dir = @fs.tmpdir(prefix="marp-cli-conversion-")
  // Puppeteer's default arguments and marp-cli's additions
  let args = [
    "--allow-pre-commit-input", "--disable-background-networking", "--disable-background-timer-throttling",
    "--disable-backgrounding-occluded-windows", "--disable-breakpad", "--disable-client-side-phishing-detection",
    "--disable-component-extensions-with-background-pages", "--disable-crash-reporter",
    "--disable-default-apps", "--disable-dev-shm-usage", "--disable-hang-monitor",
    "--disable-infobars", "--disable-ipc-flooding-protection", "--disable-popup-blocking",
    "--disable-prompt-on-repost", "--disable-renderer-backgrounding", "--disable-search-engine-choice-screen",
    "--disable-sync", "--enable-automation", "--export-tagged-pdf", "--force-color-profile=srgb",
    "--generate-pdf-document-outline", "--metrics-recording-only", "--no-first-run",
    "--password-store=basic", "--use-mock-keychain", "--disable-features=Translate,AcceptCHFrame,MediaRouter,OptimizationHints,WebUIReloadButton,ProcessPerSiteUpToMainFrameThreshold,IsolateSandboxedIframes",
    "--enable-features=PdfOopif",
  ]
  let headless = match @env.get_env_var("PUPPETEER_HEADLESS_MODE") {
    Some(m) if m.to_lower() is ("old" | "legacy" | "shell") => "--headless"
    _ => "--headless=new"
  }
  args.push(headless)
  args.push("--hide-scrollbars")
  args.push("--mute-audio")
  args.push("--disable-extensions")
  args.push("--remote-debugging-port=0")
  args.push("--user-data-dir=\{user_data_dir}")
  args.push("--disable-component-update")
  args.push("--test-type")
  if @env.get_env_var("CHROME_NO_SANDBOX") is Some(_) ||
    @env.get_env_var("USER") == Some("root") {
    args.push("--no-sandbox")
  }
  if @env.get_env_var("CHROME_DISABLE_GPU") is Some(_) {
    args.push("--disable-gpu")
  }
  args.push("about:blank")
  let process = @process.spawn(
    group,
    exe,
    args,
    stdout=Discard,
    stderr=Discard,
    no_wait=true,
  ) catch {
    e => raise CliError("Failed to launch the browser (\{exe}): \{e}", code=1)
  }
  let url = read_devtools_port(user_data_dir, opts.timeout_ms.max(30000))
  let ws = @websocket.Conn::connect(url) catch {
    e => raise CliError("Failed to connect to the browser: \{e}", code=1)
  }
  let incoming : @aqueue.Queue[Json] = @aqueue.Queue(kind=Unbounded)
  group.spawn_bg(no_wait=true, allow_failure=true, () => {
    defer incoming.close()
    while true {
      let msg = ws.recv() catch { _ => break }
      let data = msg.read_all() catch { _ => break }
      let text = @utf8.decode_lossy(data)
      let json = @json.parse(text) catch { _ => continue }
      incoming.put(json)
    }
  })
  let cdp = {
    ws,
    incoming,
    events: [],
    next_id: 0,
    timeout_ms: opts.timeout_ms,
    request_urls: Map([]),
    failed_files: [],
  }
  { cdp, process, user_data_dir, }
}

///|
async fn Browser::close(self : Browser) -> Unit {
  (self.cdp.send("Browser.close") |> ignore) catch {
    _ => ()
  }
  (@async.with_timeout_opt(5000, () => self.process.wait()) |> ignore) catch {
    _ => ()
  }
  self.process.cancel()
  self.cdp.ws.close()
  @fs.remove(self.user_data_dir, recursive=true, allow_missing=true) catch {
    _ => ()
  }
}

///|
/// A page (tab) attached with a flat session.
priv struct BrowserPage {
  browser : Browser
  target_id : String
  session : String
}

///|
async fn Browser::new_page(self : Browser) -> BrowserPage {
  let cdp = self.cdp
  let target_id = match
    cdp.call("Target.createTarget", params={ "url": "about:blank" }) {
    { "targetId": String(id), .. } => id
    _ => raise CliError("Failed to open a browser page.", code=1)
  }
  let session = match
    cdp.call("Target.attachToTarget", params={
      "targetId": Json::string(target_id),
      "flatten": true,
    }) {
    { "sessionId": String(s), .. } => s
    _ => raise CliError("Failed to attach to a browser page.", code=1)
  }
  let page = { browser: self, target_id, session, }
  page.call("Page.enable") |> ignore
  page.call("Network.enable") |> ignore
  page.call("Runtime.enable") |> ignore
  page
}

///|
async fn BrowserPage::call(
  self : BrowserPage,
  name : String,
  params~ : Json = {},
) -> Json {
  self.browser.cdp.call(name, params~, session=self.session)
}

///|
async fn BrowserPage::close(self : BrowserPage) -> Unit {
  (self.browser.cdp.call("Target.closeTarget", params={
    "targetId": Json::string(self.target_id),
  })
  |> ignore) catch {
    _ => ()
  }
}

///|
/// Evaluates `expression` (awaiting promises) and returns its value.
async fn BrowserPage::evaluate(self : BrowserPage, expression : String) -> Json {
  match
    self.call("Runtime.evaluate", params={
      "expression": Json::string(expression),
      "awaitPromise": true,
      "returnByValue": true,
    }) {
    { "exceptionDetails": details, .. } =>
      raise CliError(
        "Failed to evaluate a script in the browser: \{details.stringify()}",
        code=1,
      )
    { "result": { "value": v, .. }, .. } => v
    _ => Json::null()
  }
}

///|
async fn BrowserPage::main_frame(self : BrowserPage) -> String {
  match self.call("Page.getFrameTree") {
    { "frameTree": { "frame": { "id": String(id), .. }, .. }, .. } => id
    _ => self.target_id
  }
}

///|
/// Loads `html` into the page and waits until it is rendered (`render()` in
/// marp-cli's `usePuppeteer`). With `file_url`, the page is navigated to that
/// file instead (`--allow-local-files`).
async fn BrowserPage::render(
  self : BrowserPage,
  html : String,
  file_url? : String,
) -> Unit {
  match file_url {
    Some(url) =>
      self.call("Page.navigate", params={ "url": Json::string(url) }) |> ignore
    None => {
      self.call("Page.navigate", params={ "url": "data:text/html," }) |> ignore
      self.browser.cdp.wait_network_idle(self.session, idle_ms=0)
      let frame = self.main_frame()
      self.call("Page.setDocumentContent", params={
        "frameId": Json::string(frame),
        "html": Json::string(html),
      })
      |> ignore
    }
  }
  self.browser.cdp.wait_network_idle(self.session)
  self.evaluate(
    "new Promise((resolve) => window.requestAnimationFrame(() => resolve()))",
  )
  |> ignore
}

///|
async fn BrowserPage::add_style(self : BrowserPage, css : String) -> Unit {
  self.evaluate(
    "(() => { const s = document.createElement('style'); s.textContent = \{Json::string(css).stringify()}; document.head.appendChild(s); })()",
  )
  |> ignore
}

///|
fn decode_base64_result(result : Json) -> Bytes raise CliError {
  match result {
    { "data": String(data), .. } =>
      @base64.decode(data) catch {
        _ => raise CliError("Browser returned malformed data.", code=1)
      }
    _ => raise CliError("Browser returned no data.", code=1)
  }
}
