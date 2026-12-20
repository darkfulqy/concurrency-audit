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

///|
test "Unicode whitespace is allowed inside IDs but not at their edges" {
  let head = "trace\t1\tms\t1\tcomplete\njob\t"
  for edge in ["\u{00a0}", "\u{2003}", "\u{3000}", "\u{202f}"] {
    for id in [edge + "file", "file" + edge, edge] {
      let r = Ok(@concurrency_audit.parse(head + id + "\t1\t0\t1")) catch {
        e => Err(e)
      }
      assert_true(r is Err(@concurrency_audit.Invalid(2, _)))
    }
    let valid = @concurrency_audit.parse(
      head + "中" + edge + "文" + "\t1\t0\t1",
    )
    assert_eq(valid.jobs[0].id, "中" + edge + "文")
  }
}

///|
test "equal weights use code units even when scalar order differs" {
  let report = @concurrency_audit.audit(
    "trace\t1\tms\t1\tcomplete\njob\t｡\t2\t0\t2\njob\t😀\t2\t0\t2",
  )
  guard report.definite is Some(w) else { fail("missing witness") }
  assert_eq(w.jobs[0].id, "😀")
}

///|
test "same-tick capacity change applies to arrivals after the release" {
  let data = "trace\t1\ts\t1\tcomplete\njob\tA\t1\t0\t10\njob\tB\t1\t10\t20\nlimit\t10\t"
  assert_eq(@concurrency_audit.audit(data + "1").verdict, Within)
  let reduced = @concurrency_audit.audit(data + "0")
  assert_eq(reduced.verdict, Exceeded)
  assert_eq(reduced.definite_ticks, 10L)
  guard reduced.definite is Some(w) else { fail("missing capacity witness") }
  assert_eq(w.jobs.map(j => j.id), ["B"])
}

///|
test "typed traces reject invalid settings without TSV parsing" {
  let base = @concurrency_audit.parse(
    "trace\t1\tms\t2\tcomplete\njob\tA\t1\t1\t3",
  )
  let bad : Array[@concurrency_audit.Trace] = [
    { ..base, initial: -1L, },
    { ..base, changes: [{ at: 1L, slots: 1L, }, { at: 1L, slots: 2L, }], },
    { ..base, changes: [{ at: -1L, slots: 2L, }], },
    { ..base, jobs: [{ ..base.jobs[0], weight: -1L, }], },
    { ..base, jobs: [{ ..base.jobs[0], id: "\u{3000}task", }], },
  ]
  for t in bad {
    let result = Ok(@concurrency_audit.analyze(t)) catch { e => Err(e) }
    assert_true(result is Err(@concurrency_audit.Invalid(0, _)))
  }
}
