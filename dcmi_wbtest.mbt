///|
test "DCMI capabilities validate selector layouts conformance and revision" {
  let platform = Response::{
    completion_code: 0,
    data: b"\xdc\x01\x00\x02\x0f\x01\x3f\x00",
  }.dcmi_capabilities(1)
  assert_eq(platform.conformance, 1)
  assert_eq(platform.revision, 2)
  assert_eq(platform.raw, b"\xdc\x01\x00\x02\x0f\x01\x3f\x00")
  let node = Response::{
    completion_code: 0,
    data: b"\xdc\x01\x05\x02\x01\x05\x0f\x1e\x41\x43\x47\x4f\x5e\x81\x00\x00",
  }.dcmi_capabilities(5)
  assert_eq(node.conformance, 0x0501)
  assert_eq(node.raw[12], 94)
  for
    raw in [
      b"", b"\xdc\x01\x00", b"\x57\x01\x00\x02\x00\x00\x00\x00", b"\xdc\x02\x00\x02\x00\x00\x00\x00",
      b"\xdc\x00\x00\x02\x00\x00\x00\x00", b"\xdc\x01\x00\x03\x00\x00\x00\x00",
    ] {
    rejected(() => {
      ignore(Response::{ completion_code: 0, data: raw, }.dcmi_capabilities(1))
    })
  }
  rejected(() => {
    ignore(
      Response::{ completion_code: 0xc1, data: Bytes::make(7, 0), }.dcmi_capabilities(
        1,
      ),
    )
  })
}

///|
test "DCMI asset tag pages require exact data and retain encoding completions" {
  for code in [0, 0x80, 0x81, 0x82, 0x83] {
    assert_eq(
      Response::{ completion_code: code, data: b"\xdc\x3f", }.dcmi_asset_tag_length(
        0,
      ),
      63,
    )
    assert_eq(
      Response::{ completion_code: code, data: b"\xdc\x09tag", }.dcmi_asset_tag_length(
        3,
      ),
      9,
    )
  }
  for
    raw in [
      b"\xdc", b"\x57\x03tag", b"\xdc\x40tag", b"\xdc\x03ta", b"\xdc\x03tags",
    ] {
    rejected(() => {
      ignore(
        Response::{ completion_code: 0, data: raw, }.dcmi_asset_tag_length(3),
      )
    })
  }
  rejected(() => {
    ignore(
      Response::{ completion_code: 0xc1, data: b"\xdc\x03tag", }.dcmi_asset_tag_length(
        3,
      ),
    )
  })
}

///|
test "DCMI controller identifier counts non-NUL bytes" {
  for raw in [b"\xdc\x00", b"\xdc\x00\x00"] {
    let reply : Response = { completion_code: 0, data: raw, }
    let (length, chunk) = reply.dcmi_controller_id_page(1)
    assert_eq(length, 0)
    assert_true(chunk.is_empty())
  }
  let reply : Response = { completion_code: 0, data: b"\xdc\x3fb", }
  let (length, chunk) = reply.dcmi_controller_id_page(1)
  assert_eq(length, 63)
  assert_eq(chunk.to_owned(), b"b")
  for
    raw in [
      b"\xdc", b"\x57\x01b", b"\xdc\x40b", b"\xdc\x01", b"\xdc\x01\x00", b"\xdc\x01b\x00",
      b"\xdc\x00b",
    ] {
    rejected(() => {
      ignore(
        Response::{ completion_code: 0, data: raw, }.dcmi_controller_id_page(1),
      )
    })
  }
  rejected(() => {
    ignore(
      Response::{ completion_code: 0x82, data: b"\xdc\x01b", }.dcmi_controller_id_page(
        1,
      ),
    )
  })
}

