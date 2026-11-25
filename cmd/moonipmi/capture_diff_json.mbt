///|
#derive(ToJson)
priv struct CaptureDiffRowJson {
  record_id : Int32
  record_type : Int32
  raw_hex : String
}

///|
#derive(ToJson)
priv struct CaptureDiffJson {
  schema : String
  scope : String
  capture_kind : String
  exact_matches : Int32
  only_before : Array[CaptureDiffRowJson]
  only_after : Array[CaptureDiffRowJson]
}

///|
fn capture_diff_json_row(
  id : Int32,
  kind : Int32,
  raw : Bytes,
) -> CaptureDiffRowJson {
  {
    record_id: id,
    record_type: kind,
    raw_hex: [ for byte_ in raw => byte_.to_hex() ].join(""),
  }
}

///|
fn capture_diff_json(
  kind : String,
  same : Int32,
  before : Array[CaptureDiffRowJson],
  after : Array[CaptureDiffRowJson],
) -> String {
  let value : CaptureDiffJson = {
    schema: "moonipmi.saved-record-diff/v1",
    scope: "exact_record_bytes_only",
    capture_kind: kind,
    exact_matches: same,
    only_before: before,
    only_after: after,
  }
  @json.ToJson::to_json(value).stringify() + "\n"
}

///|
#derive(ToJson)
priv struct FruIdentityFieldDiffJson {
  status : String
  before : Json
  after : Json
}

///|
#derive(ToJson)
priv struct FruIdentityDiffJson {
  schema : String
  scope : String
  product_serial : FruIdentityFieldDiffJson
  product_asset_tag : FruIdentityFieldDiffJson
}

///|
fn fru_identity_field_diff_json(
  value : @ipmi.FruIdentityFieldComparison,
) -> FruIdentityFieldDiffJson {
  let (status, before, after) = match value {
    SameReadable(text) => ("unchanged", Some(text), Some(text))
    DifferentReadable(before~, after~) => ("changed", Some(before), Some(after))
    NotComparable(before~, after~) => ("not_comparable", before, after)
  }
  {
    status,
    before: capture_json_nullable(before),
    after: capture_json_nullable(after),
  }
}

///|
fn fru_identity_diff_json(value : @ipmi.FruProductIdentityComparison) -> String {
  let diff : FruIdentityDiffJson = {
    schema: "moonipmi.saved-fru-identity-diff/v1",
    scope: "saved_product_fields_only",
    product_serial: fru_identity_field_diff_json(value.serial_number),
    product_asset_tag: fru_identity_field_diff_json(value.asset_tag),
  }
  @json.ToJson::to_json(diff).stringify() + "\n"
}
