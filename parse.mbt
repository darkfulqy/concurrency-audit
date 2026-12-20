///|
/// Bounds keep event counts and the sum of weights in range on all targets.
const MAX_ROWS = 100_000

///|
const MAX_SLOTS : Int64 = 1_000_000L

///|
fn number(value : StringView, line : Int32) -> Int64 raise AuditError {
  if value.is_empty() || value.length() > 19 {
    raise Invalid(line, "expected a decimal integer with 1 to 19 digits")
  }
  for ch in value {
    if ch < '0' || ch > '9' {
      raise Invalid(line, "expected a nonnegative decimal integer")
    }
  }
  @string.parse_int64(value, radix=10) catch {
    _ => raise Invalid(line, "integer exceeds signed 64-bit range")
  }
}

///|
fn check_header(
  unit : String,
  limit : Int64,
  line : Int32,
) -> Unit raise AuditError {
  match unit {
    "ns" | "us" | "ms" | "s" | "ticks" => ()
    _ => raise Invalid(line, "unit must be ns, us, ms, s or ticks")
  }
  if limit < 0L || limit > MAX_SLOTS {
    raise Invalid(line, "initial capacity outside 0..1000000")
  }
}

///|
fn check_job(
  job : Job,
  ids : Map[String, Bool],
  line : Int32,
) -> Unit raise AuditError {
  // String.trim() only strips ASCII whitespace by default. Inspect the two
  // boundary scalars so that internal Unicode spaces remain part of the ID.
  let invalid_id = match (job.id.iter().next(), job.id.rev_iter().next()) {
    (Some(first), Some(last)) => first.is_whitespace() || last.is_whitespace()
    _ => true
  }
  if invalid_id || job.id.length() > 128 {
    raise Invalid(
      line, "expected a nonblank ID of at most 128 UTF-16 units without edge spaces",
    )
  }
  for c in job.id {
    if c < ' ' ||
      (c >= '\u{7f}' && c <= '\u{9f}') ||
      c == '\u{2028}' ||
      c == '\u{2029}' {
      raise Invalid(line, "control character in job ID")
    }
  }
  if ids.contains(job.id) {
    raise Invalid(line, "duplicate job ID")
  }
  if job.weight < 1L || job.weight > MAX_SLOTS {
    raise Invalid(line, "weight outside 1..1000000")
  }
  if job.start_min < 0L ||
    job.finish_min < 0L ||
    job.start_min > job.start_max ||
    job.finish_min > job.finish_max ||
    job.start_min > job.finish_max {
    raise Invalid(
      line, "bounds permit no valid interval or a range is reversed",
    )
  }
  ids[job.id] = true
}

///|
fn check_change(
  change : Change,
  seen : Map[Int64, Bool],
  line : Int32,
) -> Unit raise AuditError {
  if change.at < 0L || change.slots < 0L || change.slots > MAX_SLOTS {
    raise Invalid(line, "capacity update outside the supported range")
  }
  if seen.contains(change.at) {
    raise Invalid(line, "multiple capacity changes at one tick")
  }
  seen[change.at] = true
}

///|
fn parse_job(fields : Array[StringView], line : Int32) -> Job raise AuditError {
  guard fields.length() == 5 || fields.length() == 7 else {
    raise Invalid(
      line, "job needs ID, weight and either two or four timestamps",
    )
  }
  let id = fields[1].to_owned()
  let weight = number(fields[2], line)
  let start_min = number(fields[3], line)
  if fields.length() == 5 {
    let finish = number(fields[4], line)
    {
      id,
      weight,
      start_min,
      start_max: start_min,
      finish_min: finish,
      finish_max: finish,
    }
  } else {
    {
      id,
      weight,
      start_min,
      start_max: number(fields[4], line),
      finish_min: number(fields[5], line),
      finish_max: number(fields[6], line),
    }
  }
}

///|
/// Parse UTF-8 TSV text. Data rows may appear in any order after the header.
/// The first row is trace, version 1, unit, initial capacity and coverage.
pub fn parse(text : String) -> Trace raise AuditError {
  if text.length() > 8_388_608 {
    raise Invalid(0, "input is longer than 8388608 UTF-16 units")
  }
  let jobs : Array[Job] = []
  let changes : Array[Change] = []
  let ids : Map[String, Bool] = Map([])
  let times : Map[Int64, Bool] = Map([])
  let mut header : (String, Int64, Bool)? = None
  let mut line = 0
  let content = text.strip_prefix("\u{feff}").unwrap_or(text.to_string_view())
  for raw in content.split("\n") {
    line += 1
    let row = raw.trim_end(chars="\r")
    if row.is_blank() || row.has_prefix("#") {
      continue
    }
    if row.length() > 512 {
      raise Invalid(line, "data row exceeds 512 UTF-16 units")
    }
    let fields = row.split("\t").to_array()
    if header is None {
      guard fields.length() == 5 && fields[0] == "trace" && fields[1] == "1" else {
        raise Invalid(
          line, "expected trace, 1, unit, capacity, coverage separated by tabs",
        )
      }
      let unit = fields[2].to_owned()
      let initial = number(fields[3], line)
      let complete = match fields[4].to_owned() {
        "complete" => true
        "partial" => false
        _ => raise Invalid(line, "coverage must be complete or partial")
      }
      check_header(unit, initial, line)
      header = Some((unit, initial, complete))
      continue
    }
    if jobs.length() + changes.length() >= MAX_ROWS {
      raise Invalid(line, "more than 100000 data rows")
    }
    match fields[0].to_owned() {
      "job" => {
        let job = parse_job(fields, line)
        check_job(job, ids, line)
        jobs.push(job)
      }
      "limit" => {
        guard fields.length() == 3 else {
          raise Invalid(line, "limit needs a time and capacity")
        }
        let change : Change = {
          at: number(fields[1], line),
          slots: number(fields[2], line),
        }
        check_change(change, times, line)
        changes.push(change)
      }
      _ => raise Invalid(line, "unknown record, expected job or limit")
    }
  }
  guard header is Some((unit, initial, complete)) else {
    raise Invalid(0, "missing trace header")
  }
  if jobs.is_empty() {
    raise Invalid(0, "a trace must contain at least one job")
  }
  { unit, initial, complete, jobs, changes, }
}

///|
fn validate(trace : Trace) -> Unit raise AuditError {
  check_header(trace.unit, trace.initial, 0)
  if trace.jobs.is_empty() ||
    trace.jobs.length() > MAX_ROWS ||
    trace.changes.length() > MAX_ROWS - trace.jobs.length() {
    raise Invalid(0, "need at least one job and at most 100000 records")
  }
  let ids = Map([])
  for job in trace.jobs {
    check_job(job, ids, 0)
  }
  let times = Map([])
  for change in trace.changes {
    check_change(change, times, 0)
  }
}
