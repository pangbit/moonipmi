///|
async fn run_lan_discovery_case(
  client : @ipmi.Client,
  parts : Array[StringView],
) -> Unit {
  guard parts.length() >= 2 else { fail("missing LAN discovery deadline") }
  let timeout_ms = @string.parse_int(parts[1])
  let output : Json = if parts[0] == "lan-discover" {
    guard parts.length() == 3 else { fail("missing LAN discovery start") }
    let start = @string.parse_int(parts[2])
    guard start >= 0 && start <= 255 else {
      fail("invalid LAN discovery start")
    }
    {
      "channel": optional_int(
        client.find_lan_channel(start=start.to_byte(), timeout_ms~),
      ),
    }
  } else {
    guard parts.length() == 2 else {
      fail("unexpected LAN discovery arguments")
    }
    match parts[0] {
      "lan-auto-configuration" => {
        let (channel, parameters) = client.lan_configuration_auto(timeout_ms~)
        {
          "channel": channel,
          "configuration": lan_configuration_json(parameters),
        }
      }
      "lan-auto-alerts" => {
        let (channel, alerts) = client.lan_alerts_auto(timeout_ms~)
        { "channel": channel, "alerts": lan_alerts_json(alerts) }
      }
      _ => {
        let (channel, statistics) = client.lan_statistics_auto(timeout_ms~)
        { "channel": channel, "statistics": lan_statistics_json(statistics) }
      }
    }
  }
  println(output.stringify())
}
