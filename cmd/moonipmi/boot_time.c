#include <moonbit.h>
#include <locale.h>
#include <stdint.h>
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
