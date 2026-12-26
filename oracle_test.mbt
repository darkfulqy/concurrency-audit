///|
/// Enumerate all concrete windows, even empty ones. This reference never
/// constructs sweep events and does not use the production bound formulas.
fn possible_runs(job : @concurrency_audit.Job) -> Array[Array[Int64]] {
  let options = []
  for start in job.start_min.to_int()..<(job.start_max.to_int() + 1) {
    for finish in job.finish_min.to_int()..<(job.finish_max.to_int() + 1) {
      if finish < start {
        continue
      }
      let slots = Array::make(3, 0L)
      for tick in start..<finish {
        slots[tick] = job.weight
      }
      options.push(slots)
    }
  }
  options
}

///|
fn windows(
  id : String,
  weight : Int64,
) -> Array[(@concurrency_audit.Job, Array[Array[Int64]])] {
  let cases = []
  for s in 0..<4 {
    for t in s..<4 {
      for u in 0..<4 {
        for v in u..<4 {
          let job : @concurrency_audit.Job = {
            id,
            weight,
            start_min: s.to_int64(),
            start_max: t.to_int64(),
            finish_min: u.to_int64(),
            finish_max: v.to_int64(),
          }
          let runs = possible_runs(job)
          if !runs.is_empty() {
            cases.push((job, runs))
          }
        }
      }
    }
  }
  cases
}

///|
test "exhaustive independent two-job schedules with a capacity drop" {
  let xs = windows("x", 1L)
  let ys = windows("y", 2L)
  let mut count = 0
  for pair_x in xs {
    let (x, x_runs) = pair_x
    for pair_y in ys {
      let (y, y_runs) = pair_y
      let mut min_excess = 4L
      let mut max_excess = 0L
      let mut min_area = 9L
      let mut max_area = 0L
      let mut min_gap = 4L
      let mut max_gap = 0L
      let mut min_peak = 4L
      let mut max_peak = 0L
      for a in x_runs {
        for b in y_runs {
          let mut excess = 0L
          let mut peak = 0L
          let mut area = 0L
          let mut gap = 0L
          for tick in 0..<3 {
            let weight = a[tick] + b[tick]
            let capacity = if tick < 2 { 2L } else { 1L }
            if weight > capacity {
              excess += 1L
              area += weight - capacity
              if weight - capacity > gap {
                gap = weight - capacity
              }
            }
            if weight > peak {
              peak = weight
            }
          }
          if area < min_area {
            min_area = area
          }
          if area > max_area {
            max_area = area
          }
          if gap < min_gap {
            min_gap = gap
          }
          if gap > max_gap {
            max_gap = gap
          }
          if peak < min_peak {
            min_peak = peak
          }
          if peak > max_peak {
            max_peak = peak
          }
          if excess < min_excess {
            min_excess = excess
          }
          if excess > max_excess {
            max_excess = excess
          }
        }
      }
      let r = @concurrency_audit.analyze({
        unit: "ticks",
        initial: 2L,
        complete: true,
        jobs: [x, y],
        changes: [{ at: 2L, slots: 1L, }],
      })
      assert_eq((r.peak_lower, r.peak_upper), (min_peak, max_peak))
      assert_eq((r.definite_ticks, r.possible_ticks), (min_excess, max_excess))
      assert_eq(r.shortfall.peak_lower, min_gap)
      assert_eq(r.shortfall.peak_upper, max_gap)
      assert_eq(r.shortfall.slot_ticks_lower.to_string(), min_area.to_string())
      assert_eq(r.shortfall.slot_ticks_upper.to_string(), max_area.to_string())
      if min_excess > 0L {
        assert_eq(r.verdict, Exceeded)
      } else if max_excess > 0L {
        assert_eq(r.verdict, Uncertain)
      } else {
        assert_eq(r.verdict, Within)
      }
      for item in [r.definite, r.possible_only] {
        if item is Some(w) {
          assert_true(w.weight > w.window.capacity)
          for j in w.jobs {
            assert_true(w.weight - j.weight <= w.window.capacity)
          }
        }
      }
      count += 1
    }
  }
  assert_eq(count, 7225)
}
