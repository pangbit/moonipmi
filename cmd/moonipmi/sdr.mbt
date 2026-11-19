///|
#borrow(out)
extern "C" fn double_text_ffi(
  value : Double,
  decimals : Int32,
  out : FixedArray[Byte],
  capacity : Int32,
) -> Int32 = "moonipmi_double_text"

///|
priv struct SensorResult {
  sensor : @ipmi.SdrSensor
  reading : @ipmi.SensorReading
}

///|
fn double_text(value : Double, decimals : Int32) -> String raise {
  let out : FixedArray[Byte] = FixedArray::make(64, 0)
  let length = double_text_ffi(value, decimals, out, out.length())
  guard length > 0 else {
    raise CliError("sensor value could not be formatted")
  }
  @utf8.decode(Bytes::from_array(out[:length]))
}

///|
fn sensor_number(value : Double, always_three : Bool) -> String raise {
  let decimals = if always_three || value.to_int().to_double() != value {
    3
  } else {
    0
  }
  double_text(value, decimals)
}

///|
fn sensor_hex(value : Int32, width : Int32) -> String {
  value.to_string(radix=16).pad_start(width, '0')
}

///|
fn sensor_event_text(sensor : @ipmi.SdrSensor, mask : Int32) -> String {
  let names = []
  for offset in 0..<15 {
    if (mask & (1 << offset)) != 0 {
      match sensor.discrete_state_name(offset) {
        Some(name) => names.push(name)
        None => ()
      }
    }
  }
  if names.is_empty() {
    "0x" + sensor_hex(mask, 1)
  } else {
    names.join(", ")
  }
}

///|
fn discrete_reading_hex(reading : @ipmi.SensorReading) -> String {
  let data = reading.status_bits
  if data.length() == 0 {
    "na"
  } else {
    "0x" +
    data[0].to_hex() +
    (if data.length() > 1 { data[1].to_hex() } else { "00" })
  }
}

///|
async fn read_sensor_results(client : @ipmi.Client) -> Array[SensorResult] {
  @async.with_timeout(10000, async fn() {
    let records = client.sdr_records(max_records=64)
    let sensors = []
    for record in records {
      if record.record_type != 1 && record.record_type != 2 {
        raise CliError("unsupported SDR record type \{record.record_type}")
      }
      guard record.sensor() is Some(sensor) else {
        raise CliError("unsupported SDR sensor layout")
      }
      if sensor.read_support() is Some(reason) {
        raise CliError(reason)
      }
      if sensor.name is None {
        raise CliError("unsupported sensor ID encoding")
      }
      if sensor.conversion is Some(conversion) && conversion.linearization != 0 {
        raise CliError("nonlinear/OEM sensor conversion is not implemented")
      }
      if sensor.unit() is None {
        raise CliError("unsupported sensor unit")
      }
      sensors.push(sensor)
    }
    let results = []
    for sensor in sensors {
      results.push({ sensor, reading: client.read_sensor(sensor), })
    }
    results
  })
}

///|
fn sdr_status(result : SensorResult) -> String {
  match result.sensor.state(result.reading) {
    Threshold(mask) =>
      @ipmi.SensorState::Threshold(mask).threshold_status().unwrap_or("ok")
    Unavailable | ScanningDisabled | MissingStatus => "ns"
    Discrete(_) => "ok"
  }
}

///|
async fn run_sdr_list(client : @ipmi.Client) -> Unit {
  let results = read_sensor_results(client)
  for result in results {
    let sensor = result.sensor
    match sensor.value(result.reading) {
      Numeric(value) =>
        @stdio.stdout.write(
          "\{sensor.name.unwrap()},\{sensor_number(value, false)},\{sensor.unit().unwrap()},\{sdr_status(result)}\n",
        )
      Discrete =>
        match sensor.state(result.reading) {
          Discrete(mask) =>
            @stdio.stdout.write(
              "\{sensor.name.unwrap()},\{sensor.number.to_hex().to_upper()}h,ok,\{sensor.entity_id}.\{sensor.entity_instance},\{sensor_event_text(sensor, mask)}\n",
            )
          _ => @stdio.stdout.write("\{sensor.name.unwrap()},,,ns\n")
        }
      Unavailable | ScanningDisabled | Unsupported(_) =>
        @stdio.stdout.write("\{sensor.name.unwrap()},,,ns\n")
    }
  }
}

///|
async fn run_sensor_list(client : @ipmi.Client) -> Unit {
  let results = read_sensor_results(client)
  for result in results {
    let sensor = result.sensor
    let (reading_text, status) = match sensor.value(result.reading) {
      Numeric(value) => (sensor_number(value, true), sdr_status(result))
      Discrete =>
        (
          "0x" + sensor_hex(result.reading.raw_reading, 1),
          discrete_reading_hex(result.reading),
        )
      Unavailable | ScanningDisabled | Unsupported(_) => ("na", "na")
    }
    let unit = match sensor.value(result.reading) {
      Numeric(_) | Unavailable => sensor.unit().unwrap()
      ScanningDisabled => ""
      Discrete => "discrete"
      Unsupported(_) => ""
    }
    @stdio.stdout.write(
      "\{sensor.name.unwrap()},\{reading_text},\{unit},\{status},na,na,na,na,na,na\n",
    )
  }
}
