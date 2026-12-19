# Where these traces come from

The two Make examples use timings recorded for an [S10 SDK build comparison](https://github.com/darkfulqy/sdk_deploy/releases/tag/s10-build-b6c8c48). Only task identifiers and timing observations are included here. No SDK files, robot inputs or third-party source code are needed.

- `make-complete.tsv` comes from `results/jazzy/pool-self-test.json` in the [shared-jobserver supplement](https://github.com/darkfulqy/sdk_deploy/releases/download/s10-build-b6c8c48/s10-jazzy-shared-jobs-b6c8c48.zip). Three independent GNU Make trees each ran twelve test recipes. Every recipe recorded a start and finish on the same monotonic clock. Subtracting the earliest start from all 72 timestamps preserves overlaps. Each job consumes one slot. Observed peak is 8, with no time above 8.
- `make-roots.tsv` uses the first clean candidate workspace in `results/jazzy/pool.tsv`. It contains one invocation for each of three packages. Configure probes and recursive recipes are outside this view. The trace is **partial**. Its peak of 2 describes the observed top-level commands only.
- `weighted.tsv` models scheduled capacity changes and jobs with different weights. A drop at tick 15 takes effect immediately.
- `uncertain.tsv` models an uncertain overlap near a handoff. The shortest realizations fit. The longest have four milliseconds above the limit.
- `two-clocks.tsv` is a precision test. Two exact timestamps on a common time base overlap for one nanosecond beyond the safe integer range of JavaScript Number.

The last three traces are synthetic. Neither recorded example measures CPU utilization. The self-test only establishes the result for those 36 monitored recipes.

## Data fingerprints

| File | SHA-256 |
|---|---|
| Supplement ZIP | `533941bdfa95e6b52329cee829acc5889110a429c934024d9a2f6ed23d343d48` |
| pool-self-test.json | `e960dbde6c9a44d86f4b02fea753080cbb4acdff3e9a1ab42fc4779b83019307` |
| pool.tsv | `df872ea507c3185c99c2f2384732d3749c89867140d7007f7cbf42205b82a258` |
