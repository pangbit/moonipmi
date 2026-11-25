///|
/// One Product Area field comparison. A missing value makes a field
/// not comparable, including when both independent captures lack it.
#derive(Eq, @debug.Debug)
pub(all) enum FruIdentityFieldComparison {
  SameReadable(String)
  DifferentReadable(before~ : String, after~ : String)
  NotComparable(before~ : String?, after~ : String?)
}

///|
pub extend FruIdentityFieldComparison with Eq::{equal, not_equal}

///|
pub extend FruIdentityFieldComparison with @debug.Debug::{to_repr}

///|
/// The serial and asset tag are compared independently. This result does
/// not say that the images belong to the same slot, device or time.
#derive(Eq, @debug.Debug)
pub struct FruProductIdentityComparison {
  serial_number : FruIdentityFieldComparison
  asset_tag : FruIdentityFieldComparison
}

///|
pub extend FruProductIdentityComparison with Eq::{equal, not_equal}

///|
pub extend FruProductIdentityComparison with @debug.Debug::{to_repr}

///|
fn compare_fru_identity_field(
  prior : String?,
  current : String?,
) -> FruIdentityFieldComparison {
  match (prior, current) {
    (Some(before), Some(after)) if before == after => SameReadable(before)
    (Some(before), Some(after)) => DifferentReadable(before~, after~)
    _ => NotComparable(before=prior, after=current)
  }
}

///|
/// Compare readable Product Area text exactly with no case, whitespace,
/// Unicode normalization, fallback or identity inference.
pub fn FruProductIdentity::compare(
  self : FruProductIdentity,
  after : FruProductIdentity,
) -> FruProductIdentityComparison {
  {
    serial_number: compare_fru_identity_field(self.serial_number, after.serial_number),
    asset_tag: compare_fru_identity_field(self.asset_tag, after.asset_tag),
  }
}
