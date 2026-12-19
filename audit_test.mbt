///|
test "handoff at the same tick never double counts" {
  let r = @concurrency_audit.audit(
    "trace\t1\tms\t3\tcomplete\njob\ta\t3\t10\t20\njob\tb\t2\t20\t30\nlimit\t20\t2\n",
  )
  assert_eq(r.verdict, Within)
  assert_eq(r.peak_lower, 3L)
  assert_eq(r.peak_upper, 3L)
  assert_eq(r.spans.length(), 2)
  assert_eq(r.spans[1].capacity, 2L)
  assert_eq(r.definite_ticks, 0L)
}

///|
test "vague times defeat a binary verdict" {
  let r = @concurrency_audit.audit(
    "trace\t1\tticks\t1\tcomplete\njob\tA\t1\t0\t0\t4\t6\njob\tB\t1\t5\t7\t9\t10",
  )
  assert_eq(r.verdict, Uncertain)
  assert_eq(r.definite_ticks, 0L)
  assert_eq(r.possible_ticks, 1L)
  assert_eq(r.peak_lower, 1L)
  assert_eq(r.peak_upper, 2L)
  assert_true(r.definite is None)
  guard r.possible_only is Some(e) else { fail("missing conditional witness") }
  assert_eq(e.window.start, 5L)
  assert_eq(e.window.finish, 6L)
  assert_eq(e.jobs.map(job => job.id), ["A", "B"])
}

///|
test "a partial trace never certifies compliance" {
  let r = @concurrency_audit.audit(
    "trace\t1\tus\t2\tpartial\njob\tbusy\t1\t0\t4",
  )
  assert_eq(r.verdict, Uncertain)
  assert_true(r.possible_only is None)
  let excess = @concurrency_audit.audit(
    "trace\t1\tus\t2\tpartial\njob\tbusy\t3\t0\t4",
  )
  assert_eq(excess.verdict, Exceeded)
  assert_eq(excess.definite_ticks, 4L)
}

///|
test "heaviest first yields a minimal deterministic set" {
  let input = "trace\t1\tns\t7\tcomplete\njob\tz\t3\t0\t10\njob\tA\t3\t0\t10\njob\tR\t5\t0\t10\njob\ts\t1\t0\t10"
  let r = @concurrency_audit.audit(input)
  guard r.definite is Some(w) else { fail("missing overload") }
  assert_eq(w.weight, 8L)
  assert_eq(w.jobs.map(job => job.id), ["R", "A"])
  assert_eq(r.peak_lower, 12L)
  assert_eq(r.definite_ticks, 10L)
  assert_eq(r.possible_ticks, 10L)
}

///|
test "irrelevant limits outside observation window do not extend the trace" {
  let r = @concurrency_audit.audit(
    "trace\t1\tms\t5\tcomplete\nlimit\t101\t0\njob\tworker\t3\t10\t20\nlimit\t4\t3\nlimit\t12\t0\nlimit\t16\t4",
  )
  assert_eq(r.first, 10L)
  assert_eq(r.last, 20L)
  assert_eq(r.spans.length(), 3)
  assert_eq(r.definite_ticks, 4L)
  assert_eq(r.spans[1].capacity, 0L)
}

///|
test "overlapping endpoint ranges allow vanishing jobs" {
  let r = @concurrency_audit.audit(
    "trace\t1\tms\t0\tcomplete\njob\tj\t1\t2\t6\t4\t8",
  )
  assert_eq(r.peak_lower, 0L)
  assert_eq(r.peak_upper, 1L)
  assert_eq(r.possible_ticks, 6L)
  assert_eq(r.verdict, Uncertain)
}

///|
test "same-tick empty jobs take no slots" {
  let r = @concurrency_audit.audit(
    "trace\t1\tms\t0\tcomplete\njob\tinstant\t4\t12\t12",
  )
  assert_eq(r.spans.length(), 0)
  assert_eq(r.verdict, Within)
  assert_eq(r.peak_upper, 0L)
}

///|
test "tick precision does not stop at 53 bits" {
  let r = @concurrency_audit.audit(
    "trace\t1\tns\t1\tcomplete\njob\tA\t2\t9223372036854775806\t9223372036854775807",
  )
  assert_eq(r.last, 9223372036854775807L)
  assert_eq(r.definite_ticks, 1L)
}

///|
test "comments, tabs, CRLF and Unicode" {
  let r = @concurrency_audit.audit(
    "# a comment\r\n\r\ntrace\t1\tms\t1\tcomplete\r\njob\t处理队列 ①\t2\t1\t2\r\n",
  )
  guard r.definite is Some(w) else { fail("missing witness") }
  assert_eq(w.jobs[0].id, "处理队列 ①")
}

///|
test "empty and invalid traces cannot silently pass" {
  let header = "trace\t1\tms\t2\tcomplete\n"
  for
    input in [
      "",
      "# nothing",
      header,
      "trace\t2\tms\t2\tcomplete\njob\ta\t1\t1\t2",
      "trace\t1\tdays\t2\tcomplete\njob\ta\t1\t1\t2",
      "trace\t1\tms\t-1\tpartial\njob\ta\t1\t1\t2",
      "trace\t1\tms\t2\tassumed\njob\ta\t1\t1\t2",
      header + "job\tA\t0\t0\t1",
      header + "job\t\t1\t0\t1",
      header + "job\t a\t1\t0\t1",
      header + "job\ta\t3\t1\t0",
      header + "job\tA\t1\t9223372036854775808\t9223372036854775809",
      header + "job\tA\t1\t1\t2\njob\tA\t2\t3\t5",
      header + "job\tA\t1\t7\t8\t3\t4",
      header + "job\tA\t1\t0\t4\nlimit\t1\t1\nlimit\t1\t2",
      header + "job\tA\t1\t0\t1\t",
      header + "job\tA\t2\t0\t0x13",
      header + "unknown\tB\t2\t1\t3",
    ] {
    let result = Ok(@concurrency_audit.audit(input)) catch { e => Err(e) }
    assert_true(result is Err(_))
  }
}

///|
test "public typed API checks trace invariants" {
  let trace = @concurrency_audit.parse(
    "trace\t1\ts\t2\tcomplete\njob\ta\t2\t1\t5",
  )
  let ok = @concurrency_audit.analyze(trace)
  assert_eq(ok.verdict, Within)
  trace.jobs.push(trace.jobs[0])
  let bad = Ok(@concurrency_audit.analyze(trace)) catch { e => Err(e) }
  assert_true(bad is Err(_))
}
