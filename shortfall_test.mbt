///|
test "equal durations can have very different capacity costs" {
  let base = "trace\t1\tms\t2\tcomplete\njob\tjob-a\t"
  let first = @concurrency_audit.audit(base + "3\t0\t10")
  let second = @concurrency_audit.audit(base + "9\t0\t10")
  assert_eq(first.definite_ticks, second.definite_ticks)
  assert_eq(first.shortfall.slot_ticks_lower.to_string(), "10")
  assert_eq(second.shortfall.slot_ticks_lower.to_string(), "70")
  assert_eq(second.shortfall.peak_lower, 7L)
}

///|
test "the worst shortage need not occur at the highest occupancy" {
  let r = @concurrency_audit.audit(
    "trace\t1\ts\t8\tcomplete\njob\ta\t8\t0\t1\nlimit\t1\t1\njob\tb\t6\t1\t4",
  )
  assert_eq(r.peak_upper, 8L)
  assert_eq(r.shortfall.peak_lower, 5L)
  assert_eq(r.shortfall.peak_upper, 5L)
  assert_eq(r.shortfall.slot_ticks_lower.to_string(), "15")
  assert_eq(r.shortfall.slot_ticks_upper.to_string(), "15")
}

///|
test "slot-time stays exact above the signed 64-bit range" {
  let r = @concurrency_audit.audit(
    "trace\t1\tns\t0\tcomplete\njob\ta\t1000000\t0\t9223372036854775807",
  )
  let want = "9223372036854775807000000"
  assert_eq(r.shortfall.slot_ticks_upper.to_string(), want)
  guard @json.to_json(r.shortfall) is Object(data) else {
    fail("shortfall fields")
  }
  assert_true(data["slot_ticks_lower"] is String(v) && v == want)
}

///|
test "partial traces describe only observed jobs" {
  let r = @concurrency_audit.audit(
    "trace\t1\tus\t2\tpartial\njob\ta\t4\t0\t4\t3\t6",
  )
  assert_eq(r.verdict, Uncertain)
  assert_eq((r.shortfall.peak_lower, r.shortfall.peak_upper), (0L, 2L))
  assert_eq(r.shortfall.slot_ticks_lower.to_string(), "0")
  assert_eq(r.shortfall.slot_ticks_upper.to_string(), "12")
}
