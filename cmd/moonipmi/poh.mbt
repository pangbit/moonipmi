///|
#borrow(out)
extern "C" fn poh_text_ffi(
  minutes_per_count : Int32,
  count : UInt32,
  out : FixedArray[Byte],
  capacity : Int32,
) -> Int32 = "moonipmi_poh_text"

///|
fn poh_text(minutes_per_count : Int32, count : UInt32) -> Bytes raise {
  let out : FixedArray[Byte] = FixedArray::make(96, 0)
  let length = poh_text_ffi(minutes_per_count, count, out, out.length())
  guard length > 0 else { raise CliError("POH counter could not be formatted") }
  Bytes::from_array(out[:length])
}

///|
fn poh_count(data : Bytes) -> UInt32 {
  data[1].to_uint() |
  (data[2].to_uint() << 8) |
  (data[3].to_uint() << 16) |
  (data[4].to_uint() << 24)
}

///|
async fn run_poh(client : @ipmi.Client) -> Int32 {
  let result = Ok(client.power_on_hours_response()) catch {
    error => Err(error)
  }
  let exit_code = match result {
    Ok(response) =>
      if response.completion_code != 0 {
        @io.Writer::write(@stdio.stderr,
          "Get Chassis Power-On-Hours failed: \{completion_text(response.completion_code)}\n",
        )
        1
      } else if response.data.length() < 5 {
        @io.Writer::write(@stdio.stderr, "Unexpected data length received.\n")
        1
      } else {
        @io.Writer::write(@stdio.stdout,
          @utf8.encode("POH Counter  : ") +
          poh_text(response.data[0].to_int(), poh_count(response.data)) +
          b"\n",
        )
        0
      }
    Err(_) => {
      @io.Writer::write(@stdio.stderr, "Unable to get Chassis Power-On-Hours\n")
      1
    }
  }
  close_power_client(client)
  exit_code
}
