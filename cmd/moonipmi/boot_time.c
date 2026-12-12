#include <moonbit.h>
#include <locale.h>
#include <stdint.h>
#include <stdio.h>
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

#pragma STDC FP_CONTRACT ON
MOONBIT_FFI_EXPORT int moonipmi_poh_text(int minutes_per_count,
    uint32_t count, uint8_t *out, int capacity) {
  float minutes = (float)count * minutes_per_count;
  uint32_t days = minutes / 1440;
  minutes -= (float)days * 1440;
  uint32_t hours = minutes / 60;
  minutes -= hours * 60;
  if (minutes_per_count < 60) {
    return snprintf((char *)out, (size_t)capacity, "%i days, %i hours, %li minutes",
        days, hours, (long)minutes);
  }
  return snprintf((char *)out, (size_t)capacity, "%i days, %i hours", days, hours);
}

MOONBIT_FFI_EXPORT int moonipmi_double_text(double value, int decimals,
    uint8_t *out, int capacity) {
  if (decimals < 0) {
    return snprintf((char *)out, (size_t)capacity, "%.12g", value);
  }
  return snprintf((char *)out, (size_t)capacity, "%.*f", decimals, value);
}

MOONBIT_FFI_EXPORT int moonipmi_fru_timestamp(uint32_t minutes,
    uint8_t *out, int capacity) {
  if (minutes == 0) {
    if (capacity < 11) return 0;
    memcpy(out, "Unspecified", 11);
    return 11;
  }
  time_t value = (time_t)(820454400u + minutes * 60u);
  struct tm calendar;
  if (localtime_r(&value, &calendar) == NULL) return 0;
  (void)setlocale(LC_TIME, "");
  return (int)strftime((char *)out, (size_t)capacity, "%c %Z", &calendar);
}

MOONBIT_FFI_EXPORT int moonipmi_sel_time_part(uint32_t stamp, int date,
    uint8_t *out, int capacity) {
  if (stamp == 0xffffffffu) {
    if (capacity < 11) return 0;
    memcpy(out, "Unspecified", 11);
    return 11;
  }
  time_t value = (time_t)stamp;
  struct tm calendar;
  /* ipmitool 1.8.19 displays the boundary as a date without a local offset. */
  struct tm *result = stamp <= 0x20000000u
      ? gmtime_r(&value, &calendar) : localtime_r(&value, &calendar);
  if (result == NULL) return 0;
  (void)setlocale(LC_TIME, "");
  return (int)strftime((char *)out, (size_t)capacity,
      date ? "%x" : "%X %Z", &calendar);
}
