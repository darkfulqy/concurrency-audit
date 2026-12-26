import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { auditTrace } from '../_build/js/release/build/bridge/bridge.js'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const cli = resolve(root, '_build/native/release/build/cmd/audit/audit.exe')
const run = (args, input) =>
  spawnSync(cli, args, { input, encoding: 'utf8', cwd: root, maxBuffer: 16_777_216 })
const expected = [
  ['make-complete', 0, 'within', '8', '8', '0', '0'],
  ['make-roots', 2, 'uncertain', '2', '2', '0', '0'],
  ['uncertain', 2, 'uncertain', '7', '10', '0', '4'],
  ['weighted', 1, 'exceeded', '8', '8', '9', '10'],
  ['two-clocks', 1, 'exceeded', '2', '2', '1', '1'],
]
for (const [name, exit, verdict, low, high, certain, possible] of expected) {
  const file = 'examples/' + name + '.tsv'
  const input = readFileSync(resolve(root, file), 'utf8')
  const js = JSON.parse(auditTrace(input))
  assert.deepEqual(
    [js.verdict, js.peak_lower, js.peak_upper, js.definite_ticks, js.possible_ticks],
    [verdict, low, high, certain, possible],
  )
  for (const source of [file, '-']) {
    const result = run(['--json', source], source === '-' ? input : undefined)
    assert.equal(result.status, exit, name + ' / ' + result.stderr)
    assert.equal(result.stderr, '')
    assert.deepEqual(JSON.parse(result.stdout), js)
  }
  const gap = js.shortfall
  const deltas = ['lower', 'upper']
  for (const bound of deltas) {
    let peak = 0n, area = 0n
    for (const s of js.spans) {
      const deficit = BigInt(s[bound]) - BigInt(s.capacity)
      if (deficit > peak) peak = deficit
      if (deficit > 0n) area += deficit * (BigInt(s.finish) - BigInt(s.start))
    }
    assert.equal(gap['peak_' + bound], String(peak))
    assert.equal(gap['slot_ticks_' + bound], String(area))
  }
  const text = run([file])
  assert.equal(text.status, exit)
  assert(text.stdout.includes(gap.slot_ticks_lower + '..' + gap.slot_ticks_upper + ' slot-' + js.unit))
  assert(text.stdout.startsWith(verdict.toUpperCase() + '  '))
  if (!js.complete) assert.match(text.stdout, /Missing jobs/)
  if (name === 'two-clocks') assert.equal(js.definite.window.start, '12000000000000003')
}
const huge = 'trace\t1\tns\t0\tcomplete\njob\tx\t1000000\t0\t9223372036854775807\n'
const large = JSON.parse(auditTrace(huge))
assert.equal(large.shortfall.slot_ticks_upper, '9223372036854775807000000')
assert.deepEqual(JSON.parse(run(['--json', '-'], huge).stdout), large)
const body = 'trace\t1\tns\t1\tcomplete\n'
for (const input of [
  '',
  'trace',
  body,
  body + 'job\tx\t1\t0\t1\njob\tx\t1\t2\t3',
  body + 'job\ty\t1\t0\t9223372036854775808',
]) {
  const cliResult = run(['--json', '-'], input)
  assert.equal(cliResult.status, 64, cliResult.stderr)
  assert.equal(cliResult.stdout, '')
  assert.deepEqual(JSON.parse(cliResult.stderr), JSON.parse(auditTrace(input)))
}
const bomInput = '\uFEFF' + body + 'job\taa\t2\t0\t6\njob\tb\t2\t0\t6\n'
const bomNative = run(['--json', '-'], bomInput)
assert.equal(bomNative.status, 1)
const bomJs = JSON.parse(auditTrace(bomInput))
assert.deepEqual(JSON.parse(bomNative.stdout), bomJs)
assert.equal(bomJs.definite.jobs[0].id, 'aa')
assert.equal(run(['--jsn']).status, 64)
assert.equal(run(['--json', '--typo']).status, 64)
assert.equal(run(['--help']).status, 0)
assert.equal(run([]).status, 64)
assert.equal(run(['--json']).status, 64)
assert.equal(run(['--json', 'not-present.tsv']).status, 66)
assert.equal(run(['-'], Buffer.from([0xff, 0xfe])).status, 66)
assert.equal(run(['-'], Buffer.alloc(8_388_609, 32)).status, 66)
for (const [args, input, exit] of [
  [['--json'], '', 64],
  [['--json', '--bad-option'], '', 64],
  [['--json', 'not-present.tsv'], '', 66],
  [['--json', '-'], Buffer.from([0xff]), 66],
  [['--json', '-'], Buffer.alloc(8_388_609, 32), 66],
]) {
  const result = run(args, input)
  assert.equal(result.status, exit)
  assert.equal(result.stdout, '')
  const problem = JSON.parse(result.stderr)
  assert.equal(problem.line, 0)
  assert.equal(typeof problem.error, 'string')
  assert(problem.error.length > 0)
}
for (const edge of ['\u3000', '\u00a0']) {
  const t = body + 'job\t' + edge + 'name\t1\t0\t1\n'
  const invalid = run(['--json', '-'], t)
  assert.equal(invalid.status, 64)
  assert.deepEqual(JSON.parse(invalid.stderr), JSON.parse(auditTrace(t)))
}
console.log(
  'Native and JS agree on all 5 traces and 5 invalid inputs. CLI streams and exit codes verified.',
)
