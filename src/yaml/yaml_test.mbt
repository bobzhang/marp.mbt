///|
fn fs(s : String) -> String {
  try @yaml.load_failsafe(s) catch {
    _ => "ERR"
  } noraise {
    j => j.stringify()
  }
}

///|
test "failsafe schema keeps scalars as strings" {
  inspect(fs("This is a note"), content="\"This is a note\"")
  inspect(fs("theme: gaia"), content="{\"theme\":\"gaia\"}")
  inspect(fs("paginate: true"), content="{\"paginate\":\"true\"}")
  inspect(
    fs("headingDivider: [1, 2]"),
    content="{\"headingDivider\":[\"1\",\"2\"]}",
  )
  inspect(fs("class:\n  - a\n  - b"), content="{\"class\":[\"a\",\"b\"]}")
  inspect(fs("key:"), content="{\"key\":null}")
  inspect(fs("n: ~"), content="{\"n\":\"~\"}")
  inspect(fs("header: \"**bold**\""), content="{\"header\":\"**bold**\"}")
  inspect(fs("a: b: c"), content="ERR")
  inspect(fs("a: 1\na: 2"), content="ERR")
  inspect(fs(""), content="null")
  inspect(fs("x: &a v\ny: *a"), content="{\"x\":\"v\",\"y\":\"v\"}")
}

///|
test "core schema resolves types" {
  inspect(
    @yaml.load("allowLocalFiles: true\nparallel: 5\nn: ~\nimageScale: 1.5").stringify(),
    content="{\"allowLocalFiles\":true,\"parallel\":5,\"n\":null,\"imageScale\":1.5}",
  )
}
