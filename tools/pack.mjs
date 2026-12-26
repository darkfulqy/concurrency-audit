import assert from 'node:assert/strict'
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const read = (name) => readFileSync(resolve(root, name), 'utf8')
const items = [
  ['weighted', '中途调低配额', '模拟 · 6 个加权任务'],
  ['uncertain', '交接时间有误差', '模拟 · 起止时间范围'],
  ['make-complete', 'Make 并发自测', '实测 · 3 组共 36 个任务'],
  ['make-roots', '只记录顶层命令', '实测 · 3 个包级进程'],
  ['two-clocks', '一纳秒的重叠', '模拟 · 64 位时间戳'],
]
const demos = items.map(([key, title, subtitle]) => ({
  key,
  title,
  subtitle,
  data: read('examples/' + key + '.tsv'),
}))
const compiled = read('_build/js/release/build/bridge/bridge.js')
const exported = /\bexport\s*\{\s*([\w$]+)(?:\s+as\s+auditTrace)?\s*\}\s*;?\s*$/
const tail = compiled.match(exported)
assert(
  tail && (tail[1] === 'auditTrace' || tail[0].includes('as auditTrace')),
  'Missing MoonBit export',
)
const bundle =
  'const auditTrace = (() => {\n' + compiled.slice(0, tail.index) + '\nreturn ' + tail[1] + '\n})()\n'
const code = {
  ENGINE: bundle,
  DEMOS: 'const demos = ' + JSON.stringify(demos).replaceAll('<', '\\u003c'),
  THEME: read('web/theme.css'),
  VIEW: read('web/read-trace.mjs') + '\n' + read('web/view.js'),
}
let html = read('web/shell.html')
for (const [section, content] of Object.entries(code)) {
  const marker = '/* ' + section + ' */'
  assert(html.includes(marker))
  assert(!/<\/(?:script|style)/i.test(content))
  html = html.replace(marker, () => content)
}
assert(!/\/Users\/|\/home\/|sourceMappingURL=/.test(html))
mkdirSync(resolve(root, 'dist'), { recursive: true })
writeFileSync(resolve(root, 'dist/index.html'), html)
console.log('dist/index.html  ' + Buffer.byteLength(html) + ' bytes')
