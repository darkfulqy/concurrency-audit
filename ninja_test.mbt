///|
let v7 = "# ninja log v7\n"

///|
test "one Ninja command can produce several outputs" {
  let log = v7 +
    "1\t117\t1798261208760177792\talpha.h\t605e1ce0bd4d985c\n" +
    "1\t117\t1798261208760177792\talpha.cc\t605e1ce0bd4d985c\n" +
    "117\t226\t1798261208876801957\tbeta.txt\tb64a0170d8f1c06c\n"
  let tsv = @concurrency_audit.ninja_tsv(log, previous="", slots=1)
  assert_false(tsv.contains("alpha"))
  let report = @concurrency_audit.audit(tsv)
  assert_false(report.complete)
  assert_eq(report.verdict, Uncertain)
  assert_eq((report.peak_lower, report.peak_upper), (1L, 2L))
  assert_eq((report.definite_ticks, report.possible_ticks), (0L, 116L))
}

///|
test "identical timestamps with distinct commands prove overlap" {
  let log = v7 +
    "0\t20\t-1\tone\tffffffffffffffff\n" +
    "0\t20\t0\ttwo\t0\n" +
    "0\t20\t0\tthree\t0FFFFFFFFFFFFFFF\n"
  let r = @concurrency_audit.audit(
    @concurrency_audit.ninja_tsv(log, previous="", slots=2),
  )
  assert_eq(r.verdict, Exceeded)
  assert_eq(r.peak_lower, 3L)
  assert_eq(r.definite_ticks, 20L)
}

///|
test "snapshot boundary excludes old runs including a rebuilt path" {
  let before = v7 + "4\t100\t0\tbuild/老.o\tabc\n"
  let now = before + "1\t2\t2\tbuild/老.o\tabc\n"
  let tsv = @concurrency_audit.ninja_tsv(now, previous=before, slots=1)
  assert_eq(tsv, "trace\t1\tms\t1\tpartial\njob\tninja-L3\t1\t1\t2\n")
  let r = @concurrency_audit.audit(tsv)
  assert_eq((r.first, r.last, r.job_count), (1L, 2L, 1))
  assert_eq(r.verdict, Uncertain)
}

///|
test "separate outputs can be interleaved and hashes compare by value" {
  let log = "# ninja log v7\r\n5\t15\t1\tone\t0abc\r\n6\t7\t0\t中间\t1\r\n5\t15\t3\ttwo\tABC\r\n"
  let r = @concurrency_audit.audit(
    @concurrency_audit.ninja_tsv(log, previous="", slots=1),
  )
  assert_eq((r.peak_lower, r.peak_upper), (2L, 3L))
  assert_eq((r.definite_ticks, r.possible_ticks), (1L, 10L))
}

///|
test "a zero-tick job cannot prove positive occupancy" {
  let log = v7 + "1\t1\t0\tfile name\tf\n"
  let r = @concurrency_audit.audit(
    @concurrency_audit.ninja_tsv(log, previous="", slots=0),
  )
  assert_eq((r.peak_lower, r.peak_upper), (0L, 0L))
  assert_eq(r.verdict, Uncertain)
}

///|
test "reject stale, partial and unsupported snapshots" {
  let a = "0\t4\t1\tone\tff\n"
  let b = "1\t4\t1\ttwo\t0\n"
  for
    (before, after, line) in [
      (v7 + a, v7 + b, 0),
      (v7 + a, v7 + a, 0),
      (v7 + "1", v7 + b, 0),
      ("", "# ninja log v6\n" + a, 1),
      ("", v7, 0),
      ("", v7 + a + a, 3),
      ("", v7 + a + "\n", 3),
      ("", v7 + "1\t3\t2\tx\taa", 0),
      ("", v7 + "1\t3\t2\tx\n", 2),
      ("", v7 + "5\t3\t2\tx\tf\n", 2),
      ("", v7 + "0\t2147483648\t0\tx\tf\n", 2),
      ("", v7 + "1\t2\tbad\tx\tf\n", 2),
      ("", v7 + "1\t2\t0\t\tf\n", 2),
      ("", v7 + "1\t2\t0\tx\tg\n", 2),
      ("", v7 + "1\t2\t0\tx\t10000000000000000\n", 2),
    ] {
    let rejected = try {
      ignore(@concurrency_audit.ninja_tsv(after, previous=before, slots=1))
      false
    } catch {
      @concurrency_audit.Invalid(n, _) => n == line
    }
    assert_true(rejected)
  }
}
