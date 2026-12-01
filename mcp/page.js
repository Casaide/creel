// What the MCP's pages share (#264): the way to the server (its HTTP side, or an MCP App host's bridge when the server
// hands the page out as a ui:// resource and sets CREEL_MODE to app), the host's theme, and colour tokens for a canvas.
// Taken into each page where it says creel:page.
const APP = window.CREEL_MODE === 'app'
const bridge = (() => {
  let next = 1
  const waiting = new Map()
  const onTool = []
  window.addEventListener('message', (ev) => {
    const m = ev.data
    if (!m || m.jsonrpc !== '2.0') return
    if (m.id !== undefined && waiting.has(m.id) && (m.result !== undefined || m.error)) {
      const w = waiting.get(m.id); waiting.delete(m.id)
      m.error ? w.reject(new Error(m.error.message || 'error')) : w.resolve(m.result)
      return
    }
    if (m.method === 'ui/resource-teardown' && m.id !== undefined) { window.parent.postMessage({ jsonrpc: '2.0', id: m.id, result: {} }, '*'); return }
    if (m.method === 'ui/notifications/tool-result') onTool.forEach((f) => f(m.params))
    if (m.method === 'ui/notifications/host-context-changed') hostTheme(m.params)
    if (m.id !== undefined && m.method) window.parent.postMessage({ jsonrpc: '2.0', id: m.id, result: {} }, '*')
  })
  const request = (method, params) => new Promise((resolve, reject) => {
    const id = next++
    waiting.set(id, { resolve, reject })
    window.parent.postMessage({ jsonrpc: '2.0', id, method, params }, '*')
  })
  const notify = (method, params) => window.parent.postMessage({ jsonrpc: '2.0', method, params }, '*')
  return { request, notify, onTool }
})()

async function tool (name, args) {
  const r = await bridge.request('tools/call', { name, arguments: args || {} })
  if (r.isError) throw new Error(r.content && r.content[0] ? r.content[0].text : 'error')
  return JSON.parse(r.content[0].text)
}
// The host's light or dark, when it says (the page follows the system's otherwise).
function hostTheme (ctx) {
  const t = ctx && ctx.theme
  if (t === 'light' || t === 'dark') document.documentElement.dataset.theme = t
}


const $ = (id) => document.getElementById(id)
// A CSS colour token as the canvas can use it (light-dark() resolved by the browser), or a plain token's text.
const probe = document.createElement('i'); probe.style.display = 'none'; document.documentElement.appendChild(probe)
const css = (name) => {
  if (name === '--slab' || name === '--mono') return getComputedStyle(document.documentElement).getPropertyValue(name).trim()
  probe.style.color = 'var(' + name + ')'
  return getComputedStyle(probe).color
}

async function appStart (name, size) {
  if (!APP) return
  try {
    const init = await bridge.request('ui/initialize', { appCapabilities: { availableDisplayModes: ['inline', 'fullscreen'] }, clientInfo: { name, version: '0.1.0' }, protocolVersion: '2026-01-26' })
    hostTheme(init && init.hostContext)
    bridge.notify('ui/notifications/initialized', {})
    bridge.notify('ui/notifications/size-changed', size)
  } catch (e) {}
}

// Tells the chat about a note the person left, when they want it to (an MCP App only).
function tellChat (text) {
  if (APP) bridge.request('ui/message', { role: 'user', content: { type: 'text', text } }).catch(() => {})
}
