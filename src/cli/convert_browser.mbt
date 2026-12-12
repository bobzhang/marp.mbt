// PDF, PPTX and image conversion through a headless browser (port of
// `convertFileToPDF`, `convertFileToImage` and `convertFileToPPTX` in
// marp-cli src/converter.ts).

///|
priv enum ImageType {
  Png
  Jpeg
}

///|
priv enum BrowserOutput {
  Pdf
  Pptx
  Image(ImageType, pages~ : Bool)
}

///|
/// Options of the conversions that use a browser.
priv struct BrowserConvertOptions {
  output : BrowserOutput
  pdf_notes : Bool
  /// `--pdf-outlines`: (pages, headings)
  pdf_outlines : (Bool, Bool)?
  image_scale : Double?
  jpeg_quality : Int32
  allow_local_files : Bool
  browser : BrowserOptions
}

///|
/// Adds a zero-padded page number before the extension (`deck.001.png`).
fn with_page(path : String, page : Int32) -> String {
  let ext = path_extname(path)
  let base = path_basename(path)
  let stem = base.unsafe_substring(start=0, end=base.length() - ext.length())
  let num = page.to_string()
  let padded = "0".repeat((3 - num.length()).max(0)) + num
  let name = "\{stem}.\{padded}\{ext}"
  let dir = path_dirname(path)
  if dir == "." && !path.has_prefix("./") {
    name
  } else {
    path_join(dir, name)
  }
}

///|
/// `url.pathToFileURL(path).href`.
fn file_url(path : String) -> String {
  let b = StringBuilder()
  b.write_string("file://")
  for byte in @utf8.encode(path) {
    let c = byte.to_int()
    let keep = (c >= 'A' && c <= 'Z') ||
      (c >= 'a' && c <= 'z') ||
      (c >= '0' && c <= '9') ||
      "/-_.!~*'():@&=+$,;".contains_char(c.unsafe_to_char())
    if keep {
      b.write_char(c.unsafe_to_char())
    } else {
      let h = c.to_string(radix=16).to_upper()
      b.write_string("%" + (if h.length() < 2 { "0" } else { "" }) + h)
    }
  }
  b.to_string()
}

///|
/// Returns the shared browser, launching it on first use.
async fn Job::get_browser(self : Job) -> Browser {
  match self.browser.val {
    Some(b) => b
    None => {
      guard self.group is Some(group) else { abort("browser is not available") }
      let b = Browser::launch(group, self.browser_defaults.browser)
      self.browser.val = Some(b)
      b
    }
  }
}

///|
async fn Job::close_browser(self : Job) -> Unit {
  if self.browser.val is Some(b) {
    self.browser.val = None
    b.close()
  }
}

///|
/// `usePuppeteer`: opens a page, renders `html` and runs `processor`.
async fn[T] Job::with_page(
  self : Job,
  file : InputFile,
  html : String,
  processor : async (BrowserPage, async () -> Unit) -> T,
) -> T {
  let opts = self.browser_convert.unwrap_or(self.browser_defaults)
  let browser = self.get_browser()
  let mut file_url_opt : String? = None
  let mut tmp_dir : String? = None
  if opts.allow_local_files {
    warn(
      "Insecure local file accessing is enabled for conversion from \{self.input_name(file)}.",
    )
    let dir = @fs.tmpdir(prefix="marp-cli-")
    let path = path_join(dir, "\{gen_uniq_name()}.html")
    @fs.write_text(path, html)
    tmp_dir = Some(dir)
    file_url_opt = Some(file_url(path))
  }
  let page = browser.new_page()
  defer @async.protect_from_cancel(() => page.close())
  defer (if tmp_dir is Some(dir) {
    @fs.remove(dir, recursive=true, allow_missing=true) catch {
      _ => ()
    }
  })
  let result = processor(page, async fn() {
    page.render(html, file_url?=file_url_opt)
  })
  let cdp = browser.cdp
  let missing = cdp.failed_files.filter(f => f.1 == "net::ERR_FILE_NOT_FOUND")
  let blocked = cdp.failed_files.filter(f => f.1 != "net::ERR_FILE_NOT_FOUND")
  cdp.failed_files.clear()
  if missing.length() > 0 {
    let many = missing.length() > 1
    warn(
      "\{if many { "Some of t" } else { "T" }}he local file\{if many { "s are" } else { " is" }} missing and will be ignored. Make sure the file path\{if many { "s are" } else { " is" }} correct.",
    )
  }
  if blocked.length() > 0 {
    let many = blocked.length() > 1
    warn(
      "Marp CLI has detected accessing to local file\{if many { "s" } else { "" }}. \{if many { "They are" } else { "That is" }} blocked by security reason. Instead we recommend using assets uploaded to online. (Or you can use --allow-local-files option if you understand the security risk)",
    )
  }
  result
}

///|
/// The bare template HTML for browser conversions.
fn Job::render_printable(
  self : Job,
  file : InputFile,
  markdown : String,
) -> (String, Rendered) raise CliError {
  let base = match (self.base_url, file.path) {
    (Some(b), _) => Some(b)
    (None, Some(p)) => Some(file_url(p))
    (None, None) => None
  }
  let pdf_outline = match self.browser_convert {
    Some({ output: Pdf, pdf_outlines: Some(_), .. }) => true
    _ => false
  }
  let opts = { ..self.engine_opts, pdf_outline, }
  convert_html(opts, Bare, markdown, base?) catch {
    e => raise CliError("Failed converting Markdown. (\{e})", code=1)
  }
}

