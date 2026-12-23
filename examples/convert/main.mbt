///|
/// Compresses LAS files and decompresses LAZ files. The contents of the first file
/// of each pair decide which:
///
///     moon run examples/convert <from> <to> [<from> <to> ...]
///
/// Everything but the points and the laszip record is taken over as it is.
fn main {
  // what comes before the arguments depends on the backend
  let paths = @env.args().filter(argument => {
    argument.has_suffix(".las") || argument.has_suffix(".laz")
  })
  guard !paths.is_empty() && paths.length() % 2 == 0 else {
    println("usage: convert <from> <to>, names ending in .las or .laz")
    @env.exit(2)
  }
  let mut failed = false
  for i = 0; i < paths.length(); i = i + 2 {
    convert(paths[i], paths[i + 1]) catch {
      error => {
        println("\{paths[i]}: \{error}")
        failed = true
      }
    }
  }
  if failed {
    @env.exit(1)
  }
}

///|
fn convert(from : String, to : String) -> Unit raise {
  let data = @fs.read_file_to_bytes(from)
  let file = @las.LasFile::parse(data)
  let converted = if file.vlr is None { file.to_laz() } else { file.to_las() }
  @fs.write_bytes_to_file(to, converted)
  println(
    "\{to}: \{file.count} points of format \{file.format}, \{data.length()} -> \{converted.length()} bytes",
  )
}
