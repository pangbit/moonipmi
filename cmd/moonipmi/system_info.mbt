///|
let system_info_usage : String =
  #|usage:
  #|  getsysinfo <argument>
  #|    Retrieves system info from BMC for given argument
  #|  setsysinfo <argument> <string>
  #|    Stores system info string for given argument to BMC
  #|
  #|  Valid arguments are:
  #|    system_fw_version   System firmware (e.g. BIOS) version
  #|    primary_os_name     Primary operating system name
  #|    os_name             Operating system name
  #|    system_name         System Name of server(vendor dependent)
  #|    delloem_os_version  Running version of operating system
  #|    delloem_url         URL of BMC webserver
  #|
  #|

///|
fn system_parameter(name : String) -> @ipmi.SystemInfoParameter? {
  match name {
    "system_fw_version" => Some(FirmwareVersion)
    "system_name" => Some(SystemName)
    "primary_os_name" => Some(PrimaryOsName)
    "os_name" => Some(OsName)
    "delloem_os_version" => Some(DellOsVersion)
    "delloem_url" => Some(DellUrl)
    _ => None
  }
}

///|
fn system_block(data : Bytes) -> Bytes {
  let block = Array::make(18, b'\x00')
  for index in 0..<data.length().min(18) {
    block[index] = data[index]
  }
  Bytes::from_array(block)
}

///|
fn append_system_data(out : Array[Byte], data : Bytes, start : Int32) -> Unit {
  for index in start..<18 {
    out.push(data[index])
  }
}

///|
fn system_text(data : Array[Byte]) -> Bytes {
  let mut length = 0
  while length < data.length() && data[length] != 0 {
    length += 1
  }
  Bytes::from_array(data[0:length].to_owned())
}

///|
async fn system_info_body(
  client : @ipmi.Client,
  parameter : @ipmi.SystemInfoParameter,
  name : String,
) -> Int32 {
  let mut maxset = if parameter == DellUrl { 2 } else { 4 }
  let data : Array[Byte] = []
  let mut set = 0
  let mut completion = 0
  while set < maxset {
    let response = client.system_info_block_response(parameter, set.to_byte())
    if response.completion_code != 0 {
      completion = response.completion_code
      break
    }
    let block = system_block(response.data)
    if set == 0 {
      if (block[2].to_int() & 15) == 0 {
        maxset = ((block[3].to_int() + 2 + 15) / 16).min(17)
      }
      append_system_data(data, block, 4)
    } else {
      append_system_data(data, block, 2)
    }
    set += 1
  }
  @io.Writer::write(@stdio.stdout, system_text(data) + b"\n")
  if completion == 0x80 {
    @io.Writer::write(@stdio.stderr, "getsysinfo \{name} parameter not supported\n")
  } else if completion != 0 {
    @io.Writer::write(@stdio.stderr,
      "getsysinfo command failed: \{completion_text(completion, uppercase_hex=true)}\n",
    )
  }
  0
}

///|
async fn run_system_info(client : @ipmi.Client, name : String) -> Int32 {
  if name == "help" {
    @io.Writer::write(@stdio.stderr, system_info_usage)
    return 0
  }
  if name.is_empty() {
    @io.Writer::write(@stdio.stderr, "Not enough parameters given.\n" + system_info_usage)
    return 1
  }
  guard system_parameter(name) is Some(parameter) else {
    @io.Writer::write(@stdio.stderr,
      "Invalid mc/bmc getsysinfo command: \{name}\n" + system_info_usage,
    )
    return 1
  }
  @async.with_timeout(10000, async fn() {
    system_info_body(client, parameter, name)
  })
}
