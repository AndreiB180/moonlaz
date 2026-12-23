///|
/// Coding state of one field of a layered chunk that is not in the core item.
priv enum LayeredField {
  Rgb(ChannelField[Rgb, RgbModels])
  Nir(ChannelField[Nir, NirModels])
  Wave(ChannelField[Wavepacket, WavepacketModels])
  Extra(ChannelField[ExtraByte, @coder.SymbolModel])
}

///|
fn[C : @coder.Coder] LayeredField::code(
  self : LayeredField,
  layer : Layer[C],
  channel : Int32,
  record : FixedArray[Byte],
  at : Int32,
) -> Unit {
  match self {
    Rgb(field) =>
      field.code(layer, channel, record, at, (models, coder, last, now) => {
        models.code(coder, last.0, now.0)
      })
    Nir(field) =>
      field.code(layer, channel, record, at, (models, coder, last, now) => {
        models.code(coder, last, now)
      })
    Wave(field) =>
      field.code(layer, channel, record, at, (models, coder, last, now) => {
        models.code(coder, last, now)
      })
    Extra(field) => field.code(layer, channel, record, at, code_extra_byte)
  }
}

///|
/// The part of a layered chunk that is the same in both directions.
priv struct LayeredChunk[C] {
  /// The layers of the core item, followed by one per field of `others`.
  layers : Array[Layer[C]]
  core : Point14Field
  /// Fields with their places in the record.
  others : Array[(Int32, LayeredField)]
}

///|
/// Which fields the layers of a record belong to, in the order of the file.
fn layer_fields(layout : Layout) -> Array[Field?] {
  let fields = Array::makei(CORE_LAYERS, core_field)
  for item in layout.items {
    match item.kind {
      Rgb14 => fields.push(Some(Rgb))
      RgbNir14 => {
        fields.push(Some(Rgb))
        fields.push(Some(Nir))
      }
      WavePacket14 => fields.push(Some(WavePacket))
      Byte14(count) =>
        for _ in 0..<count {
          fields.push(Some(ExtraBytes))
        }
      _ => ()
    }
  }
  fields
}

///|
/// Starts with the first point of a chunk, which is stored as it is.
fn[C : @coder.Coder] LayeredChunk::new(
  layout : Layout,
  layers : Array[Layer[C]],
  record : FixedArray[Byte],
  at : Int32,
) -> LayeredChunk[C] {
  let for_decoding = C::decodes()
  let core = Point14Field::new(
    record,
    at,
    layout.items[0].version,
    for_decoding~,
  )
  let first = { record, at, channel: core.channel, }
  let others : Array[(Int32, LayeredField)] = []
  let mut offset = 0
  for item in layout.items {
    let version = item.version
    if item.kind is (Rgb14 | RgbNir14) {
      let new_models = () => RgbModels::RgbModels(for_decoding~)
      let rgb = ChannelField::new(first, offset, version, new_models)
      others.push((offset, Rgb(rgb)))
    }
    if item.kind is RgbNir14 {
      let new_models = () => NirModels::NirModels(for_decoding~)
      let nir = ChannelField::new(first, offset + 6, version, new_models)
      others.push((offset + 6, Nir(nir)))
    }
    if item.kind is WavePacket14 {
      let new_models = () => WavepacketModels::WavepacketModels(for_decoding~)
      let wave = ChannelField::new(first, offset, version, new_models)
      others.push((offset, Wave(wave)))
    }
    if item.kind is Byte14(count) {
      let new_models = () => @coder.SymbolModel::SymbolModel(256, for_decoding~)
      for place in offset..<(offset + count) {
        let byte = ChannelField::new(first, place, version, new_models)
        others.push((place, Extra(byte)))
      }
    }
    offset += item.kind.size()
  }
  { layers, core, others, }
}

///|
fn[C : @coder.Coder] LayeredChunk::code(
  self : LayeredChunk[C],
  record : FixedArray[Byte],
  at : Int32,
) -> Unit {
  let channel = self.core.code(self.layers[:CORE_LAYERS], record, at)
  for i, other in self.others {
    let (place, field) = other
    field.code(self.layers[CORE_LAYERS + i], channel, record, at + place)
  }
}
