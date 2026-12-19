///|
test "one leading UTF-8 signature is accepted everywhere" {
  let s = "trace\t1\tus\t1\tcomplete\njob\tA\t1\t0\t1"
  let baseline = @concurrency_audit.audit(s)
  assert_eq(@concurrency_audit.audit("\u{feff}" + s), baseline)
}

///|
test "a late start bound beyond both finish bounds is never mandatory" {
  let r = @concurrency_audit.audit(
    "trace\t1\ts\t0\tcomplete\njob\ta\t1\t0\t10\t5\t5",
  )
  assert_eq(r.definite_ticks, 0L)
  assert_eq(r.possible_ticks, 5L)
  assert_eq(r.verdict, Uncertain)
}

///|
test "equal weights are ordered by ID independent of row order" {
  let h = "trace\t1\tms\t1\tcomplete\n"
  let x = "job\taa\t2\t0\t6\n"
  let y = "job\tb\t2\t0\t6\n"
  let first = @concurrency_audit.audit(h + x + y)
  let second = @concurrency_audit.audit(h + y + x)
  assert_eq(first, second)
  guard first.definite is Some(w) else { fail("missing witness") }
  assert_eq(w.jobs[0].id, "aa")
}

///|
test "typed and text APIs agree, including JSON integer fields" {
  let input = "trace\t1\tns\t5\tcomplete\njob\tβ\t4\t7\t9\nlimit\t7\t3"
  let r = @concurrency_audit.analyze(@concurrency_audit.parse(input))
  assert_eq(r, @concurrency_audit.audit(input))
  guard @json.to_json(r) is Object(obj) else { fail("expected object") }
  assert_true(obj["first"] is String("7"))
  assert_eq(obj["job_count"], @json.to_json(1))
  assert_true(obj["verdict"] is String("exceeded"))
  assert_true(@json.to_json(@concurrency_audit.Within) is String("within"))
  assert_true(
    @json.to_json(@concurrency_audit.Uncertain) is String("uncertain"),
  )
  guard obj["definite"] is Object(w) else { fail("expected witness") }
  assert_true(w["weight"] is String("4"))
}

///|
test "bad capacities, record sizes and controls are rejected" {
  let h = "trace\t1\ts\t2\tcomplete\njob\ta\t1\t2\t3\n"
  for
    s in [
      "trace\t1\ts\t1000001\tcomplete\njob\tX\t1\t0\t0",
      h + "limit\t8",
      h + "limit\t8\t1000001",
      h + "limit\t8\t",
      h + "job\tx\u{0085}b\t1\t2\t3",
      h + "job\tx\u{001b}b\t1\t2\t3",
      h + "job\tb\t1\t1\t00000000000000000001",
      h + "job\t" + String::make(129, 'x') + "\t1\t1\t3",
      h + String::make(513, 'y'),
    ] {
    let result = Ok(@concurrency_audit.audit(s)) catch { e => Err(e) }
    assert_true(result is Err(_))
  }
  let result = Ok(
    @concurrency_audit.analyze({
      unit: "s",
      initial: 0L,
      complete: true,
      jobs: [],
      changes: [],
    }),
  ) catch {
    e => Err(e)
  }
  assert_true(result is Err(_))
}
