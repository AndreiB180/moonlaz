///|
/// Reads a file. This takes a while and is done by a worker, which gets the results
/// through the functions `done` and `failed` and passes them on to the page.
///
/// `now` gives the time in milliseconds.
#export_name("load")
pub fn load(
  data : Bytes,
  limit : Int32,
  now : () -> Double,
  progress : (Double) -> Unit,
  done : (String, Bytes) -> Unit,
  failed : (String) -> Unit,
) -> Unit {
  let cloud = @cloud.load(data, limit~, clock=() => now() / 1000, progress~) catch {
    problem => {
      failed(as_text(problem))
      return
    }
  }
  done(as_text(cloud.report), cloud.points)
}

///|
#export_name("unreadable")
pub fn unreadable() -> String {
  as_text((Unreadable : @cloud.Problem))
}

///|
#export_name("outOfMemory")
pub fn out_of_memory() -> String {
  as_text((OutOfMemory : @cloud.Problem))
}

///|
#export_name("noGraphics")
pub fn no_graphics() -> String {
  as_text((NoGraphics : @cloud.Problem))
}

///|
/// The problem with a file of so many bytes, or `undefined` if there is none.
#export_name("tooBig")
pub fn too_big(size : Double) -> String? {
  if size > 2147483647 {
    Some(as_text((TooBig(size) : @cloud.Problem)))
  } else {
    None
  }
}

///|
/// Values cross the border to JavaScript as JSON, or as numbers, strings and bytes.
fn[T : ToJson] as_text(value : T) -> String {
  value.to_json().stringify()
}
