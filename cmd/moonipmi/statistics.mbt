///|
// ipmitool 1.8.19 ipmi_lan_stats_get: all nine counters are unsigned 16-bit.
fn statistics_text(c : @ipmi.LanStatistics) -> String {
  "IP Rx Packet              : \{c.ip_received}\n" +
  "IP Rx Header Errors       : \{c.ip_header_errors}\n" +
  "IP Rx Address Errors      : \{c.ip_address_errors}\n" +
  "IP Rx Fragmented          : \{c.ip_fragmented}\n" +
  "IP Tx Packet              : \{c.ip_transmitted}\n" +
  "UDP Rx Packet             : \{c.udp_received}\n" +
  "RMCP Rx Valid             : \{c.rmcp_received}\n" +
  "UDP Proxy Packet Received : \{c.udp_proxy_received}\n" +
  "UDP Proxy Packet Dropped  : \{c.udp_proxy_dropped}\n"
}
