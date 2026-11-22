///|
async fn run_lan6_support(client : @ipmi.Client, channel : Int32) -> Int32 {
  @stdio.stderr.write("Getting parameter(s)...\n")
  let response = client.lan6_support_response(channel)
  if response.completion_code != 0 {
    let reason = match response.completion_code {
      0x80 => "Parameter not supported"
      0x81 => "Set already in progress"
      0x82 => "Parameter is read-only"
      0x83 => "Write-only parameter"
      code => completion_text(code, uppercase_hex=true)
    }
    @stdio.stderr.write("Failed to get IPv6/IPv4 Support: \{reason}\n")
    return 1
  }
  guard response.data.length() >= 2 else {
    @stdio.stderr.write(
      "Failed to get IPv6/IPv4 Support: invalid response length\n",
    )
    return 1
  }
  let flags = response.data[1].to_int()
  let supported = fn(mask : Int32) {
    if (flags & mask) != 0 {
      "yes"
    } else {
      "no"
    }
  }
  @stdio.stdout.write(
    "IPv6/IPv4 Support:\n" +
    "    IPv6 only: \{supported(1)}\n" +
    "    IPv4 and IPv6: \{supported(2)}\n" +
    "    IPv6 Destination Addresses for LAN alerting: \{supported(4)}\n",
  )
  0
}
