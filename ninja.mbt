///|
/// Read a signed modification stamp without conflating it with elapsed time.
fn check_stamp(value : StringView, line : Int32) -> Unit raise AuditError {
  let digits = value.strip_prefix("-").unwrap_or(value)
  if digits.is_empty() || digits.length() > 19 {
    raise Invalid(line, "invalid Ninja modification stamp")
  }
  for c in digits {
    if c < '0' || c > '9' {
      raise Invalid(line, "invalid Ninja modification stamp")
    }
  }
  ignore(@string.parse_int64(value, radix=10)) catch {
    _ => raise Invalid(line, "Ninja modification stamp exceeds Int64")
  }
}

///|
fn command_key(value : StringView, line : Int32) -> UInt64 raise AuditError {
  if value.is_empty() || value.length() > 16 {
    raise Invalid(line, "invalid Ninja command hash")
  }
  for c in value {
    if !(('0' <= c && c <= '9') ||
      ('a' <= c && c <= 'f') ||
      ('A' <= c && c <= 'F')) {
      raise Invalid(line, "invalid Ninja command hash")
    }
  }
  @string.parse_uint64(value, radix=16) catch {
    _ => raise Invalid(line, "invalid Ninja command hash")
  }
}

///|
/// Convert a single Ninja v7 invocation to a partial TSV trace, on the
/// recorded millisecond grid. Pass the exact pre-build snapshot or an
/// empty string if there was no log. Never guess where a new build starts.
///
/// Ninja records one row per output. Matching times and command hashes
/// guarantee at least one command, but do not prove that every output
/// came from that same command. Additional matching rows contribute only
/// to the upper bound. No output paths are included in the returned TSV.
pub fn ninja_tsv(
  after : String,
  previous~ : String,
  slots~ : Int64,
) -> String raise AuditError {
  check_header("ms", slots, 0)
  if after.length() > 8_388_608 || previous.length() > 8_388_608 {
    raise Invalid(0, "Ninja snapshot exceeds 8388608 UTF-16 units")
  }
  if !after.has_prefix("# ninja log v7\n") &&
    !after.has_prefix("# ninja log v7\r\n") {
    raise Invalid(1, "expected a Ninja v7 log")
  }
  if !after.has_suffix("\n") ||
    (!previous.is_empty() && !previous.has_suffix("\n")) {
    raise Invalid(0, "Ninja snapshot ends in an incomplete line")
  }
  if !after.has_prefix(previous) {
    raise Invalid(
      0, "Ninja log changed before the append boundary; check for compaction",
    )
  }
  let mut skip = 0
  for c in previous {
    if c == '\n' {
      skip += 1
    }
  }
  let paths : Map[String, Bool] = Map([])
  let seen : Map[(Int64, Int64, UInt64), Bool] = Map([])
  let result = StringBuilder()
  result.write_string("trace\t1\tms\t\{slots}\tpartial\n")
  let mut line = 0
  let mut remaining = after.length()
  for raw in after.split("\n") {
    line += 1
    if remaining == 0 {
      break
    }
    remaining -= raw.length() + 1
    if line == 1 || line <= skip {
      continue
    }
    if raw.length() > 8192 {
      raise Invalid(line, "Ninja row exceeds 8192 UTF-16 units")
    }
    if paths.length() >= MAX_ROWS {
      raise Invalid(line, "more than 100000 Ninja output rows")
    }
    let row = raw.strip_suffix("\r").unwrap_or(raw)
    let fields = row.split("\t").to_array()
    guard fields.length() == 5 else {
      raise Invalid(line, "expected five tab-separated Ninja fields")
    }
    let start = number(fields[0], line)
    let finish = number(fields[1], line)
    if finish < start || finish > 2147483647L {
      raise Invalid(line, "invalid Ninja elapsed time")
    }
    check_stamp(fields[2], line)
    let path = fields[3].to_owned()
    if path.is_blank() || path.contains("\r") || path.contains("\u{0}") {
      raise Invalid(line, "empty or malformed Ninja output name")
    }
    if paths.contains(path) {
      raise Invalid(
        line, "output appears twice; provide snapshots around one build",
      )
    }
    paths[path] = true
    let key = (start, finish, command_key(fields[4], line))
    let job = "job\tninja-L\{line}\t1\t\{start}\t\{finish}"
    if seen.contains(key) {
      result.write_string("\{job}\t\{start}\t\{finish}\n")
    } else {
      result.write_string("\{job}\n")
      seen[key] = true
    }
  }
  if paths.is_empty() {
    raise Invalid(0, "no Ninja outputs appended")
  }
  result.to_string()
}
