// Port of lib/cycle.dart parseText. All day values use UTC midnight.
function parseHistory(input, today, kinds, restore = false) {
  const rows = [], warnings = []
  const iso = d => new Date(d).toISOString().slice(0, 10)
  function record(e) {
    const d = Date.parse(e.date)
    if (!Number.isFinite(d) || iso(d) !== e.date || !kinds.includes(e.kind) ||
        typeof e.note !== 'string' || typeof e.gap !== 'boolean') throw Error('无效记录')
    rows.push({d, kind:e.kind, note:e.note, gap:e.gap})
  }
  if (restore) {
    const backup = JSON.parse(input)
    if (backup.version !== 2 || !Array.isArray(backup.entries)) throw Error('无效备份')
    backup.entries.forEach(record)
    return {rows, warnings}
  }
  const lines = input.replace(/\ufeff/g, '').trim().split(/\r\n?|\n/)
  if (lines[0].trim() === '经记记录 v1') {
    for (const line of lines.slice(1)) {
      if (!line.trim()) continue
      if (!line.startsWith('@记录 ')) { warnings.push('未识别 · '+line); continue }
      try { record(JSON.parse(line.slice(4))) }
      catch { warnings.push('无效记录 · '+line) }
    }
    return {rows,warnings}
  }
  const full = /^(?:第?\d{1,3}(?:\.?\s*[@•]|\s*[.、:：)）-])\s*)?[(（\[]?((?:19|20)\d{2})(?:\s*年\s*|\s*[-./／．]\s*)(\d{1,2})(?:\s*月\s*|\s*[-./／．]\s*)(\d{1,2})(?:\s*[日号])?[)）\]]?(.*)$/
  const compact = /^(?:第?\d{1,3}(?:\.?\s*[@•]|\s*[.、:：)）-])\s*)?((?:19|20)\d{2})(\d{2})(\d{2})(.*)$/
  const partial = /^(?:第?\d{1,3}(?:\.?\s*[@•]|\s*[.、:：)）-])\s*)?(\d{1,2})(?:\s*月\s*|\s*[-./／．]\s*)(\d{1,2})(?:\s*[日号])?(.*)$/
  const complete = s => full.exec(s) || compact.exec(s)
  let year, previous = 0, current
  for (const raw of lines) {
    const line = raw.trim().replace(/[０-９]/g,c=>String.fromCharCode(c.charCodeAt(0)-65248))
      .replaceAll('－','-').replaceAll('。','.')
    if (!line) continue
    const header = /^((?:19|20)\d{2})\s*年?$/.exec(line)
    if (header) { year=+header[1]; previous=0; current=null; continue }
    const parts = line.split(/\s*[,，;；、]\s*/)
    // Do not split punctuation inside notes or numbered list prefixes.
    const list = parts.length>1 && parts.every((s,i)=>{
      const match=complete(s)
      if (match) return !match[4].trim()
      const short=(year || i>0) && partial.exec(s)
      return short && /^[?？]?$/.test(short[3].trim())
    })
    for (const part of list ? parts : [line]) {
      const match = complete(part)
      const short = !match && year && partial.exec(part)
      const numbered = /^第?\d{1,3}(?:\.?\s*[@•]|\s*[、:：)）])/.test(part)
      if (!match && !(short && (numbered || /^[?？]?$/.test(short[3].trim()) || part.includes('月')))) {
        if (current) current.note = [current.note,part].filter(Boolean).join('\n')
        else warnings.push('未识别 · '+part)
        continue
      }
      const m = +(match ? match[2] : short[1])
      const n = +(match ? match[3] : short[2])
      const y = match ? +match[1] : year + (m < previous ? 1 : 0)
      const note = (match ? match[4] : short[3]).trim()
      const d=Date.UTC(y,m-1,n), date=new Date(d)
      if (date.getUTCFullYear()!==y || date.getUTCMonth()+1!==m || date.getUTCDate()!==n) {
        warnings.push('无效日期 · '+part); current=null; continue
      }
      if (!match && y!==year) warnings.push('跨年推断 · '+iso(d))
      year=y; previous=m
      current={d,kind:d>today || /[?？]/.test(note)?'待确认':'月经开始',note,gap:false}
      rows.push(current)
    }
  }
  return {rows,warnings}
}
if (typeof module!=='undefined') module.exports=parseHistory
