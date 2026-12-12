// PDF outlines and post-processing (metadata, outlines and notes
// annotations): engine/pdf/outline-plugin.ts, utils/pdf.ts and the part of
// `convertFileToPDF` that marp-cli does with pdf-lib.

///|
pub(all) struct OutlineHeading {
  level : Int32
  key : String
}

///|
pub(all) struct OutlinePage {
  page_number : Int32
  headings : Array[OutlineHeading]
}

///|
let pdf_outline_attr : String = "data-marp-cli-pdf-outline"

///|
/// `pdfOutlinePlugin`: marks headings with keys and collects them per page.
fn apply_pdf_outline_plugin(
  marpit : @marpit.Marpit,
  pages : Array[OutlinePage],
) -> Unit {
  marpit.rule_push("marp_cli_pdf_outline", fn(_, state) {
    if state.inline_mode {
      return
    }
    pages.clear()
    let mut current_page = -1
    let mut headings : Array[OutlineHeading] = []
    let mut heading_key = 0
    for token in state.tokens {
      if token.type_ == "marpit_slide_open" &&
        token.meta.marpit_slide is Some(n) {
        // Page index and page number may be different when modified by plugins.
        current_page = n
      }
      if token.meta.marpit_slide_element == Some(1) {
        headings = []
      } else if token.meta.marpit_slide_element == Some(-1) {
        pages.push({ page_number: current_page + 1, headings: headings.copy(), })
      } else if token.type_ == "heading_open" {
        let key = "pdf-outline:\{heading_key}"
        heading_key += 1
        match token.attrs.search_by(a => a.0 == pdf_outline_attr) {
          Some(i) => token.attrs[i] = (pdf_outline_attr, key)
          None => token.attrs.push((pdf_outline_attr, key))
        }
        headings.push({ key, level: token.markup.length(), })
      }
    }
  })
}

///|
/// `pptrOutlinePositionResolver`, evaluated in the page.
let outline_position_resolver : String =
  #|(headings, attr) => {
  #|  const getPosition = (el) => {
  #|    if (el instanceof HTMLElement) {
  #|      return [el.offsetLeft, el.offsetTop]
  #|    } else if (el instanceof SVGGraphicsElement) {
  #|      const bbox = el.getBBox()
  #|      return [bbox.x, bbox.y]
  #|    }
  #|    return undefined
  #|  }
  #|  const getInnerText = (node) => {
  #|    let text = ''
  #|    if (node.nodeType === Node.ELEMENT_NODE) {
  #|      const elm = node
  #|      const rect = elm.getBoundingClientRect()
  #|      const style = window.getComputedStyle(elm)
  #|      const visible = (rect.width > 0 || rect.height > 0) && style.visibility === 'visible'
  #|      if (visible) {
  #|        if (elm.tagName === 'AREA' || elm.tagName === 'IMG' || (elm.tagName === 'INPUT' && elm.getAttribute('type') === 'image')) {
  #|          text += elm.getAttribute('alt') ?? ''
  #|        }
  #|        if (elm.tagName === 'BR') {
  #|          text += '\n'
  #|        } else {
  #|          elm.childNodes.forEach((cNode) => { text += getInnerText(cNode) })
  #|          if (elm.tagName === 'P') text += '\n'
  #|          if (!style.display.startsWith('inline')) text += '\n'
  #|        }
  #|      }
  #|    } else if (node.nodeType === Node.TEXT_NODE) {
  #|      text += node.textContent ?? ''
  #|    }
  #|    return text
  #|  }
  #|  const normalizeDOMText = (text) => {
  #|    let normalized = text.replace(/[\t\n\r ]+/g, ' ')
  #|    if (normalized.charAt(0) === ' ') normalized = normalized.slice(1)
  #|    if (normalized.charAt(normalized.length - 1) === ' ') normalized = normalized.slice(0, -1)
  #|    return normalized
  #|  }
  #|  const positions = {}
  #|  for (const heading of headings) {
  #|    const elm = document.querySelector(`[${attr}="${heading.key}"]`)
  #|    if (elm) {
  #|      let position = undefined
  #|      let current = elm
  #|      while (current && current.getAttribute('data-marpit-svg') == null) {
  #|        const pos = getPosition(current)
  #|        if (position) {
  #|          if (pos) {
  #|            position[0] += pos[0]
  #|            position[1] += pos[1]
  #|          }
  #|        } else {
  #|          position = pos
  #|        }
  #|        current = current.parentElement
  #|      }
  #|      positions[heading.key] = position ? [...position, normalizeDOMText(getInnerText(elm))] : undefined
  #|    }
  #|  }
  #|  return positions
  #|}

