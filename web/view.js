const $ = (id) => document.getElementById(id)
const fmt = (v, unit = '') => v + (unit ? ' ' + unit : '')
const range = (a, b) => (a === b ? a : a + ' – ' + b)
const windowText = (s) => '[' + s.start + ', ' + s.finish + ') ' + report.unit
const units = ['ns', 'µs', 'ms', 's']
let raw = '',
  title = '',
  key = '',
  report = null,
  active = 0,
  anchor = 0
let override = null,
  traceText = '',
  boundaries = [],
  viewStart = 0
const absDiff = (a, b) => Number(BigInt(a) - BigInt(b))

function readable(t, unit) {
  let n = Number(t),
    i = units.indexOf(unit === 'us' ? 'µs' : unit)
  if (i < 0) return fmt(t, unit)
  while (n >= 1000 && i < 3) {
    n /= 1000
    i++
  }
  return fmt(n.toLocaleString('en-US', { maximumFractionDigits: 3 }), units[i])
}
function dom(tag, content, parent) {
  const e = document.createElement(tag)
  e.textContent = content
  parent.append(e)
  return e
}
const translations = {
  'expected a decimal integer with 1 to 19 digits': '数字必须由 1 到 19 位十进制数字组成。',
  'expected a nonnegative decimal integer': '时间、名额和权重只能用非负十进制整数。',
  'integer exceeds signed 64-bit range': '数字超出 64 位有符号整数范围。',
  'unit must be ns, us, ms, s or ticks': '单位须为 ns、us、ms、s 或 ticks。',
  'initial capacity outside 0..1000000': '初始名额应在 0 至 1,000,000 之间。',
  'expected a nonblank ID of at most 128 UTF-16 units without edge spaces':
    '任务 ID 不能为空或带有首尾空格，最多 128 个 UTF-16 码元。',
  'control character in job ID': '任务 ID 含有控制字符。',
  'duplicate job ID': '任务 ID 重复，请为每次任务指定不同 ID。',
  'weight outside 1..1000000': '权重应在 1 至 1,000,000 之间。',
  'bounds permit no valid interval or a range is reversed': '时间范围前后颠倒或找不到合法的起止时间。',
  'capacity update outside the supported range': '变更后的名额应在 0 至 1,000,000 之间。',
  'multiple capacity changes at one tick': '同一时刻只能调整一次名额。',
  'job needs ID, weight and either two or four timestamps':
    'job 记录需要 ID、权重，以及 2 个或 4 个时间戳。',
  'input is longer than 8388608 UTF-16 units': '文本过长，请改用更小的记录。',
  'data row exceeds 512 UTF-16 units': '单行数据超过 512 个 UTF-16 码元。',
  'expected trace, 1, unit, capacity, coverage separated by tabs':
    '表头应使用制表符分隔 trace、1、单位、名额和记录范围。',
  'coverage must be complete or partial': '记录范围须为 complete 或 partial。',
  'more than 100000 data rows': '数据最多 100,000 条。',
  'limit needs a time and capacity': 'limit 记录需要生效时间和名额数。',
  'unknown record, expected job or limit': '记录应以 job 或 limit 开头。',
  'missing trace header': '缺少 trace 表头。',
  'a trace must contain at least one job': '至少需要一条 job 记录。',
}
function invalid(message) {
  $('error').hidden = false
  $('error').textContent = message
  $('report').hidden = true
  $('save').disabled = $('download').disabled = $('budget').disabled = $('amount').disabled = true
  $('source').textContent = '输入未通过检查'
  $('reset').disabled = true
  $('uniform').hidden = true
  report = null
}
const reader = createTraceReader(useInput, invalid)
function useInput(text, label, sample = '') {
  reader.cancel()
  raw = text
  title = label
  key = sample
  override = null
  $('title').textContent = title
  $('input').value = raw
  $('choice').value = key
  for (const b of $('samples').children) b.setAttribute('aria-pressed', String(b.dataset.key === key))
  draw()
}
function draw() {
  const lines = raw.replace(/^\uFEFF/, '').split('\n')
  const idx = lines.findIndex((line) => line.trim() && !line.startsWith('#'))
  const header = (lines[idx] || '').replace(/\r$/, '').split('\t')
  traceText = raw
  if (override !== null) {
    header[3] = String(override)
    lines[idx] = header.join('\t')
    traceText = lines.filter((row) => !row.startsWith('limit\t')).join('\n')
  }
  try {
    report = JSON.parse(auditTrace(traceText))
    if (report.error) {
      const at = report.line ? '第 ' + report.line + ' 行' : '输入错误'
      invalid(at + ' · ' + (translations[report.error] || report.error))
      return
    }
  } catch {
    invalid('无法处理这份记录。请检查文件格式和大小。')
    return
  }
  $('error').hidden = true
  $('report').hidden = false
  $('save').disabled = $('download').disabled = $('amount').disabled = $('budget').disabled = false
  $('reset').disabled = override === null
  const r = report
  const budget = Number(header[3])
  $('amount').value = budget
  $('budget').max = Math.min(
    1000000,
    Math.max(16, Number(r.peak_upper) + 1, Number(raw.split('\n')[idx].split('\t')[3]) || 0, budget),
  )
  $('budget').value = budget
  const changes = lines.filter((line) => line.startsWith('limit\t')).length
  $('uniform').hidden = !changes || override !== null
  $('uniform').textContent = '全程固定为 ' + budget + ' 个名额'
  $('mode').textContent =
    override !== null
      ? '模拟中 · 本次忽略原额度变更'
      : '原始记录 · 起始 ' + budget + ' 个名额' + (changes ? ' · ' + changes + ' 次调整' : '')
  $('source').textContent =
    r.job_count +
    ' 条任务记录 · ' +
    (r.complete ? '声明完整' : '部分记录') +
    (override !== null ? ' · 模拟' : '')
  $('decision').dataset.state = r.verdict
  $('result').textContent = { within: '未超限', exceeded: '确认超限', uncertain: '证据不足' }[r.verdict]
  $('badge').textContent = r.definite
    ? '存在确定超限时段'
    : !r.complete
      ? '记录不完整'
      : r.possible_only
        ? '存在时间误差'
        : '上界在额度内'
  const s = r.definite?.window || r.possible_only?.window
  $('explanation').textContent = r.definite
    ? '在 ' +
      windowText(s) +
      ' 内，已记录任务至少同时占用 ' +
      s.lower +
      ' 个名额，当时上限为 ' +
      s.capacity +
      '。'
    : !r.complete
      ? '日志只覆盖部分任务。可见任务的峰值无法给出整组的上界。'
      : r.possible_only
        ? '在 ' +
          windowText(s) +
          ' 内，同时占用可能达到 ' +
          s.upper +
          '，也可能低至 ' +
          s.lower +
          '。需要更精确的时间戳才能判定。'
        : '已声明覆盖全部任务。在允许的起止时间内，所有时段的占用上界都没有超过当时的额度。'
  $('peak').textContent = range(r.peak_lower, r.peak_upper)
  const gap = r.shortfall
  $('shortfall').hidden = gap.peak_upper === '0'
  $('shortfall').textContent =
    (r.complete ? '' : '仅计已记录的任务。') +
    '最大缺口 ' + range(gap.peak_lower, gap.peak_upper) + ' 个名额，累计缺口 ' +
    range(gap.slot_ticks_lower, gap.slot_ticks_upper) + ' 名额·' + r.unit + '。'
  for (const [id, ticks] of [
    ['confirmed', r.definite_ticks],
    ['possible', r.possible_ticks],
  ]) {
    const value = readable(ticks, r.unit).split(' ')
    $(id).textContent = value[0]
    $(id).title = fmt(ticks, r.unit)
    dom('small', value[1], $(id))
  }
  anchor = Math.max(
    0,
    r.spans.findIndex((x) => (s ? x.start === s.start : x.upper === r.peak_upper)),
  )
  focusAt(anchor)
  evidence()
}
function evidence() {
  const r = report
  $('tasks').replaceChildren()
  $('math').textContent = ''
  const w = r.definite || r.possible_only
  $('proofHead').textContent = r.definite
    ? '最早确定超限的最小任务集合'
    : w
      ? '一次可能超限的组合'
      : '判定依据'
  $('proofAt').textContent = w ? windowText(w.window) : ''
  if (!w) {
    $('why').textContent = r.complete
      ? '同时刻的结束、开始和额度调整一并结算。所有任务按权重计入，结束时刻不占名额。'
      : '若日志只记录顶层命令，请补充所有占用名额的子任务和起止时间，再声明完整。不可把父任务和已计入的同一名额重复统计。'
    return
  }
  $('why').textContent = r.definite
    ? '下面的任务单独合计就已超过上限。更少的任务无法在该时段证明超限。'
    : '这些任务的最长可能区间重叠。实际起止时刻未确定，不能据此断言发生了超限。'
  for (const job of w.jobs.slice(0, 24)) {
    const chip = dom('span', job.id, $('tasks'))
    dom('b', '× ' + job.weight, chip)
  }
  if (w.jobs.length > 24) dom('span', '另有 ' + (w.jobs.length - 24) + ' 项，详见 JSON', $('tasks'))
  $('math').textContent = '合计 ' + w.weight + ' 个名额  >  当时上限 ' + w.window.capacity
}
function chart() {
  const c = $('chart'),
    r = report
  if (!r || !r.spans.length) {
    c.textContent = '所有任务都是零时长，没有占用区间。'
    $('units').textContent = ''
    boundaries = []
    return
  }
  const width = Math.max(250, c.clientWidth),
    height = 214
  const start = Math.floor(active / 200) * 200
  const spans = r.spans.slice(start, start + 200)
  viewStart = start
  const from = spans[0].start,
    to = spans.at(-1).finish
  const total = absDiff(to, from)
  const heightMax = Math.max(1, ...spans.map((s) => Math.max(Number(s.capacity), Number(s.upper))))
  const left = heightMax < 1000 ? 32 : 74,
    right = width - 10
  const y = (n) => 187 - (Number(n) / heightMax) * 169
  const x = (t) => left + (absDiff(t, from) / total) * (right - left)
  boundaries = spans.map((s) => x(s.start)).concat([right])
  const axisUnit = readable(total, r.unit).split(' ')[1]
  const pow = units.indexOf(axisUnit) - units.indexOf(r.unit === 'us' ? 'µs' : r.unit)
  const scale = 1000 ** pow
  $('units').textContent = (r.spans.length > 200 ? '当前 200 段内 · ' : '') + '相对时间 / ' + axisUnit
  const svg = ['<svg aria-hidden="true" viewBox="0 0 ' + width + ' ' + height + '">']
  const label = (a, b, caption, anchor) =>
    svg.push(
      '<text x="' +
        a +
        '" y="' +
        b +
        '" font-size="11" text-anchor="' +
        anchor +
        '" fill="#52686c">' +
        caption +
        '</text>',
    )
  const row = (n) => {
    const ordinate = y(n)
    svg.push('<path d="M' + left + ' ' + ordinate + ' H' + right + '" stroke="#dae4e3"/>')
    label(
      left - 6,
      ordinate + 4,
      n.toLocaleString('en-US', { notation: n >= 1000000 ? 'compact' : 'standard' }),
      'end',
    )
  }
  const lines = Math.min(4, heightMax)
  for (let i = 0; i <= lines; i++) row(Math.round((i * heightMax) / lines))
  const times = width < 530 ? 2 : 4
  for (let i = 0; i <= times; i++) {
    const val = (total * i) / times / scale
    const tickLabel = val >= 1e5 ? val.toExponential(1) : String(Number(val.toPrecision(4)))
    label(
      left + (i * (right - left)) / times,
      204,
      tickLabel,
      i === 0 ? 'start' : i === times ? 'end' : 'middle',
    )
  }
  for (const s of spans) {
    const a = x(s.start),
      b = x(s.finish)
    const box = (lo, hi, color) => {
      if (Number(hi) > Number(lo))
        svg.push(
          '<rect x="' +
            a +
            '" y="' +
            y(hi) +
            '" width="' +
            (b - a) +
            '" height="' +
            (y(lo) - y(hi)) +
            '" fill="' +
            color +
            '"/>',
        )
    }
    box(0, s.lower, '#89c7b8')
    box(s.lower, s.upper, '#f4cd7c')
    box(s.capacity, s.lower, '#dc7461')
  }
  for (const [field, color, dash] of [
    ['lower', '#247b6b', ''],
    ['capacity', '#213a49', '6 4'],
  ]) {
    let d = ''
    for (const s of spans)
      d += (d ? 'V' + y(s[field]) : 'M' + x(s.start) + ' ' + y(s[field])) + 'H' + x(s.finish)
    svg.push(
      '<path d="' +
        d +
        '" fill="none" stroke="' +
        color +
        '" stroke-width="2" stroke-dasharray="' +
        dash +
        '"/>',
    )
  }
  const selected = r.spans[active]
  const a = x(selected.start),
    b = x(selected.finish)
  svg.push(
    '<rect x="' +
      a +
      '" y="9" width="' +
      Math.max(1, b - a) +
      '" height="178" fill="#103e4810" stroke="#1b5360" stroke-width="1.3"/>',
  )
  svg.push('</svg>')
  // Coordinates are derived only from validated integers. IDs stay in text nodes.
  c.innerHTML = svg.join('')
}
function focusAt(i) {
  if (!report) return
  const n = report.spans.length
  active = Math.max(0, Math.min(i, n - 1))
  const span = report.spans[active]
  $('prev').disabled = active === 0
  $('next').disabled = active >= n - 1
  $('jump').disabled = n === 0
  $('pos').textContent = (n ? active + 1 : 0) + ' / ' + n
  $('focus').replaceChildren()
  if (span) {
    dom('b', windowText(span), $('focus'))
    dom('span', '占用 ' + range(span.lower, span.upper), $('focus'))
    dom('span', '上限 ' + span.capacity, $('focus'))
    const state =
      Number(span.lower) > Number(span.capacity)
        ? '确定超限'
        : Number(span.upper) > Number(span.capacity)
          ? '可能超限'
          : report.complete
            ? '在上限内'
            : '仅限已观测'
    dom('b', state, $('focus'))
  }
  $('chart').setAttribute('aria-valuemin', '0')
  $('chart').setAttribute('aria-valuenow', String(active))
  $('chart').setAttribute('aria-valuemax', String(Math.max(n - 1, 0)))
  $('chart').setAttribute('aria-valuetext', $('focus').innerText)
  chart()
}
$('chart').addEventListener('pointerdown', (e) => {
  if (!boundaries.length) return
  const x = e.clientX - $('chart').getBoundingClientRect().left
  const i = boundaries.findIndex((p) => p > x)
  focusAt(viewStart + (i < 0 ? boundaries.length - 2 : Math.max(0, i - 1)))
})
$('chart').addEventListener('keydown', (e) => {
  const next = {
    ArrowLeft: active - 1,
    ArrowRight: active + 1,
    Home: 0,
    End: report?.spans.length - 1,
    PageUp: active - 200,
    PageDown: active + 200,
  }
  if (Object.hasOwn(next, e.key)) {
    e.preventDefault()
    focusAt(next[e.key])
  }
})
$('prev').onclick = () => focusAt(active - 1)
$('next').onclick = () => focusAt(active + 1)
$('jump').onclick = () => focusAt(anchor)
$('reset').onclick = () => {
  override = null
  draw()
}
$('amount').onchange = () => {
  if (!$('amount').checkValidity() || !$('amount').value) {
    draw()
    return
  }
  override = Number($('amount').value)
  draw()
}
$('budget').oninput = () => {
  override = Number($('budget').value)
  draw()
}
$('edit').onclick = () => {
  $('editor').open = true
  $('input').focus()
}
$('input').oninput = reader.cancel
$('input').onkeydown = (e) => {
  if (e.key === 'Escape') $('apply').focus()
  if (e.key === 'Tab' && !e.shiftKey) {
    e.preventDefault()
    reader.cancel()
    $('input').setRangeText('\t', $('input').selectionStart, $('input').selectionEnd, 'end')
  }
}
$('apply').onclick = () => {
  useInput($('input').value, '自定义记录')
  $('title').scrollIntoView({ block: 'start' })
}
$('upload').onclick = () => $('file').click()
$('file').onchange = () => {
  const f = $('file').files[0]
  if (!f) return
  $('file').value = ''
  return reader.read(f)
}
function download(name, text, type) {
  const url = URL.createObjectURL(new Blob([text], { type }))
  const a = document.createElement('a')
  a.href = url
  a.download = name
  a.click()
  setTimeout(() => URL.revokeObjectURL(url), 1200)
}
$('save').onclick = () =>
  download(
    'concurrency-audit.json',
    JSON.stringify({ simulation_limit: override, report }, null, 2) + '\n',
    'application/json',
  )
$('download').onclick = () => download('trace.tsv', raw, 'text/tab-separated-values')
const custom = dom('option', '自定义输入', $('choice'))
custom.value = ''
custom.disabled = true
$('choice').onchange = () => {
  const sample = demos.find((item) => item.key === $('choice').value)
  if (sample) useInput(sample.data, sample.title, sample.key)
}
$('uniform').onclick = () => {
  override = Number($('budget').value)
  draw()
}
for (const item of demos) {
  dom('option', item.title + ' · ' + item.subtitle, $('choice')).value = item.key
  const b = dom('button', item.title, $('samples'))
  b.dataset.key = item.key
  dom('span', item.subtitle, b)
  b.onclick = () => useInput(item.data, item.title, item.key)
}
new ResizeObserver(() => {
  if (report) chart()
}).observe($('chart'))
$('samples').children[0].click()
