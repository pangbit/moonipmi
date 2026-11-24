///|
fn sdr_type_catalog() -> String {
  let lines = ["Sensor Types:\n"]
  for pair in 0..<((sensor_type_names.length() - 1) / 2) {
    let left = 2 * pair + 1
    let right = left + 1
    lines.push(
      "\t\{sensor_type_names[left].pad_end(25, ' ')} (0x\{sensor_hex(left, 2)})   \{sensor_type_names[right].pad_end(25, ' ')} (0x\{sensor_hex(right, 2)})\n",
    )
  }
  lines.join("")
}

///|
async fn sdr_type_rows(
  records : Array[@ipmi.SdrRecord],
  type_id : Int32,
  read_sensor : async (@ipmi.SdrSensor) -> @ipmi.SensorReading,
  csv~ : Bool,
) -> String {
  let rows = []
  for record in records {
    if record.sensor_type() != Some(type_id) {
      continue
    }
    if record.record_type == 3 {
      rows.push(sdr_event_row(record.data, csv~, extended=true))
    } else {
      let sensor = checked_sdr_sensor(record)
      let reading = read_sensor(sensor)
      rows.push(
        sdr_list_row(
          { sensor, reading, thresholds: None, },
          csv~,
          extended=true,
        ),
      )
    }
  }
  rows.join("")
}

///|
async fn run_sdr_type(
  client : @ipmi.Client,
  name : String?,
  csv~ : Bool,
) -> Int32 {
  let name = name.unwrap_or("list")
  let key = name.to_lower()
  if key == "list" || key == "help" {
    @stdio.stdout.write(sdr_type_catalog())
    return 0
  }
  // ipmitool 1.8.19 lists FRU State (2Ch), but stops its name lookup at 2Bh.
  for id in 1..<(sensor_type_names.length() - 1) {
    if sensor_type_names[id].to_lower() == key {
      let rows = @async.with_timeout(10000, async fn() {
        sdr_type_rows(
          client.sdr_records(max_records=64),
          id,
          async fn(sensor) { client.read_sensor(sensor) },
          csv~,
        )
      })
      @stdio.stdout.write(rows)
      return 0
    }
  }
  if name == "0x" {
    @stdio.stderr.write(
      "Given type of sensor \"0x\" is either invalid or out of range.\n",
    )
    return 1
  }
  @stdio.stderr.write("Sensor Type \"\{name}\" not found.\n")
  @stdio.stdout.write(sdr_type_catalog())
  0
}