///|
/// The expression that resolves heading positions of `outline`.
fn outline_resolver_expression(outline : Array[OutlinePage]) -> String {
  let headings : Array[Json] = []
  for page in outline {
    for h in page.headings {
      headings.push({
        "level": Json::number(h.level.to_double()),
        "key": Json::string(h.key),
      })
    }
  }
  "(\{outline_position_resolver})(\{Json::array(headings).stringify()}, \{Json::string(pdf_outline_attr).stringify()})"
}

///|
priv enum OutlineTo {
  ToPage(Int32)
  ToPosition(Int32, Double, Double)
}

///|
priv struct PdfOutline {
  title : String
  to : OutlineTo
  bold : Bool
  children : Array[PdfOutline]
  open : Bool
}

///|
/// `generatePDFOutlines`.
fn generate_pdf_outlines(
  pages : Array[OutlinePage],
  use_pages~ : Bool,
  use_headings~ : Bool,
  data : Json,
  size : (Double, Double),
) -> Array[PdfOutline] {
  let outlines : Array[PdfOutline] = []
  // [children, level]
  let targets : Array[(Array[PdfOutline], Double)] = [
    (outlines, @double.neg_infinity),
  ]
  let push = (outline : PdfOutline, level : Double) => {
    while targets[0].1 >= level {
      targets.remove(0) |> ignore
    }
    targets[0].0.push(outline)
    targets.insert(0, (outline.children, level))
  }
  for i, page in pages {
    if use_pages {
      push(
        {
          title: "Page \{page.page_number}",
          to: ToPage(i),
          bold: true,
          children: [],
          open: true,
        },
        -1.0,
      )
    }
    if use_headings && !(data is Null) {
      for heading in page.headings {
        let d = match data {
          Object(m) => m.get(heading.key)
          _ => None
        }
        let (title, to) = match d {
          Some([Number(x, ..), Number(y, ..), String(text)]) =>
            (text, ToPosition(i, x / size.0, 1.0 - y / size.1))
          _ => ("", ToPage(i))
        }
        push(
          { title, to, bold: false, children: [], open: true, },
          heading.level.to_double(),
        )
      }
    }
  }
  outlines
}

///|
fn opening_count(outlines : Array[PdfOutline]) -> Int32 {
  let mut count = 0
  for o in outlines {
    count += 1
    if o.open {
      count += opening_count(o.children)
    }
  }
  count
}

///|
fn pdf_name(s : String) -> @pdfcore.PdfName {
  @pdfcore.pdf_name_of_bytes(@utf8.encode("/" + s))
}

///|
/// `PDFHexString.fromText`: UTF-16BE with a byte order mark.
fn pdf_text(s : String) -> @pdfsyntax.PdfObject {
  let buf = Buffer()
  buf.write_byte(b'\xFE')
  buf.write_byte(b'\xFF')
  for i in 0..<s.length() {
    let c = s.code_unit_at(i).to_int()
    buf.write_byte((c >> 8).to_byte())
    buf.write_byte((c & 0xFF).to_byte())
  }
  @pdfsyntax.PdfString(buf.to_bytes())
}

///|
fn pdf_dict(
  entries : Array[(String, @pdfsyntax.PdfObject)],
) -> @pdfsyntax.PdfObject {
  @pdfsyntax.PdfDictionary(entries.map(e => (pdf_name(e.0), e.1)))
}

///|
fn pdf_num(n : Double) -> @pdfsyntax.PdfObject {
  if n == n.floor() && n.abs() < 1.0e9 {
    @pdfsyntax.PdfInteger(n.to_int())
  } else {
    @pdfsyntax.PdfReal(n)
  }
}

///|
/// Sets `key` of a dictionary object, replacing any existing entry.
fn dict_set(
  dict : @pdfsyntax.PdfObject,
  key : String,
  value : @pdfsyntax.PdfObject,
) -> @pdfsyntax.PdfObject {
  let name = pdf_name(key)
  match dict {
    @pdfsyntax.PdfDictionary(entries) => {
      let out = entries.filter(e => e.0 != name)
      out.push((name, value))
      @pdfsyntax.PdfDictionary(out)
    }
    _ => @pdfsyntax.PdfDictionary([(name, value)])
  }
}

///|
fn dict_get(dict : @pdfsyntax.PdfObject, key : String) -> @pdfsyntax.PdfObject? {
  let name = pdf_name(key)
  match dict {
    @pdfsyntax.PdfDictionary(entries) =>
      for e in entries {
        if e.0 == name {
          break Some(e.1)
        }
      } nobreak {
        None
      }
    _ => None
  }
}

