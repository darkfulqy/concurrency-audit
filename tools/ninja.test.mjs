import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { mkdtempSync, writeFileSync, rmSync } from 'node:fs'
import { join } from 'node:path'
import { tmpdir } from 'node:os'
import { fileURLToPath } from 'node:url'

const cli = fileURLToPath(new URL('../_build/native/release/build/cmd/audit/audit.exe', import.meta.url))
const run = (args, input = '') => spawnSync(cli, args, { input, encoding: 'utf8', maxBuffer: 8 * 1024 * 1024 })
const header = '# ninja log v7\n'
const first = header + '1\t117\t1000\talpha.h\taa\n1\t117\t1001\talpha.cc\taa\n117\t226\t2300\tbeta.txt\tbb\n'
const next = '0\t110\t2877\talpha.h\taa\n0\t110\t2877\talpha.cc\taa\n'

test('fresh v7 log interoperates with normal CLI input', () => {
  const tsv = run(['--from-ninja', '1', '--fresh', '-'], first)
  assert.equal(tsv.status, 0, tsv.stderr)
  assert.equal(tsv.stderr, '')
  assert.doesNotMatch(tsv.stdout, /alpha|beta|aa|bb/)
  const audit = run(['--json', '-'], tsv.stdout)
  assert.equal(audit.status, 2)
  const r = JSON.parse(audit.stdout)
  assert.deepEqual([r.peak_lower, r.peak_upper, r.definite_ticks, r.possible_ticks], ['1', '2', '0', '116'])
})

test('repeated output paths across invocations require a verified prefix', t => {
  const dir = mkdtempSync(join(tmpdir(), 'ninja-snapshot-'))
  t.after(() => rmSync(dir, { recursive: true, force: true }))
  const before = join(dir, 'before.log')
  const after = join(dir, 'after.log')
  writeFileSync(before, first)
  writeFileSync(after, first + next)
  const expected = 'trace\t1\tms\t2\tpartial\njob\tninja-L5\t1\t0\t110\njob\tninja-L6\t1\t0\t110\t0\t110\n'
  for (const [a, b, data] of [[before, after, ''], ['-', after, first], [before, '-', first + next]]) {
    const result = run(['--from-ninja', '2', a, b], data)
    assert.equal(result.status, 0, result.stderr)
    assert.equal(result.stdout, expected)
  }
  writeFileSync(after, header + next)
  const compacted = run(['--from-ninja', '2', before, after])
  assert.equal(compacted.status, 64)
  assert.match(compacted.stderr, /compaction/)
  assert.equal(compacted.stdout, '')
})

test('invalid arguments, a damaged row and unreadable input never emit partial TSV', () => {
  for (const [args, text, status] of [
    [['1', '-', '-'], first, 64],
    [['1', '--fresh'], '', 64],
    [['-1', '--fresh', '-'], first, 64],
    [['1000001', '--fresh', '-'], first, 64],
    [['1', '--fresh', '-'], first + next, 64],
    [['1', '--fresh', '-'], first + 'unfinished', 64],
    [['1', '--fresh', '-'], Buffer.from([0xff]), 66],
  ]) {
    const result = run(['--from-ninja', ...args], text)
    assert.equal(result.status, status)
    assert.equal(result.stdout, '')
    assert(result.stderr.length > 0)
  }
})
