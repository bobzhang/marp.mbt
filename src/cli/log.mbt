///|
/// `cli.info`: messages go to stderr like marp-cli.
pub fn info(message : String) -> Unit {
  eprint("[  INFO ] \{message}")
}

///|
pub fn warn(message : String) -> Unit {
  eprint("[  WARN ] \{message}")
}

///|
pub fn error(message : String) -> Unit {
  eprint("[ ERROR ] \{message}")
}

///|
fn eprint(line : String) -> Unit {
  // There is no synchronous stderr in core; buffer messages for `run`.
  log_buffer.push(line)
}

///|
let log_buffer : Array[String] = []
