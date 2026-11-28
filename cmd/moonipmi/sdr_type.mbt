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
async fn run_sdr_type(
  client : @ipmi.Client,
  name : String?,
  csv~ : Bool,
) -> Int32 {
  let name = name.unwrap_or("list")
  let key = name.to_lower()
  if key == "list" || key == "help" {
    @io.Writer::write(@stdio.stdout, sdr_type_catalog())
    return 0
  }
  // ipmitool 1.8.19 lists FRU State (2Ch), but stops its name lookup at 2Bh.
  for id in 1..<(sensor_type_names.length() - 1) {
    if sensor_type_names[id].to_lower() == key {
      run_sdr_inventory(client, Some(id), csv~)
      return 0
    }
  }
  if name == "0x" {
    @io.Writer::write(@stdio.stderr,
      "Given type of sensor \"0x\" is either invalid or out of range.\n",
    )
    return 1
  }
  @io.Writer::write(@stdio.stderr, "Sensor Type \"\{name}\" not found.\n")
  @io.Writer::write(@stdio.stdout, sdr_type_catalog())
  0
}
