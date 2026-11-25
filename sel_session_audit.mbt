///|
/// A reported historical category. It does not identify an account or
/// establish whether any account or session is currently active.
#derive(Eq, @debug.Debug)
pub(all) enum SelSessionAuditKind {
  AuditSessionStarted
  AuditSessionEnded
  AuditCredentialsRejected
  AuditAccessDisabled
}

///|
pub extend SelSessionAuditKind with Eq::{equal, not_equal}

///|
pub extend SelSessionAuditKind with @debug.Debug::{to_repr}

///|
pub fn SelSessionAuditKind::label(self : SelSessionAuditKind) -> String {
  match self {
    AuditSessionStarted => "Session activation reported"
    AuditSessionEnded => "Session deactivation reported"
    AuditCredentialsRejected => "Invalid username or password reported"
    AuditAccessDisabled => "Access disabled after invalid passwords (reported)"
  }
}

///|
/// Standard Session Audit in a saved SEL event (IPMI Table 42-3). Direction
/// is independent. No optional bytes are interpreted as credentials or IDs.
pub fn SelEvent::session_audit_kind(self : SelEvent) -> SelSessionAuditKind? {
  guard self.revision == 4 && self.sensor_type == 0x2a &&
    self.event_type == 0x6f && self.event_data.length() == 3 else {
    return None
  }
  match self.event_data[0] & 15 {
    0 => Some(AuditSessionStarted)
    1 => Some(AuditSessionEnded)
    2 => Some(AuditCredentialsRejected)
    3 => Some(AuditAccessDisabled)
    _ => None
  }
}
