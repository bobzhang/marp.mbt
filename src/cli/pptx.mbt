// PPTX conversion (`convertFileToPPTX`): every slide is rendered into a PNG
// image and placed on a slide of the same size, with presenter notes.

///|
/// `convertFileToPPTX`.
async fn Job::convert_to_pptx(
  self : Job,
  file : InputFile,
  markdown : String,
) -> Bytes {
  let opts = self.browser_convert.unwrap_or(self.browser_defaults)
  let (rendered, images) = self.convert_to_images(
    file,
    markdown,
    Png,
    pages=true,
    scale=opts.image_scale.unwrap_or(2.0),
  )
  build_pptx(rendered, images)
}

///|
fn px_to_emu(px : Double) -> @units.Emu {
  @units.Emu(
    // 1px = 1/96 inch = 9525 EMU
    (px * 9525.0).round().to_int64(),
  )
}

///|
fn build_pptx(
  rendered : Rendered,
  images : Array[Bytes],
) -> Bytes raise CliError {
  let result = try {
    let prs = @presentation.Presentation::new()
    let (width, height) = rendered.size
    let cx = px_to_emu(width)
    let cy = px_to_emu(height)
    prs.set_slide_size_mut(Custom(cx, cy))
    let meta = rendered.meta
    let mut props = prs
      .core_properties()
      .with_author(
        match meta.author {
          Some(a) if a != "" => a
          _ => created_by_marp
        },
      )
    if meta.title is Some(t) && t != "" {
      props = props.with_title(t)
    }
    if meta.description is Some(d) && d != "" {
      props = props.with_subject(d)
    }
    prs.set_core_properties_mut(props)
    prs.set_app_properties_mut(
      @presentation.AppProperties::new().with_company(created_by_marp),
    )
    for i, image in images {
      prs.add_blank_typed_slide_mut().finish_mut() |> ignore
      prs.add_picture_mut(
        i,
        FixedArray::from_iter(image.iter()),
        x=@units.Emu(0L),
        y=@units.Emu(0L),
        cx~,
        cy~,
      )
      let notes = match rendered.comments.get(i) {
        Some(c) => c.join("\n\n")
        None => ""
      }
      if notes != "" {
        prs.set_notes_mut(i, notes)
      }
    }
    Bytes::from_iter(prs.save().iter())
  } catch {
    e => raise CliError("Failed to generate PPTX: \{e}", code=1)
  }
  result
}
