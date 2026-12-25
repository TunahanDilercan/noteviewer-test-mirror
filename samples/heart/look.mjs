// Opens built heart notes in Chrome and measures what a person would see as broken:
// text that runs out of the page, text on top of the heart, labels that hit each other.
//   node samples/heart/look.mjs FOLDER [PICTURE_FOLDER] [LANGUAGE...]
import { spawn } from 'node:child_process'
import { mkdtempSync, writeFileSync, rmSync, readdirSync, mkdirSync } from 'node:fs'
import { tmpdir } from 'node:os'
import path from 'node:path'
import { pathToFileURL } from 'node:url'

const [folder, pictures, ...only] = process.argv.slice(2)
const languages = readdirSync(folder).filter(f => f.endsWith('.html')).map(f => f.slice(0, -5)).filter(l => !only.length || only.includes(l))
const SIZES = { iphone: [402, 778, 2], small: [320, 568, 2], ipad: [1032, 1290, 1], ipadWide: [1376, 940, 1] }
const sleep = ms => new Promise(r => setTimeout(r, ms))
if (pictures) mkdirSync(pictures, { recursive: true })

const measure = async () => {
  const sleep = ms => new Promise(r => setTimeout(r, ms)), $ = s => document.querySelector(s), out = []
  const canvas = $('#kalp'), C = canvas.getBoundingClientRect(), W = canvas.clientWidth, scale = canvas.width / W
  const box = e => { const r = document.createRange(); r.selectNodeContents(e); return r.getBoundingClientRect() }
  const onHeart = r => { const c = canvas.getBoundingClientRect(), x = Math.max(0, r.left - c.left), y = Math.max(0, r.top - c.top), w = Math.min(W - x, r.width), h = Math.min(canvas.clientHeight - y, r.height)
    if (w < 1 || h < 1) return 0
    const d = canvas.getContext('2d').getImageData(x * scale, y * scale, w * scale, h * scale).data; let n = 0; for (let i = 3; i < d.length; i += 4) if (d[i] > 60) n++; return n / (d.length / 4) }
  const hits = (a, b) => a.left < b.right - 1 && b.left < a.right - 1 && a.top < b.bottom - 1 && b.top < a.bottom - 1
  for (let n = 0; n < 60 && !(onHeart(canvas.getBoundingClientRect()) > .1 && kalpParca(W / 2, canvas.clientHeight / 2)); n++) await sleep(60)
  await sleep(120)
  if (document.documentElement.scrollWidth > innerWidth) out.push(`page is ${document.documentElement.scrollWidth} wide`)
  for (const e of document.querySelectorAll('button')) if (e.offsetWidth && (e.scrollWidth > e.clientWidth + 1 || e.getBoundingClientRect().right > innerWidth || e.getBoundingClientRect().left < 0)) out.push('button cut: ' + e.textContent)
  for (const id of ['#ipucu', 'h1']) { const share = onHeart(box($(id))); if (share > .02) out.push(`${id} on the heart ${share.toFixed(2)}`) }
  const buttons = [...document.querySelectorAll('.dugmeler button')].filter(b => b.offsetWidth), rows = new Set(buttons.map(b => Math.round(b.getBoundingClientRect().top))).size
  if (rows > 2) out.push(`stage buttons in ${rows} rows`)
  const covered = Math.max(...buttons.map(b => onHeart(b.getBoundingClientRect()))); if (covered > .02) out.push(`stage button on the heart ${covered.toFixed(2)}`)
  if ($('#adac').offsetWidth) for (const view of ['outside', 'cut']) { if (view === 'cut') { $('#kesit').click(); await sleep(500) }
    $('#adac').click(); for (let n = 0; n < 40 && !$('#adlar span'); n++) await sleep(60)
    await sleep(200)
    const labels = [...document.querySelectorAll('#adlar span')], fixed = [box($('h1')), box($('#ipucu')), ...buttons.map(b => b.getBoundingClientRect())]
    if (labels.length < 5) out.push(`${view}: only ${labels.length} labels`)
    labels.forEach((a, i) => { const r = box(a); if (r.left < C.left || r.right > C.right || r.bottom > canvas.clientHeight) out.push(`${view}: label outside: ${a.textContent}`)
      if (a.scrollWidth > a.clientWidth + 1) out.push(`${view}: label too wide: ${a.textContent}`)
      if (onHeart(r) > .12) out.push(`${view}: label on the heart: ${a.textContent} ${onHeart(r).toFixed(2)}`)
      if (fixed.some(f => hits(r, f))) out.push(`${view}: label on fixed text: ${a.textContent}`)
      labels.slice(i + 1).forEach(b => { if (hits(r, box(b))) out.push(`${view}: ${a.textContent} hits ${b.textContent}`) }) })
    if (view === 'outside') $('#adac').click() }
  else { const list = [...document.querySelectorAll('#liste button')]
    for (const b of list) { b.click(); await sleep(60) }
    for (const b of list) { const e = document.createElement('span'); e.className = 'tek'; e.textContent = b.textContent; $('#adlar').append(e); if (e.offsetWidth > W - 16) out.push(`one label too wide: ${b.textContent} ${e.offsetWidth}`); e.remove() } }
  const heading = $('#bilgi h2'); if (heading.scrollWidth > heading.clientWidth + 1) out.push('heading cut: ' + heading.textContent)
  return out.join('\n')
}

