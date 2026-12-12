///|
/// Stored fields from an analog Full Sensor SDR (IPMI Table 43-1). These
/// are declarations, not proof of a sensor's accuracy or current value.
#derive(Eq, @debug.Debug)
pub struct SdrCalibrationMetadata {
  conversion : SensorConversion
  analog_format : Int32
  tolerance_half_counts : Int32
  accuracy_base_hundredths_percent : Int32
  accuracy_exponent : Int32
  direction_raw : Byte
  characteristics_flags_raw : Byte
  nominal_raw : Byte?
  normal_max_raw : Byte?
  normal_min_raw : Byte?
  sensor_max_raw : Byte
  sensor_min_raw : Byte
  raw : Bytes
}

///|
pub extend SdrCalibrationMetadata with Eq::{equal, not_equal}

///|
pub extend SdrCalibrationMetadata with @debug.Debug::{to_repr}

///|
pub fn SdrCalibrationMetadata::direction_label(self : SdrCalibrationMetadata) -> String? {
  match self.direction_raw {
    0 => Some("unspecified or not applicable")
    1 => Some("input")
    2 => Some("output")
    _ => None
  }
}

///|
/// Expose exactly what is stored without applying conversion, estimating
/// accuracy, querying a factor, or changing live name/route resolution.
pub fn SdrRecord::stored_calibration(self : SdrRecord) -> SdrCalibrationMetadata? raise ProtocolError {
  guard self.record_type == 1 && self.saved_reading_sensor() is Some(sensor) &&
    sensor.analog_format != 3 && sensor.conversion is Some(conversion) else {
    return None
  }
  let d = self.data
  let packed = d[23].to_int()
  let flags = d[25]
  Some({
    conversion,
    analog_format: sensor.analog_format,
    tolerance_half_counts: d[20].to_int() & 63,
    accuracy_base_hundredths_percent: (d[22].to_int() & 63) | ((packed & 0xf0) << 2),
    accuracy_exponent: (packed >> 2) & 3,
    direction_raw: d[23] & 3,
    characteristics_flags_raw: flags,
    nominal_raw: if (flags & 1) != 0 { Some(d[26]) } else { None },
    normal_max_raw: if (flags & 2) != 0 { Some(d[27]) } else { None },
    normal_min_raw: if (flags & 4) != 0 { Some(d[28]) } else { None },
    sensor_max_raw: d[29],
    sensor_min_raw: d[30],
    raw: slice(d, 18, 31),
  })
}
