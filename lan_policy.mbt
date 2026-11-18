///|
/// IDs selected by the reported count, at most 16 as in ipmitool 1.8.19.
/// `advertised_count` is retained even above 16; no algorithms are negotiated.
#derive(Eq, @debug.Debug)
pub struct LanCipherSuiteIds {
  advertised_count : Int32
  reserved : Int32
  ids : Array[Int32]
  field : LanParameterField
}

///|
/// Decode parameter 23 using a separately read parameter 22. Never fill IDs
/// missing from the response. Both original fields retain revision/raw bytes.
pub fn LanParameterField::cipher_suite_ids(
  self : LanParameterField,
  count : LanParameterField,
) -> LanCipherSuiteIds raise ProtocolError {
  guard self.parameter == CipherSuites && count.parameter == CipherSuiteCount else {
    raise invalid("cipher suite IDs require LAN parameters 22 and 23")
  }
  let advertised_count = count.data[0].to_int()
  let length = if advertised_count < 16 { advertised_count } else { 16 }
  guard self.data.length() >= length + 1 && self.data.length() <= 17 else {
    raise invalid("LAN cipher suite IDs have an incomplete or invalid layout")
  }
  {
    advertised_count,
    reserved: self.data[0].to_int(),
    ids: [
      for index in 0..<length => self.data[index + 1].to_int()
    ],
    field: self,
  }
}

///|
/// Fifteen fixed-suite privilege nibbles (IDs 0..14), low nibble first.
/// Preserve the unused final high nibble; this does not set session privilege.
#derive(Eq, @debug.Debug)
pub struct LanCipherPrivileges {
  reserved : Int32
  maximum_privileges : Array[Int32]
  unused_high_nibble : Int32
  field : LanParameterField
}

///|
pub fn LanParameterField::cipher_privileges(
  self : LanParameterField,
) -> LanCipherPrivileges raise ProtocolError {
  guard self.parameter == CipherPrivileges && self.data.length() == 9 else {
    raise invalid(
      "LAN cipher privileges require parameter 24 with 9 data bytes",
    )
  }
  {
    reserved: self.data[0].to_int(),
    maximum_privileges: [
      for index in 0..<15 => {
        (self.data[1 + index / 2].to_int() >> (index % 2 * 4)) & 15
      }
    ],
    unused_high_nibble: self.data[8].to_int() >> 4,
    field: self,
  }
}

///|
/// Reference's fifteen display symbols: c/u/o/a/O for 1..5, X otherwise.
/// Original numeric nibbles remain available, including reserved values.
pub fn LanCipherPrivileges::symbols(self : LanCipherPrivileges) -> String {
  let output = StringBuilder()
  for privilege in self.maximum_privileges {
    output.write_string(
      match privilege {
        1 => "c"
        2 => "u"
        3 => "o"
        4 => "a"
        5 => "O"
        _ => "X"
      },
    )
  }
  output.to_string()
}

///|
#derive(Eq, @debug.Debug)
pub struct LanCipherConfiguration {
  count_field : LanParameterField
  suites : LanCipherSuiteIds
  privileges : LanCipherPrivileges
}

///|
/// Read only parameters 22, 23, 24 on an explicit channel, without a medium
/// preflight or SNMP access. One deadline covers all three requests. No retry,
/// settings, authentication changes or atomic-snapshot guarantee is implied.
pub async fn Client::lan_cipher_configuration(
  self : Client,
  channel : Int32,
  timeout_ms~ : Int32 = 10000,
) -> LanCipherConfiguration {
  validate_lan_ipv4_channel(channel)
  guard timeout_ms >= 1 && timeout_ms <= 60000 else {
    raise invalid("overall timeout must be in 1..60000 ms")
  }
  errdefer self.abort()
  @async.with_timeout(timeout_ms, async fn() {
    let count_field = self.lan_parameter(CipherSuiteCount, channel~)
    let suites = self
      .lan_parameter(CipherSuites, channel~)
      .cipher_suite_ids(count_field)
    let privileges = self
      .lan_parameter(CipherPrivileges, channel~)
      .cipher_privileges()
    { count_field, suites, privileges, }
  })
}

///|
/// Stored policy values, not a password test or policy update. Both intervals
/// are little-endian unsigned 16-bit values in units of ten seconds.
#derive(Eq, @debug.Debug)
pub struct LanBadPasswordPolicy {
  threshold : Int32
  disable_on_invalid_password : Bool
  attempt_count_reset_seconds : Int32
  user_lockout_seconds : Int32
  field : LanParameterField
}

///|
pub fn LanParameterField::bad_password_policy(
  self : LanParameterField,
) -> LanBadPasswordPolicy raise ProtocolError {
  guard self.parameter == BadPasswordThreshold && self.data.length() == 6 else {
    raise invalid(
      "LAN bad-password policy requires parameter 26 with 6 data bytes",
    )
  }
  {
    threshold: self.data[1].to_int(),
    disable_on_invalid_password: (self.data[0].to_int() & 1) != 0,
    attempt_count_reset_seconds: u16(self.data, 2) * 10,
    user_lockout_seconds: u16(self.data, 4) * 10,
    field: self,
  }
}

///|
/// Read/decode only parameter 26, without a preflight or SNMP read.
pub async fn Client::lan_bad_password_policy(
  self : Client,
  channel~ : Int32 = 14,
) -> LanBadPasswordPolicy {
  self.lan_parameter(BadPasswordThreshold, channel~).bad_password_policy()
}

///|
pub extend LanCipherSuiteIds with Eq::{equal, not_equal}

///|
pub extend LanCipherSuiteIds with @debug.Debug::{to_repr}

///|
pub extend LanCipherPrivileges with Eq::{equal, not_equal}

///|
pub extend LanCipherPrivileges with @debug.Debug::{to_repr}

///|
pub extend LanCipherConfiguration with Eq::{equal, not_equal}

///|
pub extend LanCipherConfiguration with @debug.Debug::{to_repr}

///|
pub extend LanBadPasswordPolicy with Eq::{equal, not_equal}

///|
pub extend LanBadPasswordPolicy with @debug.Debug::{to_repr}
