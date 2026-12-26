# Concurrency Audit

[中文使用说明](GUIDE.zh.md) · [Input examples](examples/README.md) · [Public API](pkg.generated.mbti)

A MoonBit library and offline inspector for **weighted concurrency limits**. A job can occupy more than one slot, the limit can change during a run, and timestamps can have error bars.

A build comparison motivated this library. Two packages could run Make at once. Logs of their top-level processes showed a peak of two, while the worker limit was eight. The top-level log alone could not establish worker concurrency. The [two recorded examples](examples/README.md) keep that distinction visible.

## Quick start

Use the [MoonBit CLI](https://www.moonbitlang.com/download/), a native C toolchain and Node.js 22. The library uses only MoonBit core packages. The CLI was tested with MoonBit 1.0.0-rc2 and Moon 0.1.20261207 on Apple Silicon.

~~~sh
moon test --target all
moon run cmd/audit --target native -- examples/make-complete.tsv
~~~

The first line should read `WITHIN  jobs=36  coverage=complete`. To see the three distinct exit codes, build the native program and run each example separately.

~~~sh
moon build --target native --release
audit=_build/native/release/build/cmd/audit/audit.exe
"$audit" examples/make-complete.tsv
"$audit" --json examples/weighted.tsv
"$audit" - < examples/make-roots.tsv
~~~

| Exit | Verdict or error | Meaning |
|---:|---|---|
| 0 | within | Coverage is declared complete and no admissible timing exceeds the limit. |
| 1 | exceeded | A set of observed jobs must overlap above the limit for a positive duration. |
| 2 | uncertain | Timing uncertainty or missing jobs prevent a conclusive pass. |
| 64 | invalid | Bad arguments, empty trace or invalid record. |
| 66 | unreadable | File, standard input, byte limit or UTF-8 error. |

Use `-` for stdin and `./-example.tsv` for a filename starting with a dash. The CLI rejects inputs above 8 MiB with exit 66 before decoding. The library separately checks the decoded text length. With a leading `--json` flag, successful reads write a report to stdout. Failures write one JSON object to stderr with an `error` message and a `line` number. Line 0 identifies an argument, input stream or whole-trace error. It encodes signed 64-bit quantities, including timestamps and slot counts, as decimal strings. Record counts and error line numbers are numbers. An absent optional witness can be omitted.

## Import one Ninja build

Ninja [logs an entry per output](https://github.com/ninja-build/ninja/blob/v1.13.2/src/build_log.cc), so counting every row as a different command can report impossible overlaps. Use version 7 of the log and capture the files immediately around a **single** build. The following example assumes the binary above, an existing log and a four-slot budget.

~~~sh
cp .ninja_log before.log
ninja -j4
"$audit" --from-ninja 4 before.log .ninja_log > observed.tsv
"$audit" observed.tsv
~~~

If there was no log before the build, replace `before.log` in the conversion command with `--fresh`. Do not use that option to bypass snapshot errors. The converter requires the old log to be an exact prefix. It rejects incomplete lines, repeated output paths in the appended records, unsupported versions and empty increments. A successful conversion returns 0. Audit the resulting TSV separately for its verdict.

In MoonBit, `ninja_tsv(after, previous=before, slots=4L)` returns the same text. Use an empty `previous` only for a fresh log. Rows keep their source line numbers as IDs without exporting file paths. The first record for a given start time, finish time and command hash contributes one slot. Any additional records with the same key add possible occupancy only. A command producing three files can therefore account for one to three slots. Different commands can coincide on the recorded millisecond grid.

The report counts one record per output. This count can exceed the number of commands. The trace is always partial. An appended log alone cannot prove that only one build ran, account for child processes, or recover sub-millisecond overlap. Keep snapshots from the same build directory. After log compaction, capture a new before/after pair.

## Browser

~~~sh
moon build --target js --release
node tools/pack.mjs
~~~

Open `dist/index.html` locally. Select a trace, test a fixed limit or paste TSV. Arrow keys move between intervals. Home and End jump to the edges, while Page Up and Page Down move by 200 intervals. Restoring the original trace reinstates scheduled capacity changes. The downloaded JSON contains `simulation_limit` and the engine's `report`. A null limit means the original capacity schedule was used. No server, external assets, analytics or upload is required.

## Trace format

Use tabs between fields, UTF-8 text, and one time base for every row. The first data row declares a version, unit, starting capacity and coverage. The following excerpt is an executable example.

~~~text
trace	1	ms	4	complete
job	parse	2	0	15
job	link	3	10	12	18	20
limit	14	6
~~~

The trace exceeds four slots for at least two milliseconds, from tick 12 to 14. Depending on when the second job starts, the excess can last up to four milliseconds. The capacity increase at tick 14 takes effect immediately.

| Record | Fields after the record name |
|---|---|
| `trace` | `1`, one of `ns us ms s ticks`, capacity, `complete` or `partial` |
| `job` | Unique ID, weight, start, finish |
| `job` with uncertainty | Unique ID, weight, earliest start, latest start, earliest finish, latest finish |
| `limit` | Tick, new capacity until the next change |

Blank lines and lines beginning with `#` are ignored. An initial UTF-8 BOM and CRLF are accepted. After the header, row order does not matter. A trace must contain at least one job. Limits are from 0 to 1,000,000. Job weights are from 1 to 1,000,000. Enter unsigned decimal text with 1–19 digits, up to 9,223,372,036,854,775,807. Job IDs have at most 128 UTF-16 units, with no leading or trailing Unicode whitespace, C0/C1 control characters or line separators. Duplicate job IDs and repeated capacity changes at the same time are errors. The library accepts up to 100,000 job and limit rows, 512 UTF-16 units per data row and 8,388,608 UTF-16 units per input.

## Library

Import `"darkfulqy/concurrency_audit" @audit` in a dependent package in this checkout. The public API supports both TSV and typed input.

~~~moonbit
fn check_trace(text : String) -> @audit.Verdict raise @audit.AuditError {
  let report = @audit.audit(text)
  report.verdict
}
~~~

Use `parse` to inspect a validated trace or `analyze` to revalidate and evaluate a typed trace. `audit` performs both in one pass through the input. Each span gives `start`, `finish`, `capacity`, and the `lower` and `upper` counts of occupied slots. `definite` and `possible_only` refer to the first elementary interval of each type.

## Why the bounds work

Every job occupies slots on a half-open interval. With independent endpoint ranges and the constraint that the finish cannot precede the start, the longest valid interval runs from the earliest start to the latest finish. The shortest runs from the latest start to the earliest finish if they are ordered. Otherwise the endpoints can coincide and the shortest interval is empty.

Summing weighted shortest and longest intervals gives two occupancy curves. Sorting changes then processing all events at a tick together makes a simultaneous handoff count once. Earlier capacity changes affect the first observed job. Summaries end at the last possible finish. The possible duration includes definite overload. For either witness, the largest weights are taken first, breaking ties by ID in UTF-16 code-unit order. No smaller number of jobs can exceed the same limit at that interval. Other minimal subsets may exist.

The sweep and at most two witness selections use O(n log n) time and O(n) space. The tool assumes independent job windows sharing a clock. For correlated errors the outer bounds can be conservative. It cannot infer missing jobs, establish that a declaration of completeness is truthful, or measure CPU usage. Under partial coverage the upper curve describes only observed jobs.

## How much extra capacity was missing?

A duration counts each overloaded tick once. To measure the size of the shortage, the library also subtracts the **current** capacity from occupancy in each interval and clamps negative differences to zero. For example, ten milliseconds missing one slot cost 10 slot-ms. The same duration missing seven slots costs 70 slot-ms.

- `report.shortfall.peak_lower` and `peak_upper` bound the largest number of extra slots needed at once. The peak shortage can occur after the peak occupancy.
- `slot_ticks_lower` and `slot_ticks_upper` accumulate the shortage times the duration, using arbitrary-precision integers. All four fields are decimal strings in JSON.
- A partial trace only describes observed jobs. Its upper bound cannot certify spare capacity in the full system.

The `weighted.tsv` sample peaks three slots over the changing budget. It needs between 17 and 18 slot-ms of extra capacity across the trace.

## Verification

~~~sh
bash tools/check.sh
~~~

The script runs formatting checks, compiles the packages, tests all four backends in debug and release, compares native and JavaScript output, builds the offline page and measures synthetic inputs. [The independent test](oracle_test.mbt) enumerates every legal pair of short timestamp windows on a three-tick horizon. It computes occupancy tick by tick for 7,225 window pairs, including a capacity drop. [The scale check](tools/scale.mjs) includes the process launch and input parse. It verifies behavior at 100,000 jobs and rejection of one extra row. Timing varies across systems.

## Provenance

The interval sweep and TSV format are original. The [MoonBit toolchain and core](https://github.com/moonbitlang/core) provide the language, standard library and runtime. No code from other build analyzers is embedded. The recorded timing samples are documented separately in [examples](examples/README.md). The generated browser bundle combines the same engine with local UI code and the five samples.

## License

[Apache License 2.0](LICENSE). The example timings and tests are included under the same license.
