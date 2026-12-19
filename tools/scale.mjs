import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const cli = resolve(root, '_build/native/release/build/cmd/audit/audit.exe')
const run = (text) =>
  spawnSync(cli, ['-'], { input: text, encoding: 'utf8', cwd: root, timeout: 60_000 })
const measurements = []
for (const n of [1000, 10000, 100000]) {
  const rows = ['trace\t1\tticks\t8\tcomplete']
  for (let i = 0; i < n; i++) rows.push(['job', 'work-' + i, 1, i, i + 8].join('\t'))
  const input = rows.join('\n') + '\n'
  const samplesUs = []
  for (let iter = 0; iter < 6; iter++) {
    const start = process.hrtime.bigint()
    const result = run(input)
    const elapsed = Number((process.hrtime.bigint() - start) / 1000n)
    assert.equal(result.status, 0, result.stderr)
    assert.match(result.stdout, /Observed peak slots: 8\.\.8/)
    assert.match(result.stdout, /definite 0 ticks, possible 0 ticks/)
    if (iter > 0) samplesUs.push(elapsed)
  }
  const medianUs = [...samplesUs].sort((a, b) => a - b)[2]
  measurements.push({ jobs: n, bytes: Buffer.byteLength(input), samplesUs, medianUs })
  if (n === 100000) {
    const extra = run(input + 'job\tover-limit\t1\t1\t8\n')
    assert.equal(extra.status, 64)
    assert.match(extra.stderr, /100000 data rows/)
  }
}
console.log(JSON.stringify({ unit: 'microseconds', warmups: 1, samples: 5, measurements }, null, 2))
