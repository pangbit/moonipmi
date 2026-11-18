///|
let usage : String =
  #|Usage: moonipmi [options] lan stats get [channel]
  #|Read-only LAN statistics; omit channel to discover the first LAN in 1..13.
  #|  -H host       Single authorised BMC host or IP address (required)
  #|  -p port       UDP port (default 623)
  #|  -U username   User name (required, 1..16 UTF-8 bytes)
  #|  -E            IPMITOOL_PASSWORD, then IPMI_PASSWORD (required, 1..20 bytes)
  #|  -I lanplus    Only supported interface (default lanplus)
  #|  -C 17         Only supported cipher suite (default 17)
  #|  -L USER[+]    Fixed User privilege; RAKP role remains 0x02
  #|  -N seconds    Per-exchange timeout, 1..60 (default 2); read total 10 seconds
  #|  -R 1          One attempt; no automatic retry
  #|  -c            Accepted; statistics retain reference text output
  #|  -h / -V       This help / moonipmi version
  #|Options precede the command. Attached values and short flag clusters work.
  #|Other commands/options, argv/file/prompt passwords and counter clearing are absent.
  #|Defaults, error text, packet validation and cleanup are not full ipmitool parity.
  #|

///|
fn password_from_environment() -> Bytes raise CliError {
  let password = match @env.get_env_var("IPMITOOL_PASSWORD") {
    Some(value) => value
    None =>
      match @env.get_env_var("IPMI_PASSWORD") {
        Some(value) => value
        None => raise CliError("-E requires IPMITOOL_PASSWORD or IPMI_PASSWORD")
      }
  }
  let bytes = @utf8.encode(password)
  guard bytes.length() >= 1 && bytes.length() <= 20 else {
    raise CliError("password must contain 1..20 UTF-8 bytes")
  }
  bytes
}

///|
async fn run_cli() -> Unit {
  let args = @env.args()
  match invocation(args[1:].to_owned()) {
    Help => @stdio.stdout.write(usage)
    Version =>
      @stdio.stdout.write("moonipmi 0.1.0 (unreleased read-only CLI)\n")
    Statistics(options) => {
      let password = password_from_environment()
      let username = @utf8.encode(options.username)
      guard username.length() >= 1 && username.length() <= 16 else {
        raise CliError("username must contain 1..16 UTF-8 bytes")
      }
      let addr = @socket.Addr::resolve(options.host, port=options.port)
      let client = @ipmi.Client::connect(
        addr,
        username,
        password,
        timeout_ms=options.exchange_timeout_ms,
      )
      defer client.abort()
      let statistics = match options.channel {
        Some(channel) => client.lan_statistics(channel)
        None => {
          let (_, result) = client.lan_statistics_auto()
          result
        }
      }
      @stdio.stdout.write(statistics_text(statistics))
      client.close()
    }
  }
}

///|
async fn main {
  let result = Ok(run_cli()) catch { error => Err(error) }
  if result is Err(error) {
    let message = match error {
      CliError(message) | @ipmi.ProtocolError(message) => message
      _ => "operation did not complete"
    }
    @stdio.stderr.write("moonipmi: \{message}\n")
    @env.exit(1)
  }
}
