///|
let usage =
  #|Usage: audit [--json] TRACE.tsv
  #|       audit [--json] -
  #|       audit --from-ninja SLOTS (--fresh | BEFORE.log) AFTER.log
  #|Reads UTF-8 up to 8 MiB per file. Pass - to read standard input.
  #|--from-ninja converts one build to partial TSV. Exit 0 means converted.
  #|Exit codes: 0 within budget, 1 exceeded, 2 uncertain, 64 invalid trace, 66 input error.

///|
async fn read_bounded(reader : &@io.BinaryReader) -> String {
  let buffer = Buffer()
  while reader.read() is Some(bytes) {
    if bytes.length() > 8388608 - buffer.length() {
      fail("Input exceeds 8 MiB")
    }
    buffer.write_bytesview(bytes)
  }
  @utf8.decode(buffer.to_bytes())
}

///|
async fn read_input(path : String) -> String {
  if path == "-" {
    read_bounded(@stdio.stdin)
  } else {
    let file = @fs.open(path, mode=ReadOnly)
    defer file.close()
    read_bounded(file)
  }
}

///|
fn explain(r : @engine.Report) -> String {
  let status = match r.verdict {
    Within => "WITHIN"
    Exceeded => "EXCEEDED"
    Uncertain => "UNCERTAIN"
  }
  let coverage = if r.complete { "complete" } else { "partial" }
  let lines = [
    "\{status}  jobs=\{r.job_count}  coverage=\{coverage}",
    "Observed peak slots: \{r.peak_lower}..\{r.peak_upper}",
    "Over budget: definite \{r.definite_ticks} \{r.unit}, possible \{r.possible_ticks} \{r.unit}",
  ]
  let deficit = r.shortfall
  lines.push(
    "Peak shortage (observed): \{deficit.peak_lower}..\{deficit.peak_upper} slots",
  )
  lines.push(
    "Cumulative shortage (observed): \{deficit.slot_ticks_lower}..\{deficit.slot_ticks_upper} slot-\{r.unit}",
  )
  if !r.complete {
    lines.push("Missing jobs can raise actual occupancy beyond these bounds.")
  }
  for item in [("Definite", r.definite), ("Possible only", r.possible_only)] {
    let (label, witness) = item
    if witness is Some(w) {
      let ids = w.jobs.map(job => "\{job.id}(\{job.weight})").join(", ")
      let span = w.window
      lines.push(
        "\{label} [\{span.start}, \{span.finish}) \{r.unit}: \{ids} = \{w.weight} > \{span.capacity}",
      )
    }
  }
  lines.join("\n")
}

///|
async fn diagnostic(
  structured : Bool,
  message : String,
  line~ : Int32 = 0,
) -> Unit {
  let text = if structured {
    let data : Json = { "error": message, "line": line }
    data.stringify()
  } else if line > 0 {
    "Line \{line}: \{message}"
  } else {
    message
  }
  @stdio.stderr.write(@utf8.encode(text + "\n"))
}

///|
async fn convert_ninja(count : String, before : String, after : String) -> Unit {
  if count.is_empty() ||
    count.length() > 7 ||
    count.iter().any(c => c < '0' || c > '9') {
    diagnostic(false, "Expected a Ninja slot count in 0..1000000")
    @env.exit(64)
  }
  let slots = @string.parse_int64(count, radix=10) catch {
    _ => {
      diagnostic(false, "Invalid Ninja slot count")
      @env.exit(64)
    }
  }
  if slots > 1000000L {
    diagnostic(false, "Ninja slot count exceeds 1000000")
    @env.exit(64)
  }
  let previous = if before == "--fresh" {
    ""
  } else {
    read_input(before) catch {
      e => {
        diagnostic(false, "Cannot read previous Ninja snapshot: \{e}")
        @env.exit(66)
      }
    }
  }
  let current = read_input(after) catch {
    e => {
      diagnostic(false, "Cannot read current Ninja snapshot: \{e}")
      @env.exit(66)
    }
  }
  let tsv = @engine.ninja_tsv(current, previous~, slots~) catch {
    @engine.Invalid(line, reason) => {
      diagnostic(false, reason, line~)
      @env.exit(64)
    }
  }
  @stdio.stdout.write(@utf8.encode(tsv))
}

///|
async fn main {
  let args = @env.args()
  let (path, structured) = match args {
    [_, "--help"] | [_, "-h"] => {
      println(usage)
      return
    }
    [_, "--from-ninja", count, before, after] if (
        before == "--fresh" || before == "-" || !before.has_prefix("-")
      ) &&
      (after == "-" || !after.has_prefix("-")) &&
      !(before == "-" && after == "-") => {
      convert_ninja(count, before, after)
      return
    }
    [_, "--json", path] if path == "-" || !path.has_prefix("-") => (path, true)
    [_, path] if path == "-" || !path.has_prefix("-") => (path, false)
    _ => {
      diagnostic(args.length() > 1 && args[1] == "--json", usage)
      @env.exit(64)
    }
  }
  let text = read_input(path) catch {
    e => {
      diagnostic(structured, "Cannot read UTF-8 input: \{e}")
      @env.exit(66)
    }
  }
  let report = @engine.audit(text) catch {
    @engine.Invalid(line, reason) => {
      diagnostic(structured, reason, line~)
      @env.exit(64)
    }
  }
  let result = if structured {
    @json.to_json(report).stringify()
  } else {
    explain(report)
  }
  @stdio.stdout.write(@utf8.encode(result + "\n"))
  match report.verdict {
    Within => ()
    Exceeded => @env.exit(1)
    Uncertain => @env.exit(2)
  }
}
