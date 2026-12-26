import assert from 'node:assert/strict'
import test from 'node:test'
import { createTraceReader } from '../web/read-trace.mjs'

const bytes = text => new TextEncoder().encode(text).buffer

function fixture() {
  const results = []
  const reader = createTraceReader(
    (text, name) => results.push({ text, name }),
    error => results.push({ error }),
  )
  function input(name) {
    let resolve, reject
    const data = new Promise((yes, no) => { resolve = yes; reject = no })
    const done = reader.read({ name, size: 40, arrayBuffer: () => data })
    return { done, resolve, reject }
  }
  return { reader, results, input }
}

for (const event of ['data', 'read error', 'invalid UTF-8']) {
  test('discard stale ' + event + ' even for identically named files', async () => {
    const { results, input } = fixture()
    const first = input('trace.tsv')
    const second = input('trace.tsv')
    second.resolve(bytes('new'))
    await second.done
    if (event === 'read error') first.reject(new Error('old error'))
    else first.resolve(event === 'data' ? bytes('old') : new Uint8Array([255]).buffer)
    await first.done
    assert.deepEqual(results, [{ text: 'new', name: 'trace.tsv' }])
  })
}

test('manual edits and sample selection cancel an unfinished read', async () => {
  const { reader, results, input } = fixture()
  const first = input('stale')
  reader.cancel()
  first.resolve(bytes('late'))
  await first.done
  assert.deepEqual(results, [])
})

test('oversized choices invalidate pending reads without reading any bytes', async () => {
  const { reader, results, input } = fixture()
  const first = input('stale')
  await reader.read({ size: 8388609, arrayBuffer: () => assert.fail('should reject before read') })
  first.resolve(bytes('late'))
  await first.done
  assert.equal(results.length, 1)
  assert.match(results[0].error, /8 MiB/)
})

test('read failure, malformed UTF-8 and valid input have distinct outcomes', async () => {
  const { results, input } = fixture()
  const failed = input('unavailable')
  failed.reject(new Error('unavailable'))
  await failed.done
  const broken = input('broken')
  broken.resolve(new Uint8Array([0xc2]).buffer)
  await broken.done
  const valid = input('任务.tsv')
  valid.resolve(bytes('\uFEFFtrace\r\n'))
  await valid.done
  assert.equal(results.length, 3)
  assert.match(results[0].error, /读取失败/)
  assert.match(results[1].error, /UTF-8/)
  assert.deepEqual(results[2], { text: '\uFEFFtrace\r\n', name: '任务.tsv' })
})
