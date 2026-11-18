///|
fn lan_alert_count_json(count : @ipmi.LanAlertCount) -> Json {
  {
    "maximum_destination": count.maximum_destination,
    "revision": count.revision,
    "raw": byte_json(count.raw),
  }
}

///|
fn lan_alert_json(destination : @ipmi.LanAlertDestination) -> Json {
  let kind = destination.destination_type
  let address = destination.address
  let ipv4 = match address.ipv4 {
    Some(value) => {
      let output : Json = {
        "backup_gateway": value.backup_gateway,
        "address": byte_json(value.address),
        "mac_address": byte_json(value.mac_address),
      }
      output
    }
    None => Json::null()
  }
  {
    "selector": destination.selector,
    "type": {
      "destination": kind.destination,
      "acknowledged": kind.acknowledged,
      "kind": kind.kind,
      "description": kind.kind_description(),
      "timeout_seconds": kind.timeout_seconds,
      "retries": kind.retries,
      "revision": kind.revision,
      "raw": byte_json(kind.raw),
    },
    "address": {
      "destination": address.destination,
      "format": address.format,
      "ipv4": ipv4,
      "revision": address.revision,
      "raw": byte_json(address.raw),
    },
  }
}

///|
fn lan_alert_response_json(response : @ipmi.Response) -> Json {
  { "completion": response.completion_code, "raw": byte_json(response.data) }
}

///|
async fn run_lan_alert_case(
  client : @ipmi.Client,
  parts : Array[StringView],
) -> Unit {
  guard parts.length() >= 2 else { fail("missing LAN alert channel") }
  let channel = @string.parse_int(parts[1])
  if parts[0] == "lan-alert-count" {
    println(lan_alert_count_json(client.lan_alert_count(channel~)).stringify())
  } else if parts[0] == "lan-alert" {
    guard parts.length() == 4 else {
      fail("missing LAN alert selector/deadline")
    }
    println(
      lan_alert_json(
        client.lan_alert_destination(
          channel,
          @string.parse_int(parts[2]),
          timeout_ms=@string.parse_int(parts[3]),
        ),
      ).stringify(),
    )
  } else {
    guard parts.length() == 3 else { fail("missing LAN alerts deadline") }
    let alerts = client.lan_alerts(
      channel,
      timeout_ms=@string.parse_int(parts[2]),
    )
    println(lan_alerts_json(alerts).stringify())
  }
}

///|
fn lan_alerts_json(alerts : @ipmi.LanAlerts) -> Json {
  let output : Json = {
    "count": lan_alert_count_json(alerts.count),
    "destinations": Json::array(
      alerts.destinations.map(entry => {
        let (configuration, error) = (
          lan_alert_json(entry.configuration()),
          Json::null(),
        ) catch {
          @ipmi.ProtocolError(message) => (Json::null(), Json::string(message))
        }
        let address = match entry.address_response {
          Some(response) => lan_alert_response_json(response)
          None => Json::null()
        }
        let value : Json = {
          "selector": entry.selector,
          "type_response": lan_alert_response_json(entry.type_response),
          "address_response": address,
          "configuration": configuration,
          "error": error,
        }
        value
      }),
    ),
  }
  output
}
