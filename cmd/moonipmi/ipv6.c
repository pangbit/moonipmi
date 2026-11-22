#include <arpa/inet.h>
#include <moonbit.h>
#include <stdint.h>
#include <string.h>

/* Use the same native IPv6 presentation as ipmitool. */
MOONBIT_FFI_EXPORT int moonipmi_ipv6_text(const uint8_t *input, int length,
    uint8_t *out, int capacity) {
  struct in6_addr address;
  if (length != (int)sizeof(address) || capacity < INET6_ADDRSTRLEN) return 0;
  memcpy(&address, input, sizeof(address));
  const char *text = inet_ntop(AF_INET6, &address, (char *)out, (socklen_t)capacity);
  return text == NULL ? 0 : (int)strlen(text);
}
