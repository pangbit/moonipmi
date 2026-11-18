#include <moonbit.h>
#include <string.h>

/* Build-time directories, following ipmitool's configure defaults. */
#ifndef MOONIPMI_IANADIR
#define MOONIPMI_IANADIR "/usr/local/share/misc"
#endif
#ifndef MOONIPMI_IANAUSERDIR
#define MOONIPMI_IANAUSERDIR ".local/usr/share/misc"
#endif

MOONBIT_FFI_EXPORT moonbit_bytes_t moonipmi_iana_directory(int user) {
  const char *path = user ? MOONIPMI_IANAUSERDIR : MOONIPMI_IANADIR;
  size_t length = strlen(path);
  moonbit_bytes_t out = moonbit_make_bytes_raw((int32_t)length);
  memcpy(out, path, length);
  return out;
}
