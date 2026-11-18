#include <moonbit.h>
#include <locale.h>
#include <stdint.h>
#include <string.h>
#include <time.h>

/* Match ipmitool 1.8.19 numeric time without changing system settings. */
MOONBIT_FFI_EXPORT int moonipmi_boot_timestamp_numeric(uint32_t stamp,
    uint8_t *out, int capacity) {
  time_t value = (time_t)stamp;
  struct tm calendar;
  struct tm *result = stamp <= 0x20000000u
      ? gmtime_r(&value, &calendar) : localtime_r(&value, &calendar);
  if (result == NULL) return 0;
  (void)setlocale(LC_TIME, "");
  const char *format = stamp >= 0x20000000u ? "%x %X %Z"
      : stamp < 86400u ? "S+ %H:%M:%S" : "S+ %y/%j %H:%M:%S";
  return (int)strftime((char *)out, (size_t)capacity, format, &calendar);
}

MOONBIT_FFI_EXPORT int moonipmi_guid_timestamp_numeric(int64_t seconds,
    uint8_t *out, int capacity) {
  if ((uint32_t)seconds == 0xffffffffu) {
    if (capacity < 11) return 0;
    memcpy(out, "Unspecified", 11);
    return 11;
  }
  return moonipmi_boot_timestamp_numeric((uint32_t)seconds, out, capacity);
}

MOONBIT_FFI_EXPORT int moonipmi_utc_year(void) {
  time_t now = time(NULL);
  struct tm calendar;
  if (gmtime_r(&now, &calendar) == NULL) return 0;
  return calendar.tm_year + 1900;
}