///|
/// `D:YYYYMMDDHHmmSSZ` (pdf-lib `formatDate`) of a Unix time in ms.
fn pdf_date(ms : Int64) -> String {
  let secs = ms / 1000L
  let days = secs / 86400L
  let rem = secs % 86400L
  // civil_from_days (Howard Hinnant)
  let z = days + 719468L
  let era = (if z >= 0L { z } else { z - 146096L }) / 146097L
  let doe = z - era * 146097L
  let yoe = (doe - doe / 1460L + doe / 36524L - doe / 146096L) / 365L
  let doy = doe - (365L * yoe + yoe / 4L - yoe / 100L)
  let mp = (5L * doy + 2L) / 153L
  let d = doy - (153L * mp + 2L) / 5L + 1L
  let m = if mp < 10L { mp + 3L } else { mp - 9L }
  let y = yoe + era * 400L + (if m <= 2L { 1L } else { 0L })
  let p2 = (n : Int64) => {
    let s = n.to_string()
    if s.length() < 2 {
      "0" + s
    } else {
      s
    }
  }
  "D:\{y}\{p2(m)}\{p2(d)}\{p2(rem / 3600L)}\{p2(rem % 3600L / 60L)}\{p2(rem % 60L)}Z"
}

///|
let created_by_marp : String = "Created by Marp"

///|
/// Applies metadata, outlines and notes annotations to the browser's PDF.
fn postprocess_pdf(
  pdf : Bytes,
  rendered : Rendered,
  opts : BrowserConvertOptions,
  outline_data : Json,
) -> Bytes raise CliError {
  let result = try {
    let doc = @pdflite.pdf_read_document_from_bytes(pdf)
    let page_refs = @pdflite.pdf_page_reference_numbers(doc)
    // Metadata
    let date = @pdfsyntax.PdfString(
      @utf8.encode(pdf_date(@env.now().reinterpret_as_int64())),
    )
    let info_ref = match dict_get(doc.trailer_dict, "Info") {
      Some(@pdfsyntax.PdfIndirect(n)) => Some(n)
      _ => None
    }
    let entries = [
      ("Creator", pdf_text(created_by_marp)),
      ("Producer", pdf_text(created_by_marp)),
      ("CreationDate", date),
      ("ModDate", date),
    ]
    let meta = rendered.meta
    if meta.title is Some(t) && t != "" {
      entries.push(("Title", pdf_text(t)))
    }
    if meta.description is Some(t) && t != "" {
      entries.push(("Subject", pdf_text(t)))
    }
    if meta.author is Some(t) && t != "" {
      entries.push(("Author", pdf_text(t)))
    }
    if meta.keywords is Some(k) && k.length() > 0 {
      entries.push(("Keywords", pdf_text(k.join("; "))))
    }
    match info_ref {
      Some(n) => {
        let mut info = doc.lookup_object_or_null(n)
        for e in entries {
          info = dict_set(info, e.0, e.1)
        }
        doc.add_object_given_number(n, info)
      }
      None =>
        for e in entries {
          doc.set_info_entry(pdf_name(e.0), e.1, 0) |> ignore
        }
    }
    // Outlines
    if opts.pdf_outlines is Some((use_pages, use_headings)) &&
      rendered.outline is Some(outline) {
      let outlines = generate_pdf_outlines(
        outline,
        use_pages~,
        use_headings~,
        outline_data,
        rendered.size,
      )
      set_outline(doc, page_refs, outlines)
    }
    // Notes
    if opts.pdf_notes {
      for i, page_ref in page_refs {
        let notes = match rendered.comments.get(i) {
          Some(c) => c.join("\n\n")
          None => ""
        }
        if notes == "" {
          continue
        }
        let entries = [
          ("Type", @pdfsyntax.PdfNameObject(pdf_name("Annot"))),
          ("Subtype", @pdfsyntax.PdfNameObject(pdf_name("Text"))),
          (
            "Rect",
            @pdfsyntax.PdfArray([
              pdf_num(0),
              pdf_num(20),
              pdf_num(20),
              pdf_num(20),
            ]),
          ),
          ("Contents", pdf_text(notes)),
        ]
        if meta.author is Some(a) && a != "" {
          entries.push(("T", pdf_text(a)))
        }
        entries.push(("Name", @pdfsyntax.PdfNameObject(pdf_name("Note"))))
        entries.push(("Subj", @pdfsyntax.PdfString(@utf8.encode("Note"))))
        entries.push(
          ("C", @pdfsyntax.PdfArray([pdf_num(1), pdf_num(0.92), pdf_num(0.42)])),
        )
        entries.push(("CA", pdf_num(0.25)))
        let annot = doc.add_object(pdf_dict(entries))
        let page = doc.lookup_object_or_null(page_ref)
        let annots = match dict_get(page, "Annots") {
          Some(@pdfsyntax.PdfArray(a)) => a.copy()
          Some(@pdfsyntax.PdfIndirect(n)) =>
            match doc.lookup_object_or_null(n) {
              @pdfsyntax.PdfArray(a) => a.copy()
              _ => []
            }
          _ => []
        }
        annots.push(@pdfsyntax.PdfIndirect(annot))
        doc.add_object_given_number(
          page_ref,
          dict_set(page, "Annots", @pdfsyntax.PdfArray(annots)),
        )
      }
    }
    @pdflite.pdf_write_document_with_compressed_xref_stream(doc)
  } catch {
    e => raise CliError("Failed to post-process PDF: \{e}", code=1)
  }
  result
}

