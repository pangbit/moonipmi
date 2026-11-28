///|
fn saved_allocation_summary(
  title : String,
  possible_units : Int32?,
  unit_bytes : Int32?,
  free_units : Int32,
  largest_free_units : Int32,
  max_record_units : Int32,
) -> String {
  let show = fn(value : Int32?) {
    value.map(n => n.to_string()).unwrap_or("unspecified")
  }
  [
    title,
    "Possible allocation units: \{show(possible_units)}",
    "Allocation unit size (bytes): \{show(unit_bytes)}",
    "Free allocation units: \{free_units}",
    "Largest free block (units): \{largest_free_units}",
    "Maximum record size (units): \{max_record_units}",
  ].join("\n") + "\n"
}

///|
async fn run_saved_sel_allocation(path : String) -> Unit {
  let reply = read_local_capture(path, 12L, "saved SEL Allocation Info reply")
  let info = @ipmi.decode_saved_sel_allocation_info(reply)
  // The SEL SDK retains the raw 0000h sentinel for these two fields.
  let specified = fn(value : Int32) { if value == 0 { None } else { Some(value) } }
  @io.Writer::write(@stdio.stdout, saved_allocation_summary(
    "Saved Get SEL Allocation Info",
    specified(info.alloc_units),
    specified(info.alloc_unit_size),
    info.free_units,
    info.largest_free_block,
    info.max_record_size,
  ))
}

///|
async fn run_saved_sdr_allocation(path : String) -> Unit {
  let reply = read_local_capture(path, 12L, "saved SDR Repository Allocation Info reply")
  let info = @ipmi.decode_saved_sdr_allocation_info(reply)
  @io.Writer::write(@stdio.stdout, saved_allocation_summary(
    "Saved Get SDR Repository Allocation Info",
    info.possible_units,
    info.unit_bytes,
    info.free_units,
    info.largest_free_units,
    info.max_record_units,
  ))
}
