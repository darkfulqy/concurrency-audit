///|
priv struct Event {
  tick : Int64
  delta_lower : Int64
  delta_upper : Int64
  new_limit : Int64?
}

///|
fn occupancy(tick : Int64, lower : Int64, upper : Int64) -> Event {
  { tick, delta_lower: lower, delta_upper: upper, new_limit: None, }
}

///|
/// All feasible lifetimes contain [start_max, finish_min). Their union is
/// [start_min, finish_max). An empty must-run interval contributes no events.
fn events_for(trace : Trace) -> Array[Event] {
  let events : Array[Event] = []
  for job in trace.jobs {
    let w = job.weight
    if job.start_min == job.start_max && job.finish_min == job.finish_max {
      events.push(occupancy(job.start_min, w, w))
      events.push(occupancy(job.finish_max, -w, -w))
    } else {
      events.push(occupancy(job.start_min, 0L, w))
      events.push(occupancy(job.finish_max, 0L, -w))
      if job.start_max < job.finish_min {
        events.push(occupancy(job.start_max, w, 0L))
        events.push(occupancy(job.finish_min, -w, 0L))
      }
    }
  }
  for change in trace.changes {
    events.push({
      tick: change.at,
      delta_lower: 0L,
      delta_upper: 0L,
      new_limit: Some(change.slots),
    })
  }
  events.sort_by((a, b) => a.tick.compare(b.tick))
  events
}

///|
/// Compare UTF-16 code units first. The default String ordering compares
/// lengths first on some targets, which changes the reported witness.
fn compare_ids(a : String, b : String) -> Int32 {
  let common = if a.length() < b.length() { a.length() } else { b.length() }
  for i in 0..<common {
    let order = a.at(i).compare(b.at(i))
    if order != 0 {
      return order
    }
  }
  a.length().compare(b.length())
}

///|
fn witness(jobs : Array[Job], window : Span, certain~ : Bool) -> Witness {
  let tick = window.start
  let candidates = jobs.filter(job => {
    if certain {
      job.start_max <= tick && tick < job.finish_min
    } else {
      job.start_min <= tick && tick < job.finish_max
    }
  })
  candidates.sort_by((a, b) => {
    if a.weight == b.weight {
      compare_ids(a.id, b.id)
    } else {
      b.weight.compare(a.weight)
    }
  })
  let chosen = []
  let mut total = 0L
  for job in candidates {
    chosen.push(job)
    total += job.weight
    if total > window.capacity {
      break
    }
  }
  { window, jobs: chosen, weight: total, }
}

///|
fn sweep(trace : Trace) -> Report {
  let events = events_for(trace)
  let mut first = trace.jobs[0].start_min
  let mut last = trace.jobs[0].finish_max
  for job in trace.jobs {
    first = if job.start_min < first { job.start_min } else { first }
    last = if job.finish_max > last { job.finish_max } else { last }
  }
  let mut lower = 0L
  let mut upper = 0L
  let mut peak_lower = 0L
  let mut peak_upper = 0L
  let mut definite_ticks = 0L
  let mut possible_ticks = 0L
  let mut definite : Witness? = None
  let mut possible_only : Witness? = None
  let mut capacity = trace.initial
  let mut i = 0
  let spans : Array[Span] = []
  while i < events.length() {
    let start = events[i].tick
    // Applying a whole timestamp before sampling avoids phantom overlaps
    // when a release, acquisition and capacity change share the same tick.
    while i < events.length() && events[i].tick == start {
      let e = events[i]
      lower += e.delta_lower
      upper += e.delta_upper
      if e.new_limit is Some(limit) {
        capacity = limit
      }
      i += 1
    }
    if start >= last || i == events.length() {
      break
    }
    if start < first {
      continue
    }
    let finish = events[i].tick
    let span : Span = { start, finish, capacity, lower, upper, }
    spans.push(span)
    if lower > peak_lower {
      peak_lower = lower
    }
    if upper > peak_upper {
      peak_upper = upper
    }
    if upper > capacity {
      possible_ticks += finish - start
      if lower > capacity {
        definite_ticks += finish - start
        if definite is None {
          definite = Some(witness(trace.jobs, span, certain=true))
        }
      } else if possible_only is None {
        possible_only = Some(witness(trace.jobs, span, certain=false))
      }
    }
  }
  let verdict = if definite_ticks > 0L {
    Exceeded
  } else if !trace.complete || possible_ticks > 0L {
    Uncertain
  } else {
    Within
  }
  {
    verdict,
    unit: trace.unit,
    complete: trace.complete,
    job_count: trace.jobs.length(),
    first,
    last,
    peak_lower,
    peak_upper,
    definite_ticks,
    possible_ticks,
    shortfall: shortfall_in(spans),
    definite,
    possible_only,
    spans,
  }
}

///|
/// Check a typed trace without mutating its inputs. The sweep requires
/// O(n log n) time and O(n) space, including at most two witness extractions.
pub fn analyze(trace : Trace) -> Report raise AuditError {
  validate(trace)
  sweep(trace)
}

///|
/// Decode, validate and evaluate one TSV trace.
pub fn audit(text : String) -> Report raise AuditError {
  sweep(parse(text))
}
