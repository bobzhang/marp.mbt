///|
/// `marp`: convert Markdown slide decks into HTML (marp-cli port).
async fn main {
  let argv = @env.args()
  // argv[0] is the program itself.
  let code = @cli.run(if argv.length() > 0 { argv[1:].to_owned() } else { [] })
  if code != 0 {
    @env.exit(code)
  }
}