///|
/// `convertFileToPDF`.
async fn Job::convert_to_pdf(
  self : Job,
  file : InputFile,
  markdown : String,
  postprocess~ : Bool = true,
) -> Bytes {
  let opts = self.browser_convert.unwrap_or(self.browser_defaults)
  let (html, rendered) = self.render_printable(file, markdown)
  let (width, height) = rendered.size
  let mut outline_data : Json = Json::null()
  let pdf = self.with_page(file, html, async fn(page, render) {
    render()
    if opts.pdf_outlines is Some(_) && rendered.outline is Some(outline) {
      outline_data = page.evaluate(outline_resolver_expression(outline))
    }
    page.evaluate("document.fonts.ready.then(() => true)") |> ignore
    decode_base64_result(
      page.call("Page.printToPDF", params={
        "printBackground": true,
        "preferCSSPageSize": true,
        "paperWidth": Json::number(width / 96.0),
        "paperHeight": Json::number(height / 96.0),
        "marginTop": 0,
        "marginBottom": 0,
        "marginLeft": 0,
        "marginRight": 0,
        "generateTaggedPDF": true,
      }),
    )
  })
  if !postprocess {
    return pdf
  }
  postprocess_pdf(pdf, rendered, opts, outline_data)
}

///|
/// `convertFileToImage`: one image per page with `pages`, otherwise the
/// first slide only.
async fn Job::convert_to_images(
  self : Job,
  file : InputFile,
  markdown : String,
  ty : ImageType,
  pages~ : Bool,
  scale~ : Double,
) -> (Rendered, Array[Bytes]) {
  let opts = self.browser_convert.unwrap_or(self.browser_defaults)
  let (html, rendered) = self.render_printable(file, markdown)
  let (width, height) = rendered.size
  let images = self.with_page(file, html, async fn(page, render) {
    page.call("Emulation.setDeviceMetricsOverride", params={
      "width": Json::number(width),
      "height": Json::number(height),
      "deviceScaleFactor": Json::number(scale),
      "mobile": false,
    })
    |> ignore
    render()
    page.add_style(":root,body { scrollbar-width:none !important; }")
    page.call("Emulation.setEmulatedMedia", params={ "media": "print" })
    |> ignore
    if ty is Png {
      // Enable transparency
      page.add_style(":root,body { background:transparent !important; }")
      page.call("Emulation.setDefaultBackgroundColorOverride", params={
        "color": { "r": 0, "g": 0, "b": 0, "a": 0 },
      })
      |> ignore
    }
    let screenshot = async fn(page_number : Int32) -> Bytes {
      let params : Map[String, Json] = {
        "format": Json::string(if ty is Png { "png" } else { "jpeg" }),
        "clip": {
          "x": 0,
          "y": Json::number((page_number - 1).to_double() * height),
          "width": Json::number(width),
          "height": Json::number(height),
          "scale": 1,
        },
        "captureBeyondViewport": true,
        "fromSurface": true,
      }
      if ty is Jpeg {
        params["quality"] = Json::number(opts.jpeg_quality.to_double())
      }
      decode_base64_result(
        page.call("Page.captureScreenshot", params=Json::object(params)),
      )
    }
    let images = []
    let count = if pages { rendered.length.max(1) } else { 1 }
    for i in 1..<=count {
      images.push(screenshot(i))
    }
    images
  })
  (rendered, images)
}

///|
/// Converts `file` with the browser: (extension, outputs, per-page outputs).
async fn Job::browser_outputs(
  self : Job,
  file : InputFile,
  markdown : String,
) -> (String, Array[Bytes], Bool) {
  let opts = self.browser_convert.unwrap_or(self.browser_defaults)
  match opts.output {
    Pdf => ("pdf", [self.convert_to_pdf(file, markdown)], false)
    Image(ty, pages~) => {
      let (_, images) = self.convert_to_images(
        file,
        markdown,
        ty,
        pages~,
        scale=opts.image_scale.unwrap_or(1.0),
      )
      (if ty is Png { "png" } else { "jpeg" }, images, pages)
    }
    Pptx => ("pptx", [self.convert_to_pptx(file, markdown)], false)
  }
}

///|
/// Converts `file` with the browser and writes the outputs.
async fn Job::convert_file_with_browser(
  self : Job,
  file : InputFile,
  markdown : String,
) -> String? {
  let input_name = self.input_name(file)
  let (ext, data, pages) = self.browser_outputs(file, markdown)
  let target = output_for(self.cwd, file, self.output, ext)
  let mut last = None
  for i, bytes in data {
    match target {
      ToStdout => {
        @stdio.stdout.write(bytes) catch {
          _ => ()
        }
        info("\{input_name} => <stdout>")
      }
      ToFile(out) => {
        let out = path_resolve(self.cwd, out)
        let out = if pages { with_page(out, i + 1) } else { out }
        let dir = path_dirname(out)
        if path_dirname(dir) != dir {
          @fs.mkdir(dir, recursive=true, allow_existing=true)
        }
        @fs.write_binary(out, bytes)
        info("\{input_name} => \{display_path(self.cwd, out)}")
        last = Some(out)
      }
    }
  }
  last
}
