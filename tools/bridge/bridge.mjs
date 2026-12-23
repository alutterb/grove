// Standalone Grove model adapter. Only explicitly supplied local files can run.
// Claude and Gemini requests use the official SDKs with the user's own sign-in or key.
import { createServer } from 'node:http'
import { pathToFileURL } from 'node:url'
import { parseArgs } from 'node:util'
import { loadGGUFs } from './gguf.mjs'
import * as claude from './claude.mjs'
import * as gemini from './gemini.mjs'
import * as venice from './venice.mjs'

const planUsedUp = /insufficient_quota|insufficient usd or diem balance|spend[ _-]?limit|usage[ _-]?limit|credit balance|plan[ _-]?limit|per[ _-]?day|daily|limit:\s*0\b/i
const lengthExceeded = /context[_ ]length[_ ]exceeded|too[_ ]many[_ ]tokens|exceeds the model'?s maximum context|maximum context length|prompt is too long|input is too long|too many tokens|token count exceeds|exceeds the maximum number of tokens|input token count|context window/i
const policyRefusal = /usage policy|content filtering policy|content policy|safety policy|safety filter|policy violation|flagged as potentially violating|prohibited_content|blocked by safety|invalid_prompt|content_policy_violation|adult_content_not_supported|adult content is not supported|content_filter/i

export function isPolicyRefusal(error) {
  if (!error) return false
  if (error.refused || error.policy_refusal) return true
  const info = [error.code, error.type, error.message, JSON.stringify(error.error || '')].join(' ')
  return policyRefusal.test(info)
}

export function isContextTooLong(error) {
  if (!error || isPolicyRefusal(error)) return false
  const info = [error.code, error.type, error.message, JSON.stringify(error.error || '')].join(' ')
  return lengthExceeded.test(info)
}

// Single decision point for transient hosted provider errors vs terminal failures.
export function isRetryable(error) {
  if (!error || error.code === 'ERR_MODULE_NOT_FOUND' || error.name === 'CredentialsError' || error.refused || error.retryable === false) return false
  const msg = String(error.message || '')
  if (/credit balance|insufficient usd or diem balance|spend limit|API key|not signed in|ant auth login/i.test(msg)) return false
  const status = Number(error.status ?? error.statusCode ?? error.error?.code ?? 0)
  if (status === 400 || status === 401 || status === 402 || status === 403 || status === 404 || status === 422) return false
  if (status === 408 || (status >= 500 && status < 600)) return true
  const info = [error.type, error.code, msg, JSON.stringify(error.error || '')].join(' ')
  if (status === 429 || /rate_limit|resource_exhausted/i.test(info)) return !planUsedUp.test(info)
  for (let cause = error; cause; cause = cause.cause) {
    if (['ECONNRESET', 'ECONNREFUSED', 'ETIMEDOUT', 'ENOTFOUND', 'EAI_AGAIN', 'EPIPE',
      'UND_ERR_SOCKET', 'UND_ERR_CONNECT_TIMEOUT', 'UND_ERR_HEADERS_TIMEOUT', 'UND_ERR_BODY_TIMEOUT'].includes(cause.code))
      return true
  }
  if (error.name === 'APIConnectionError' || error.name === 'APIConnectionTimeoutError') return true
  return /gateway[_ ]timeout|service[_ ]unavailable|temporarily unavailable|overloaded|api_error|internal_error|timeout_error|internal server error|fetch failed|socket hang up/i.test(info)
}

// Status, refusal, length and retry flags Grove acts on, for every provider error reply.
function errorFlags(error) {
  const flags = {}
  const status = Number(error.status ?? error.statusCode ?? error.error?.code ?? 0)
  if (status) flags.http_status = status
  if (isPolicyRefusal(error)) return { ...flags, refused: true, policy_refusal: true }
  if (isContextTooLong(error)) flags.context_too_long = true
  if (error.retryable || isRetryable(error)) flags.retryable = true
  return flags
}

const validImageMime = new Set(['image/jpeg', 'image/png', 'image/webp', 'image/gif'])
const validBase64 = /^[A-Za-z0-9+/]+={0,2}$/

