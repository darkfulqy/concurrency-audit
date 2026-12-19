///|
let usage =
  #|Usage: audit [--json] TRACE.tsv
  #|       audit [--json] -
  #|Reads UTF-8 TSV up to 8 MiB. Pass - to read standard input.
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
async fn main {
  let args = @env.args()
  let (path, structured) = match args {
    [_, "--help"] | [_, "-h"] => {
      println(usage)
      return
    }
    [_, "--json", path] if path == "-" || !path.has_prefix("-") => (path, true)
    [_, path] if path == "-" || !path.has_prefix("-") => (path, false)
    _ => {
      @stdio.stderr.write(@utf8.encode(usage + "\n"))
      @env.exit(64)
    }
  }
  let text = read_input(path) catch {
    e => {
      @stdio.stderr.write(@utf8.encode("Cannot read UTF-8 input: \{e}\n"))
      @env.exit(66)
    }
  }
  let report = @engine.audit(text) catch {
    @engine.Invalid(line, reason) => {
      let data : Json = { "error": reason, "line": line }
      let error = if structured {
        data.stringify()
      } else {
        "Line \{line}: \{reason}"
      }
      @stdio.stderr.write(@utf8.encode(error + "\n"))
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
