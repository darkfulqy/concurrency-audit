///|
/// A row is malformed or incompatible with the rest of the trace.
/// A zero line number denotes a whole-trace error or invalid API input.
#derive(@debug.Debug, Eq)
pub suberror AuditError {
  Invalid(Int32, String)
}

///|
/// A job consumes weight slots for [start, finish). Timestamps are inclusive
/// uncertainty bounds on event times. Each realization requires start <= finish.
#derive(@debug.Debug, Eq, @json.ToJson)
pub(all) struct Job {
  id : String
  weight : Int64
  start_min : Int64
  start_max : Int64
  finish_min : Int64
  finish_max : Int64
}

///|
/// A new nonnegative capacity, effective at the stated tick.
#derive(@debug.Debug, Eq, @json.ToJson)
pub(all) struct Change {
  at : Int64
  slots : Int64
}

///|
/// Set complete only if the input covers every job drawing from the pool.
#derive(@debug.Debug, Eq, @json.ToJson)
pub(all) struct Trace {
  unit : String
  complete : Bool
  initial : Int64
  jobs : Array[Job]
  changes : Array[Change]
}

///|
/// Occupancy of the observed jobs during one half-open interval.
/// The upper bound does not account for jobs missing from a partial trace.
#derive(@debug.Debug, Eq, @json.ToJson)
pub struct Span {
  start : Int64
  finish : Int64
  capacity : Int64
  lower : Int64
  upper : Int64
}

///|
/// The heaviest jobs first, with ID as a stable tie-breaker. A shortest
/// prefix exceeding capacity has the smallest possible number of jobs.
#derive(@debug.Debug, Eq, @json.ToJson)
pub struct Witness {
  window : Span
  jobs : Array[Job]
  weight : Int64
}

///|
/// Three-way outcome. A partial trace can prove a violation but cannot pass.
#derive(@debug.Debug, Eq)
pub(all) enum Verdict {
  Within
  Exceeded
  Uncertain
}

///|
pub impl @json.ToJson for Verdict with fn to_json(self) {
  match self {
    Within => @json.to_json("within")
    Exceeded => @json.to_json("exceeded")
    Uncertain => @json.to_json("uncertain")
  }
}

///|
/// Durations are measured only between the first possible start and last
/// possible finish. possible_ticks includes time counted in definite_ticks.
/// Spans cover [first, last). Earlier limit updates still set the opening capacity.
#derive(@debug.Debug, Eq, @json.ToJson)
pub struct Report {
  verdict : Verdict
  unit : String
  complete : Bool
  job_count : Int32
  first : Int64
  last : Int64
  peak_lower : Int64
  peak_upper : Int64
  definite_ticks : Int64
  possible_ticks : Int64
  shortfall : Shortfall
  definite : Witness?
  possible_only : Witness?
  spans : Array[Span]
}