const browser = async (queue, report) => {
  const profile = mkdtempSync(path.join(tmpdir(), 'kalp-'))
  const chrome = spawn('C:/Program Files/Google/Chrome/Application/chrome.exe', ['--headless=new', '--remote-debugging-port=0', `--user-data-dir=${profile}`, '--no-first-run', '--hide-scrollbars', 'about:blank'], { stdio: ['ignore', 'ignore', 'pipe'] })
  const base = await new Promise(r => { let s = ''; chrome.stderr.on('data', d => { s += d; const m = s.match(/ws:\/\/[^/]+/); if (m) r(m[0].replace('ws', 'http')) }) })
  const page = (await (await fetch(base + '/json')).json()).find(x => x.type === 'page'), ws = new WebSocket(page.webSocketDebuggerUrl); await new Promise(r => ws.onopen = r)
  let id = 0; const waiting = {}
  ws.onmessage = e => { const m = JSON.parse(e.data); if (m.id) waiting[m.id]?.(m.result ?? m.error); else if (m.method === 'Runtime.exceptionThrown') report.push('PAGE ERROR ' + (m.params.exceptionDetails.exception?.description ?? m.params.exceptionDetails.text)) }
  const send = (method, params = {}) => new Promise(r => { waiting[++id] = r; ws.send(JSON.stringify({ id, method, params })) })
  await send('Runtime.enable'); await send('Page.enable')
  await send('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-reduced-motion', value: 'reduce' }] })
  for (let job; (job = queue.shift());) { const [language, size] = job, [width, height, deviceScaleFactor] = SIZES[size]
    await send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor, mobile: width < 900 })
    await send('Page.navigate', { url: pathToFileURL(path.resolve(folder, language + '.html')).href }); await sleep(500)
    const r = await send('Runtime.evaluate', { expression: `(${measure})()`, awaitPromise: true, returnByValue: true })
    if (r.exceptionDetails) report.push(`${language} ${size}: SCRIPT ${r.exceptionDetails.exception?.description}`)
    for (const line of (r.result?.value ?? '').split('\n').filter(Boolean)) report.push(`${language} ${size}: ${line}`)
    if (pictures && size !== 'small') { await send('Runtime.evaluate', { expression: 'scrollTo(0,0)' }); await sleep(150); writeFileSync(path.join(pictures, `${language}-${size}.png`), Buffer.from((await send('Page.captureScreenshot', { format: 'png' })).data, 'base64')) } }
  ws.close(); chrome.kill(); await sleep(400); try { rmSync(profile, { recursive: true, force: true }) } catch {}
}

const jobs = languages.flatMap(l => Object.keys(SIZES).map(s => [l, s])), count = jobs.length, report = []
await Promise.all([1, 2, 3, 4, 5, 6, 7, 8].map(() => browser(jobs, report)))
console.log(report.sort().join('\n')); console.log(`${languages.length} languages, ${count} pages, ${report.length} findings`)
process.exit(report.length ? 1 : 0)