function parseImages(raw) {
  if (raw === undefined) return []
  if (!Array.isArray(raw)) return null
  const out = []
  for (const item of raw) {
    if (!item || typeof item !== 'object') return null
    const { data, mime_type: mimeType, label } = item
    if (typeof data !== 'string' || !data.length || !validBase64.test(data)) return null
    if (typeof mimeType !== 'string' || !validImageMime.has(mimeType)) return null
    if (label !== undefined && typeof label !== 'string') return null
    out.push({ data, mime_type: mimeType, label: label || '' })
  }
  return out
}

function serve(models, providers = {}) {
  const registry = new Map(models.map(model => [model.name, model]))
  if (registry.size !== models.length) throw Error('Supply unique GGUF filenames.')
  return createServer({ requestTimeout: 0, headersTimeout: 6000 }, async (req, res) => {
    function start(status, type) {
      res.writeHead(status, {
        'Content-Type': type + '; charset=utf-8', 'Cache-Control': 'no-store',
        'X-Content-Type-Options': 'nosniff', 'Cross-Origin-Resource-Policy': 'same-origin'
      })
    }
    function send(status, payload) {
      if (res.destroyed || res.writableEnded) return
      if (res.headersSent) return res.end(JSON.stringify(payload) + '\n')
      start(status, 'application/json')
      res.end(JSON.stringify(payload))
    }
    const fail = (status, error) => send(status, {error})
    if (req.headers.host !== '127.0.0.1:' + req.socket.localPort ||
        req.headers.origin || req.headers['sec-fetch-site'] ||
        req.headers['x-grove-client'] !== 'editor')
      return fail(403, 'Use the local Grove editor.')
    // /api/models and /api/plan serve GGUF files; /api/claude|gemini|venice/... the hosted providers.
    const [, name, action] = req.url.match(/^\/api\/(?:(claude|gemini|venice)\/)?(models|plan|compact)$/) || []
    const provider = providers[name]
    if (!action || (name && !provider)) return fail(404, 'Unknown request.')
    if (req.method === 'GET' && action === 'models') {
      if (!provider) return send(200,{models:[...registry.keys()]})
      try { return send(200,{models:await provider.models()}) }
      catch (e) { return fail(502, provider.problem(e)) }
    }
    if (req.method !== 'POST' || (action !== 'plan' && action !== 'compact')) return fail(404, 'Unknown request.')
    if (action === 'compact' && (!provider || typeof provider.compact !== 'function'))
      return send(404, { error: 'Provider does not offer server-side compaction.', unsupported: true })
    if (!/^application\/json(?:\s*;|$)/i.test(req.headers['content-type'] || ''))
      return fail(415, 'Send JSON.')
    let data
    try {
      const chunks = []
      for await (const chunk of req.iterator({destroyOnReturn:false})) {
        chunks.push(chunk)
      }
      data = JSON.parse(Buffer.concat(chunks).toString('utf8'))
    } catch { return fail(400, 'Invalid JSON.') }
    const {model, prompt, system, turns, tools, instructions} = data || {}
    const isChat = Boolean(provider && (action === 'compact' || Array.isArray(turns)))
    if (!provider && !registry.has(model)) return fail(400, 'Unknown model. Use the filename of a loaded GGUF.')
    if (provider && (typeof model !== 'string' || !model.trim())) return fail(400, 'Choose a model.')
    if (typeof system !== 'string' || !system.trim() || (!provider && system.length > 8000))
      return fail(400, 'Check your model prompt and instructions.')
    if (isChat) {
      if (turns.length === 0 || turns.some(t => !t || typeof t !== 'object'))
        return fail(400, 'Check your conversation turns.')
      for (const t of turns) {
        if (t.images !== undefined && parseImages(t.images) === null) return fail(400, 'Check your image attachments.')
        if (Array.isArray(t.results)) {
          for (const r of t.results) {
            if (r?.images !== undefined && parseImages(r.images) === null) return fail(400, 'Check your image attachments.')
          }
        }
      }
      if (tools !== undefined && (!Array.isArray(tools) || tools.some(t => !t || typeof t.name !== 'string' || !t.name.trim())))
        return fail(400, 'Check your tool definitions.')
    } else if (typeof prompt !== 'string' || !prompt.trim()) {
      return fail(400, 'Check your model prompt and instructions.')
    }
    const images = isChat ? [] : parseImages(data?.images)
    if (images === null) return fail(400, 'Check your image attachments.')
    if (!provider && images.length > 0) return fail(400, 'GGUF models do not accept images.')
    const abort = new AbortController()
    res.once('close', () => abort.abort())
    const signal = abort.signal
    // Keep normal JSON errors until the first token. Once streaming, end
    // with exactly one raw result or error record, even if generation fails.
    // Reply text arrives as {delta} rows, reasoning summaries as {thinking} rows.
    function write(row) {
      if (signal.aborted || res.destroyed || res.writableEnded) return
      if (!res.headersSent) start(200, 'application/x-ndjson')
      res.write(JSON.stringify(row) + '\n')
    }
    const onTextChunk = data.stream === true ? delta => { if (delta) write({delta}) } : undefined
    const onThinking = data.stream === true ? thinking => { if (thinking) write({thinking}) } : undefined
    const onTool = data.stream === true ? tool => { if (tool) write({tool}) } : undefined
    try {
      if (action === 'compact') {
        const compacted = await provider.compact(model, turns, tools || [], signal, system, typeof instructions === 'string' ? instructions : '')
        return send(200, { ok: true, ...compacted })
      }
      if (isChat) {
        const turn = await provider.chat(model, turns, tools || [], signal, system, onTextChunk, onThinking, data.effort, onTool)
        send(200, {turn})
      } else {
        const raw = provider
          ? await provider.plan(model, prompt, signal, system, onTextChunk, onThinking, data.effort, images)
          : await registry.get(model).plan(prompt, signal, system, onTextChunk)
        send(200, {raw})
      }
    } catch (e) {
      if (e?.turn && typeof e.turn === 'object') {
        return send(200, {error: e.message || 'The reply was interrupted.', turn: e.turn, ...errorFlags(e)})
      }
      if (typeof e.partial === 'string') return send(200, {error:e.message, partial:e.partial})
      // The SDKs wrap the socket error more than one cause deep.
      for (let cause = e; cause; cause = cause.cause) {
        if (['ECONNRESET', 'UND_ERR_SOCKET'].includes(cause.code))
          return send(200, {error:'The provider connection dropped.', partial:'', retryable:true})
      }
      if (provider) {
        const flags = errorFlags(e)
        const payload = {error: flags.refused ? String(e.message || provider.problem(e)) : provider.problem(e), ...flags}
        return send(502, payload)
      }
      const context = e.context || e.name === 'InsufficientMemoryError' || /context/i.test(e.message || '')
      fail(422, context ? e.message : 'Model failed or busy. Retry with a shorter request.')
    }
  })
}
export {serve}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  let models
  try {
    const files = parseArgs({ options:{gguf:{type:'string',multiple:true}} }).values.gguf || []
    if (files.some(f => !/\.gguf$/i.test(f)))
      throw Error('Usage: node bridge.mjs [--gguf /path/one.gguf] [--gguf /path/two.gguf]')
    models = await loadGGUFs(files)
    const server = serve(models, {claude, gemini, venice})
    server.on('error', async e => {
      console.error(e.code === 'EADDRINUSE' ? 'Port 4389 is occupied. Stop the other Grove server first.' : e.message)
      await Promise.allSettled(models.map(m => m.dispose()))
      process.exitCode = 1
    })
    server.listen(4389, '127.0.0.1', () => console.log('Grove bridge ready at 127.0.0.1:4389 for Claude, Gemini, Venice and GGUF',models.map(m=>m.name)))
  } catch (e) {
    console.error(e.code === 'ERR_MODULE_NOT_FOUND' ? 'Run npm install inside tools/bridge first.' : e.message)
    process.exitCode = 1
  }
}