///|
test "saved DCMI system power verifies mode and preserves measurement availability" {
  let request = b"\xb0\x02\xdc\x01\x00\x00"
  let reply = b"\xb4\x02\x00\xdc\xa4\x01\x36\x01\x12\x02\x92\x01\x00\xf1\x53\x65\x5c\x44\x00\x00\x40"
  let active = decode_saved_dcmi_power_reading(request, reply)
  assert_eq(active, {
    current_watts: 420,
    minimum_watts: 310,
    maximum_watts: 530,
    average_watts: 402,
    timestamp_raw: 1700000000U,
    sampling_period_ms: 17500U,
    state_raw: 0x40,
  })
  assert_true(active.measurement_active())
  let inactive = decode_saved_dcmi_power_reading(
    request,
    reply[:20].to_owned() + b"\x00",
  )
  assert_false(inactive.measurement_active())
  assert_eq(inactive.current_watts, 420)
  let zero = decode_saved_dcmi_power_reading(
    request,
    b"\xb4\x02\x00\xdc" + Bytes::make(16, 0) + b"\x40",
  )
  assert_true(zero.measurement_active())
  assert_eq(zero.current_watts, 0)
  rejected(() => {
    ignore(decode_saved_dcmi_power_reading(b"\xb0\x02\xdc\x02\x05\x00", reply))
  })
  for
    invalid in [
      b"\xb4\x02\xc1",
      b"\xb0" + reply[1:].to_owned(),
      b"\xb4\x02\x00\x57" + reply[4:].to_owned(),
      reply[:20].to_owned(),
      reply + b"\x00",
    ] {
    rejected(() => ignore(decode_saved_dcmi_power_reading(request, invalid)))
  }
}

///|
test "DCMI power limit distinguishes active and inactive stored settings" {
  let raw = b"\xdc\x00\x00\x11\x2c\x01\xc4\x09\x00\x80\x00\x00\x1e\x00"
  let settings : DcmiPowerLimitSettings = {
    exception_action: 0x11,
    limit_watts: 300,
    correction_time_ms: 0x800009c4U,
    sampling_period_seconds: 30,
    raw,
  }
  assert_eq(
    Response::{ completion_code: 0, data: raw, }.dcmi_power_limit(),
    Active(settings),
  )
  assert_eq(
    Response::{ completion_code: 0x80, data: raw, }.dcmi_power_limit(),
    Inactive(Some(settings)),
  )
  assert_eq(
    Response::{ completion_code: 0x80, data: b"\xdc", }.dcmi_power_limit(),
    Inactive(None),
  )
}

///|
test "DCMI power limit rejects failures and incomplete settings" {
  for
    (completion_code, data) in [
      (0, b"\xdc"),
      (0x80, b""),
      (0x80, b"\xdc\x00"),
      (0x80, b"\x00"),
      (0, b"\xdc" + Bytes::make(14, 0)),
      (0xc1, b"\xdc"),
    ] {
    rejected(() => {
      ignore(Response::{ completion_code, data, }.dcmi_power_limit())
    })
  }
}

///|
test "DCMI temperature pages preserve sign magnitude instances and ranges" {
  let page = Response::{
    completion_code: 0,
    data: b"\xdc\x02\x02\x2a\x01\x85\x02",
  }.dcmi_temperatures(0x40, 0)
  assert_eq(page.total_instances, 2)
  assert_eq(page.readings.length(), 2)
  assert_eq(page.readings[0], {
    entity: 0x40,
    instance: 1,
    negative: false,
    magnitude: 42,
  })
  assert_eq(page.readings[1], {
    entity: 0x40,
    instance: 2,
    negative: true,
    magnitude: 5,
  })
  let empty = Response::{ completion_code: 0, data: b"\xdc\x00\x00", }.dcmi_temperatures(
    0x41, 0,
  )
  assert_eq(empty.total_instances, 0)
  assert_eq(empty.readings.length(), 0)
  for
    raw in [
      b"", b"\xdc\x00", b"\x57\x00\x00", b"\xdc\x01\x01\x2a", b"\xdc\x01\x02\x2a\x01",
      b"\xdc\x09\x00\x2a\x01\x02\x03\x04\x05\x06\x07\x08\x09",
    ] {
    rejected(() => {
      ignore(
        Response::{ completion_code: 0, data: raw, }.dcmi_temperatures(0x40, 0),
      )
    })
  }
  rejected(() => {
    ignore(
      Response::{ completion_code: 0, data: b"\xdc\x02\x02\x2a\x01\x85\x02", }.dcmi_temperatures(
        0x40, 1,
      ),
    )
  })
  rejected(() => {
    ignore(
      Response::{ completion_code: 0xcb, data: b"\xdc\x00\x00", }.dcmi_temperatures(
        0x40, 0,
      ),
    )
  })
}
