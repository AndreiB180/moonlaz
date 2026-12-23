///|
/// Items of a pointwise chunk with their places in the record. All share a code.
priv struct PointwiseChunk[C] {
  coder : C
  items : Array[(Int32, PointwiseItem)]
  /// Scratch space for colors.
  rgb : FixedArray[Int32]
}

///|
/// Starts with the first point of a chunk, which is stored as it is.
fn[C : @coder.Coder] PointwiseChunk::new(
  layout : Layout,
  coder : C,
  record : FixedArray[Byte],
  at : Int32,
) -> PointwiseChunk[C] {
  let items = []
  let mut offset = 0
  for item in layout.items {
    let state = PointwiseItem::new(item, for_decoding=C::decodes())
    state.start(record, at + offset)
    items.push((offset, state))
    offset += item.kind.size()
  }
  { coder, items, rgb: FixedArray::make(3, 0), }
}

///|
fn[C : @coder.Coder] PointwiseChunk::code(
  self : PointwiseChunk[C],
  record : FixedArray[Byte],
  at : Int32,
) -> Unit {
  for item in self.items {
    let (offset, state) = item
    state.code(self.coder, record, at + offset, self.rgb)
  }
}

///|
priv enum Chunk[C] {
  Pointwise(PointwiseChunk[C])
  Layered(LayeredChunk[C])
}

///|
fn[C : @coder.Coder] Chunk::code(
  self : Chunk[C],
  record : FixedArray[Byte],
  at : Int32,
) -> Unit {
  match self {
    Pointwise(chunk) => chunk.code(record, at)
    Layered(chunk) => chunk.code(record, at)
  }
}

///|
/// Compresses one chunk: a run of points that can be decoded without the others.
struct ChunkEncoder {
  chunk : Chunk[@coder.Encoder]
  out : @coder.ByteSink
  mut count : UInt32
}

///|
/// Starts a chunk at the end of `out` with the point at `record[at]`.
pub fn ChunkEncoder::ChunkEncoder(
  layout : Layout,
  out : @coder.ByteSink,
  record : FixedArray[Byte],
  at : Int32,
) -> ChunkEncoder {
  out.push_bytes(record, at, layout.record_size)
  let chunk : Chunk[@coder.Encoder] = if layout.layered {
    let layers = layer_fields(layout).mapi((i, _) => {
      let coder = @coder.Encoder(ByteSink())
      // the original always stores the coordinates
      { coder, active: i == RETURNS_XY || i == HEIGHT, }
    })
    Layered(LayeredChunk::new(layout, layers, record, at))
  } else {
    Pointwise(PointwiseChunk::new(layout, @coder.Encoder(out), record, at))
  }
  { chunk, out, count: 1, }
}

///|
/// Adds the point at `record[at]`.
pub fn ChunkEncoder::write(
  self : ChunkEncoder,
  record : FixedArray[Byte],
  at : Int32,
) -> Unit {
  self.chunk.code(record, at)
  self.count += 1
}

///|
/// Number of points so far.
pub fn ChunkEncoder::count(self : ChunkEncoder) -> UInt32 {
  self.count
}

///|
/// Completes the chunk.
pub fn ChunkEncoder::finish(self : ChunkEncoder) -> Unit {
  match self.chunk {
    Pointwise({ coder, .. }) => coder.finish()
    Layered({ layers, .. }) => {
      let out = self.out
      out.push_uint32(self.count)
      for layer in layers {
        if layer.active {
          layer.coder.finish()
          out.push_uint32(layer.coder.sink().length().reinterpret_as_uint())
        } else {
          out.push_uint32(0)
        }
      }
      for layer in layers {
        if layer.active {
          out.push_sink(layer.coder.sink())
        }
      }
    }
  }
}

///|
/// Decompresses one chunk.
struct ChunkDecoder {
  /// `None` if the data ends before the first code.
  chunk : Chunk[@coder.Decoder]?
  /// Number of points and end of a layered chunk.
  known : (UInt32, Int32)?
  fault : @coder.FaultFlag
}

///|
/// Starts reading a chunk at `data[position]` and stores its first point at
/// `record[at]`. Of layered chunks only the fields are decoded that `selects`
/// approves; the others keep the value of the first point.
pub fn ChunkDecoder::ChunkDecoder(
  layout : Layout,
  data : BytesView,
  position : Int32,
  record : FixedArray[Byte],
  at : Int32,
  selects~ : (Field) -> Bool,
) -> ChunkDecoder {
  let fault = @coder.FaultFlag()
  let start = position + layout.record_size
  guard position >= 0 && start >= 0 && start <= data.length() else {
    fault.set(Exhausted)
    return { chunk: None, known: None, fault, }
  }
  record.blit_from_bytesview(at, data[position:start])
  if !layout.layered {
    let coder = @coder.Decoder(data, start, fault)
    let chunk = PointwiseChunk::new(layout, coder, record, at)
    return { chunk: Some(Pointwise(chunk)), known: None, fault, }
  }
  guard read_layers(layout, data, start, fault, selects) is Some(found) else {
    fault.set(Exhausted)
    return { chunk: None, known: None, fault, }
  }
  let (layers, count, end) = found
  let chunk = LayeredChunk::new(layout, layers, record, at)
  { chunk: Some(Layered(chunk)), known: Some((count, end)), fault, }
}

///|
/// Finds the layers of a chunk whose first point ends at `start`. Returns them with
/// the number of points and the end of the chunk, or nothing if the data is too
/// short.
fn read_layers(
  layout : Layout,
  data : BytesView,
  start : Int32,
  fault : @coder.FaultFlag,
  selects : (Field) -> Bool,
) -> (Array[Layer[@coder.Decoder]], UInt32, Int32)? {
  let fields = layer_fields(layout)
  let mut end = start + 4 * (1 + fields.length())
  guard end <= data.length() else { return None }
  let sizes = data[start + 4:end]
  let layers = []
  for i, field in fields {
    let size = sizes.unsafe_read_uint32_le(4 * i)
    guard size <= (data.length() - end).reinterpret_as_uint() else {
      return None
    }
    let next = end + size.reinterpret_as_int()
    let active = match field {
      None => true
      Some(field) => size > 0 && selects(field)
    }
    let coder = if active {
      @coder.Decoder(data[end:next], 0, fault)
    } else {
      @coder.Decoder::empty(fault)
    }
    layers.push({ coder, active, })
    end = next
  }
  Some((layers, data[start:].unsafe_read_uint32_le(0), end))
}

///|
/// Decodes the next point to `record[at]`. The caller has to know the number of
/// points, and should look at `fault` afterwards.
pub fn ChunkDecoder::read(
  self : ChunkDecoder,
  record : FixedArray[Byte],
  at : Int32,
) -> Unit {
  if self.chunk is Some(chunk) {
    chunk.code(record, at)
  }
}

///|
/// What is wrong with the data, if anything.
pub fn ChunkDecoder::fault(self : ChunkDecoder) -> @coder.Fault? {
  self.fault.get()
}

///|
/// Number of points according to the chunk. Only layered chunks tell.
pub fn ChunkDecoder::count(self : ChunkDecoder) -> UInt32? {
  self.known.map(known => known.0)
}

///|
/// Index of the first byte after the chunk, once all points were read.
pub fn ChunkDecoder::end(self : ChunkDecoder) -> Int32 {
  match (self.known, self.chunk) {
    (Some((_, end)), _) => end
    (_, Some(Pointwise({ coder, .. }))) => coder.position()
    _ => 0
  }
}
