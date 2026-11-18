///|
async fn run_lan_ipv4_header_arp_case(
  client : @ipmi.Client,
  parts : Array[StringView],
) -> Unit {
  guard parts.length() == 3 else { fail("missing LAN header/ARP arguments") }
  let settings = client.lan_ipv4_header_and_arp(
    @string.parse_int(parts[1]),
    timeout_ms=@string.parse_int(parts[2]),
  )
  let header = settings.header
  let control = settings.arp_control
  let interval = settings.gratuitous_arp_interval
  let output : Json = {
    "header": {
      "ttl": header.ttl,
      "flags": header.flags,
      "precedence": header.precedence,
      "type_of_service": header.type_of_service,
      "field": lan_parameter_field_json(header.field),
    },
    "arp_control": {
      "arp_responses_enabled": control.arp_responses_enabled,
      "gratuitous_arp_enabled": control.gratuitous_arp_enabled,
      "field": lan_parameter_field_json(control.field),
    },
    "gratuitous_arp_interval": {
      "milliseconds": interval.milliseconds,
      "ipmitool_print_seconds": interval.ipmitool_print_seconds(),
      "field": lan_parameter_field_json(interval.field),
    },
  }
  println(output.stringify())
}
