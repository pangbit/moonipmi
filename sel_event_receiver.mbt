///|
/// Reported IPMB Event Receiver setting, never an address resolution or check.
/// A declared address is an encoded value, not a verified reachable endpoint.
#derive(Eq, @debug.Debug)
pub(all) enum EventReceiverSetting {
  GenerationDisabled
  ReceiverDeclared(Byte, Byte)
  ReceiverUnrecognized
}

///|
pub extend EventReceiverSetting with Eq::{equal, not_equal}

///|
pub extend EventReceiverSetting with @debug.Debug::{to_repr}

///|
#derive(Eq, @debug.Debug)
pub struct ReportedEventReceiver {
  address_raw : Byte
  lun_raw : Byte
}

///|
pub extend ReportedEventReceiver with Eq::{equal, not_equal}

///|
pub extend ReportedEventReceiver with @debug.Debug::{to_repr}

///|
/// ReceiverDeclared carries the recorded 7-bit address and two-bit LUN.
/// FFh is the separate standard disable marker; do not mask odd addresses
/// or reserved LUN bits into a seemingly valid destination.
pub fn ReportedEventReceiver::setting(self : ReportedEventReceiver) -> EventReceiverSetting {
  if self.address_raw == 0xff {
    GenerationDisabled
  } else if (self.address_raw & 1) != 0 || self.lun_raw > 3 {
    ReceiverUnrecognized
  } else {
    ReceiverDeclared(self.address_raw >> 1, self.lun_raw)
  }
}

///|
pub fn Response::reported_event_receiver(self : Response) -> ReportedEventReceiver raise ProtocolError {
  let data = command_data(self, "Get Event Receiver")
  guard data.length() == 2 else {
    raise invalid("Get Event Receiver payload must contain 2 bytes")
  }
  { address_raw: data[0], lun_raw: data[1] }
}

///|
/// Read the addressed controller's current IPMB event-generator setting.
/// Does not reach the reported receiver, send an event, or change a setting.
pub async fn Client::reported_event_receiver(self : Client) -> ReportedEventReceiver {
  self.exchange(4, 1, b"").reported_event_receiver()
}
