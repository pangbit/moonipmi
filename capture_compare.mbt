///|
fn[T] unpaired_capture_rows(
  records : Array[T],
  other : Array[T],
  key : (T) -> Bytes,
) -> Array[T] {
  let counts : Map[Bytes, Int32] = Map([])
  for row in other {
    let bytes = key(row)
    counts[bytes] = counts.get(bytes).unwrap_or(0) + 1
  }
  let unmatched : Array[T] = []
  for row in records {
    let bytes = key(row)
    let remaining = counts.get(bytes).unwrap_or(0)
    if remaining == 0 {
      unmatched.push(row)
    } else {
      counts[bytes] = remaining - 1
    }
  }
  unmatched
}
