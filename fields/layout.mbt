///|
/// The order of the items in a point record, checked to be decodable.
struct Layout {
  items : Array[Item]
  layered : Bool
  record_size : Int32
}

///|
/// Why a list of items is not a `Layout`.
#derive(Debug)
pub(all) suberror LayoutError {
  /// There is no such version of this item.
  UnsupportedItem(Item)
  /// The items of a record are neither all pointwise nor all layered with the core
  /// item in front.
  InvalidCombination
}

///|
/// Checks a list of items.
pub fn Layout::Layout(items : ArrayView[Item]) -> Layout raise LayoutError {
  let layered = items is [{ kind: Point14, .. }, ..]
  let mut record_size = 0
  for i, item in items {
    let supported = match item.kind {
      Point10 | GpsTime | Rgb12 | WavePacket13 | Byte(_) =>
        item.version is (1 | 2)
      Point14 | Rgb14 | RgbNir14 | WavePacket14 | Byte14(_) =>
        item.version is (3 | 4)
    }
    guard supported && item.kind.size() > 0 else { raise UnsupportedItem(item) }
    guard (item.version >= 3) == layered &&
      (item.kind is Point14) == (layered && i == 0) else {
      raise InvalidCombination
    }
    record_size += item.kind.size()
  }
  guard record_size > 0 else { raise InvalidCombination }
  { items: items.to_owned(), layered, record_size, }
}

///|
/// The items in the order of the record.
pub fn Layout::items(self : Layout) -> ArrayView[Item] {
  self.items[:]
}

///|
/// Whether each field is a layer of its own, as in formats 6 to 10.
pub fn Layout::is_layered(self : Layout) -> Bool {
  self.layered
}

///|
/// Bytes per point.
pub fn Layout::record_size(self : Layout) -> Int32 {
  self.record_size
}