///|
/// `setOutline` (utils/pdf.ts).
fn set_outline(
  doc : @pdflite.PdfDocument,
  page_refs : Array[Int32],
  outlines : Array[PdfOutline],
) -> Unit raise {
  let root_ref = doc.add_object(@pdfsyntax.PdfNull)
  let page_size = (index : Int32) => {
    let page = doc.lookup_object_or_null(page_refs[index])
    match dict_get(page, "MediaBox") {
      Some(@pdfsyntax.PdfArray([x0, y0, x1, y1])) => {
        let num = (o : @pdfsyntax.PdfObject) => {
          match o {
            @pdfsyntax.PdfInteger(i) => i.to_double()
            @pdfsyntax.PdfReal(r) | @pdfsyntax.PdfExactReal(r) => r
            _ => 0.0
          }
        }
        (num(x1) - num(x0), num(y1) - num(y0))
      }
      _ => (0.0, 0.0)
    }
  }
  fn create(items : Array[PdfOutline], parent : Int32) -> Array[Int32] raise {
    let refs = items.map(_ => doc.add_object(@pdfsyntax.PdfNull))
    for i, outline in items {
      let entries = [
        ("Title", pdf_text(outline.title)),
        ("Parent", @pdfsyntax.PdfIndirect(parent)),
      ]
      if i > 0 {
        entries.push(("Prev", @pdfsyntax.PdfIndirect(refs[i - 1])))
      }
      if i < items.length() - 1 {
        entries.push(("Next", @pdfsyntax.PdfIndirect(refs[i + 1])))
      }
      if outline.children.length() > 0 {
        let child_refs = create(outline.children, refs[i])
        entries.push(("First", @pdfsyntax.PdfIndirect(child_refs[0])))
        entries.push(
          ("Last", @pdfsyntax.PdfIndirect(child_refs[child_refs.length() - 1])),
        )
        let count = opening_count(outline.children)
        entries.push(
          (
            "Count",
            pdf_num((if outline.open { count } else { -count }).to_double()),
          ),
        )
      }
      match outline.to {
        ToPage(p) =>
          entries.push(
            (
              "Dest",
              @pdfsyntax.PdfArray([
                @pdfsyntax.PdfIndirect(page_refs[p]),
                @pdfsyntax.PdfNameObject(pdf_name("Fit")),
              ]),
            ),
          )
        ToPosition(p, x, y) => {
          let (w, h) = page_size(p)
          entries.push(
            (
              "Dest",
              @pdfsyntax.PdfArray([
                @pdfsyntax.PdfIndirect(page_refs[p]),
                @pdfsyntax.PdfNameObject(pdf_name("XYZ")),
                @pdfsyntax.PdfReal(w * x),
                @pdfsyntax.PdfReal(h * y),
                @pdfsyntax.PdfNull,
              ]),
            ),
          )
        }
      }
      entries.push(("F", pdf_num(if outline.bold { 2 } else { 0 })))
      doc.add_object_given_number(refs[i], pdf_dict(entries))
    }
    refs
  }

  let refs = create(outlines, root_ref)
  let count = opening_count(outlines)
  let root = [("Type", @pdfsyntax.PdfNameObject(pdf_name("Outlines")))]
  if count > 0 {
    root.push(("First", @pdfsyntax.PdfIndirect(refs[0])))
    root.push(("Last", @pdfsyntax.PdfIndirect(refs[refs.length() - 1])))
  }
  root.push(("Count", pdf_num(count.to_double())))
  doc.add_object_given_number(root_ref, pdf_dict(root))
  let catalog = doc.lookup_object_or_null(doc.root)
  doc.add_object_given_number(
    doc.root,
    dict_set(catalog, "Outlines", @pdfsyntax.PdfIndirect(root_ref)),
  )
}
