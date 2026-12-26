// File reads can complete out of order. An editor change also supersedes
// a pending import, even before the user applies the edited trace.
export function createTraceReader(accept, invalid) {
  let current
  function cancel() {
    current = undefined
  }
  async function read(file) {
    const token = {}
    current = token
    if (file.size > 8 * 1024 * 1024) {
      cancel()
      invalid('文件大于 8 MiB。请选择更小的记录。')
      return
    }
    let bytes
    try {
      bytes = await file.arrayBuffer()
    } catch {
      if (current !== token) return
      cancel()
      invalid('文件读取失败。请重新选择文件。')
      return
    }
    if (current !== token) return
    cancel()
    let text
    try {
      text = new TextDecoder('utf-8', { fatal: true, ignoreBOM: true }).decode(bytes)
    } catch {
      invalid('请使用 UTF-8 文本文件。')
      return
    }
    accept(text, file.name)
  }
  return { read, cancel }
}
