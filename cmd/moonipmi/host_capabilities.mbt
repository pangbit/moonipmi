///|
fn host_version_code(code : Byte) -> String {
  if code == 0 {
    "1 (code 0)"
  } else {
    "unrecognized (code \{code.to_int()})"
  }
}

///|
fn host_capability_text(caps : @ipmi.HostInterfaceCapabilities) -> String {
  let name = match caps.kind {
    Ssif => "SSIF"
    Kcs => "KCS"
    Smic => "SMIC"
    Bt => "BT"
  }
  let raw = [ for value in caps.raw => value.to_hex() ].join("")
  let lines = [
    "Saved \{name} host interface capabilities (reported, not verified)\n",
    "  Raw Payload      : \{raw}\n",
  ]
  match caps.detail {
    SsifDetail(ssif) => {
      let transaction = match ssif.transaction_code() {
        0 => "single-part only"
        1 => "multipart start and end"
        2 => "multipart start, middle and end"
        _ => "unrecognized"
      }
      let pec = if ssif.pec_advertised() {
        "advertised"
      } else {
        "not advertised"
      }
      lines.append([
        "  Interface Version: \{host_version_code(ssif.version_code())}\n",
        "  Transactions     : \{transaction}\n",
        "  PEC              : \{pec}\n",
        "  Input Bytes      : \{ssif.input_bytes.to_int()}\n",
        "  Output Bytes     : \{ssif.output_bytes.to_int()}\n",
      ])
    }
    KcsSmicDetail(link) => {
      let limit = if link.input_limit_raw == 0xff {
        "255 or more"
      } else {
        link.input_limit_raw.to_int().to_string()
      }
      lines.append([
        "  Interface Version: \{host_version_code(link.version_code())}\n",
        "  Input Byte Limit : \{limit}\n",
      ])
    }
    BtDetail(bt) =>
      lines.append([
        "  Outstanding      : \{bt.outstanding.to_int()}\n",
        "  Input Length Max : \{bt.input_length_limit.to_int()}\n",
        "  Output Length Max: \{bt.output_length_limit.to_int()}\n",
        "  Response Seconds : \{bt.response_seconds.to_int()}\n",
        "  Reported Retries : \{bt.recommended_retries.to_int()}\n",
      ])
  }
  lines.join("")
}

///|
async fn run_host_capability_decode(
  kind : @ipmi.HostInterfaceKind,
  path : String,
) -> Unit {
  let payload = read_local_capture(path, 5L, "host capability payload")
  @io.Writer::write(@stdio.stdout,
    host_capability_text(
      @ipmi.decode_host_interface_capabilities(kind, payload),
    ),
  )
}
