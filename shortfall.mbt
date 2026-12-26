///|
/// Missing slots measured against the capacity in effect at each tick.
/// The peak is a slot count. The integral is in slots times the trace unit.
/// Both bounds cover only the jobs present in the trace.
#derive(@debug.Debug, Eq, @json.ToJson)
pub struct Shortfall {
  peak_lower : Int64
  peak_upper : Int64
  slot_ticks_lower : @bigint.BigInt
  slot_ticks_upper : @bigint.BigInt
}

///|
fn shortfall_in(spans : Array[Span]) -> Shortfall {
  let mut peak_lower = 0L
  let mut peak_upper = 0L
  let mut slot_ticks_lower = @bigint.BigInt::from_int64(0L)
  let mut slot_ticks_upper = @bigint.BigInt::from_int64(0L)
  for span in spans {
    if span.upper <= span.capacity {
      continue
    }
    let upper = span.upper - span.capacity
    let lower = span.lower - span.capacity
    if upper > peak_upper {
      peak_upper = upper
    }
    if lower > peak_lower {
      peak_lower = lower
    }
    // A legal timestamp can be Int64::max_value. Widen before multiplying,
    // even for a shortfall of just two slots.
    let length = @bigint.BigInt::from_int64(span.finish - span.start)
    slot_ticks_upper += @bigint.BigInt::from_int64(upper) * length
    if lower > 0L {
      slot_ticks_lower += @bigint.BigInt::from_int64(lower) * length
    }
  }
  { peak_lower, peak_upper, slot_ticks_lower, slot_ticks_upper, }
}
