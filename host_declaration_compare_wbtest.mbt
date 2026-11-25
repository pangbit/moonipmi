///|
fn comparison_spmi(kind : Byte, first : Byte, second : Byte) -> Bytes {
  let data = spmi_fixture(kind, 0, 0).to_array()
  data[38] = first
  data[39] = second
  data[9] = 0
  data[9] = checksum(data[:])
  Bytes::from_array(data)
}

///|
test "saved host declaration comparison does not make reserved interface numbers agree" {
  let kinds : Array[Byte] = [0, 1, 2, 3, 4, 0xfe, 0xff]
  for left in kinds {
    for right in kinds {
      let actual = compare_saved_host_declarations(comparison_spmi(left, 1, 0x50), type38_fixture(right, 0x15, b""))
      let left_known = left >= 1 && left <= 4
      let right_known = right >= 1 && right <= 4
      let expected = if !left_known || !right_known { UnknownOrIncomparable } else if left == right {
        SameDeclaredField
      } else {
        DistinctDeclaredFields
      }
      assert_eq((actual.spmi_interface_raw, actual.smbios_interface_raw), (left, right))
      assert_eq(actual.interface_relation, expected)
      assert_eq(actual.revision_relation, SameDeclaredField)
    }
  }
}

///|
test "saved host declaration comparison compares only shared BCD revision precision" {
  let versions : Array[(Byte, Byte, Byte, HostDeclarationRelation)] = [
    (1, 0x50, 0x15, SameDeclaredField),
    (2, 0x00, 0x20, SameDeclaredField),
    (2, 0x00, 0x21, DistinctDeclaredFields),
    (1, 0x51, 0x15, UnknownOrIncomparable),
    (1, 0xa0, 0x15, UnknownOrIncomparable),
    (1, 0x50, 0x1a, UnknownOrIncomparable),
    (0, 0, 0, UnknownOrIncomparable),
    (0x11, 0x50, 0x15, UnknownOrIncomparable),
  ]
  for row in versions {
    let (major, minor, other, expected) = row
    let report = compare_saved_host_declarations(comparison_spmi(1, major, minor), type38_fixture(1, other, b""))
    assert_eq(report.interface_relation, SameDeclaredField)
    assert_eq(report.revision_relation, expected)
    assert_eq(report.spmi_revision_raw, Bytes::from_array([major, minor]))
    assert_eq(report.smbios_revision_raw, other)
  }
}
