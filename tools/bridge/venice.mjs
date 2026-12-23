// Venice AI through its OpenAI-compatible Chat Completions API.
// Reads VENICE_API_KEY from the bridge's environment so the key never passes
// through Grove, project files, chat logs, or the sandbox.
import { createHash } from 'node:crypto'

let _fetchFn = null
async function veniceFetch(url, init) {
  if (!_fetchFn) {
    try {
      const { hostedFetch } = await import('./hosted.mjs')
      _fetchFn = hostedFetch
    } catch (e) {
      if (e?.code !== 'ERR_MODULE_NOT_FOUND') throw e
      _fetchFn = (input, opts) => fetch(input, { ...opts, redirect: 'error' })
    }
  }
  return _fetchFn(url, init)
}

const DEFAULT_BASE = 'https://api.venice.ai/api/v1'
const DEFAULT_MODEL = 'deepseek-v4-1-flash-uncensored'
const KEY_HELP = 'Set VENICE_API_KEY to a key from venice.ai/settings/api, then restart the bridge.'

// Built-in fallback metadata for the default model so max_completion_tokens,
// image cap, context window, and cost estimation work even before /models runs.
const FALLBACK_SPECS = {
  [DEFAULT_MODEL]: {
    id: DEFAULT_MODEL,
    name: 'DeepSeek V4.1 Flash Uncensored',
    efforts: ['none', 'low', 'high', 'max'],
    effort: 'high',
    vision: true,
    max_images: 10,
    context_limit: 1000000,
    max_output: 131072,
    pricing: { input: 0.165, output: 0.66, cache_input: 0.004125, cache_write: 0 }
  }
}

let catalogCache = new Map()
let catalogLoaded = false

export function resetCatalogCache() {
  catalogCache = new Map()
  catalogLoaded = false
}

function baseUrl() {
  return String(process.env.VENICE_API_BASE || DEFAULT_BASE).replace(/\/+$/, '')
}

function apiKey() {
  return String(process.env.VENICE_API_KEY || '').trim()
}

function formatUsd(n) {
  const num = Number(n)
  if (!Number.isFinite(num) || num <= 0) return '$0'
  if (num >= 1) return '$' + num.toFixed(2).replace(/\.00$/, '')
  if (num >= 0.01) return '$' + Number(num.toFixed(3)).toString()
  return '$' + Number(num.toFixed(4)).toString()
}

export function formatModelLabel(name, id, pricing) {
  const title = (typeof name === 'string' && name.trim()) ? name.trim() : id
  const inp = Number(pricing?.input)
  const out = Number(pricing?.output)
  if (Number.isFinite(inp) && Number.isFinite(out) && (inp > 0 || out > 0)) {
    return `${title} — ${formatUsd(inp)} / ${formatUsd(out)} per 1M`
  }
  return title
}

export function parseCatalog(doc) {
  const list = Array.isArray(doc?.data) ? doc.data : []
  const rows = []
  for (const m of list) {
    if (!m || typeof m !== 'object' || typeof m.id !== 'string' || !m.id.trim()) continue
    const spec = m.model_spec && typeof m.model_spec === 'object' ? m.model_spec : {}
    const caps = spec.capabilities && typeof spec.capabilities === 'object' ? spec.capabilities : {}
    if (caps.supportsFunctionCalling !== true) continue
    if (spec.offline === true) continue
    const efforts = caps.supportsReasoningEffort && Array.isArray(caps.reasoningEffortOptions)
      ? caps.reasoningEffortOptions.filter(v => typeof v === 'string' && v.trim())
      : []
    const defaultEffort = typeof caps.defaultReasoningEffort === 'string' && efforts.includes(caps.defaultReasoningEffort)
      ? caps.defaultReasoningEffort
      : (efforts[0] || '')
    const vision = caps.supportsVision === true
    let max_images = 0
    if (vision) {
      if (caps.supportsMultipleImages === false) max_images = 1
      else if (Number(caps.maxImages) > 0) max_images = Math.floor(Number(caps.maxImages))
    }
    const p = spec.pricing && typeof spec.pricing === 'object' ? spec.pricing : {}
    const pricing = {
      input: Number(p.input?.usd ?? 0) || 0,
      output: Number(p.output?.usd ?? 0) || 0,
      cache_input: Number(p.cache_input?.usd ?? 0) || 0,
      cache_write: Number(p.cache_write?.usd ?? 0) || 0
    }
    const name = typeof spec.name === 'string' && spec.name.trim() ? spec.name.trim() : m.id
    const row = {
      id: m.id,
      name,
      label: formatModelLabel(name, m.id, pricing),
      efforts,
      effort: defaultEffort,
      vision,
      max_images,
      context_limit: Number(spec.availableContextTokens || m.context_length || 0) || 0,
      max_output: Number(spec.maxCompletionTokens || 0) || 0,
      pricing
    }
    rows.push(row)
  }
  rows.sort((a, b) => {
    if (a.id === DEFAULT_MODEL && b.id !== DEFAULT_MODEL) return -1
    if (b.id === DEFAULT_MODEL && a.id !== DEFAULT_MODEL) return 1
    return 0
  })
  return rows
}

function storeCatalog(rows) {
  catalogCache = new Map()
  for (const r of rows) catalogCache.set(r.id, r)
  catalogLoaded = true
}

async function fetchCatalog(signal) {
  const res = await veniceFetch(`${baseUrl()}/models?type=text`, {
    method: 'GET',
    headers: { Accept: 'application/json' },
    signal
  })
  const text = await res.text()
  if (!res.ok) throw parseHttpError(res.status, text)
  let doc
  try { doc = JSON.parse(text) } catch { throw Error('Venice returned invalid model catalog JSON.') }
  const rows = parseCatalog(doc)
  storeCatalog(rows)
  return rows
}

async function getModelMeta(model, signal) {
  if (!catalogLoaded) {
    try { await fetchCatalog(signal) } catch { /* fall back to built-in defaults */ }
  }
  return catalogCache.get(model) || FALLBACK_SPECS[model] || {
    id: model, efforts: [], effort: '', vision: true, max_images: 0, context_limit: 0, max_output: 0,
    pricing: { input: 0, output: 0, cache_input: 0, cache_write: 0 }
  }
}

export async function models() {
  const key = apiKey()
  if (!key) throw Error(KEY_HELP)
  const rows = await fetchCatalog()
  // Verify key against Venice's zero-cost rate-limits endpoint; ignore 404 on minimal stand-ins.
  const check = await veniceFetch(`${baseUrl()}/api_keys/rate_limits`, {
    method: 'GET',
    headers: { Authorization: `Bearer ${key}`, Accept: 'application/json' }
  }).catch(() => null)
  if (check && (check.status === 401 || check.status === 403)) {
    throw parseHttpError(check.status, await check.text().catch(() => ''))
  }
  return rows
}

function parseHttpError(status, rawText) {
  let body = null
  try { body = JSON.parse(rawText) } catch { body = null }
  let msg = ''
  let code = ''
  let type = ''
  let retryableFlag
  if (body && typeof body === 'object') {
    if (typeof body.error === 'string' && body.error.trim()) msg = body.error.trim()
    else if (body.error && typeof body.error === 'object') {
      msg = String(body.error.message || '').trim()
      code = String(body.error.code || '')
      type = String(body.error.type || '')
    }
    if (!code && typeof body.code === 'string') code = body.code
    if (typeof body.retryable === 'boolean') retryableFlag = body.retryable
    if (body.details && typeof body.details === 'object' && msg === 'Invalid request parameters') {
      const detailStr = JSON.stringify(body.details).slice(0, 300)
      if (detailStr && detailStr !== '{}') msg += ': ' + detailStr
    }
  }
  if (!msg) msg = rawText?.trim().slice(0, 500) || `Venice returned HTTP ${status}.`
  const err = Object.assign(Error(msg), { status, code, type, error: body })
  if (retryableFlag === false) err.retryable = false
  if (status === 402 && body && (body.x402Version || /authentication required/i.test(msg))) {
    err.name = 'CredentialsError'
  }
  if (isVenicePolicyText(`${code} ${type} ${msg}`, status)) {
    err.refused = true
    err.policy_refusal = true
  }
  return err
}

function isVenicePolicyText(info, status = 0) {
  if (/content_policy_violation|adult_content_not_supported|content_filter|usage policy|content policy|safety policy|safety filter|policy violation|blocked by content|prohibited_content|invalid_prompt/i.test(info)) {
    return true
  }
  return status === 422 && /moderat|policy|adult content/i.test(info)
}

function sanitizeToolId(raw, fallback) {
  const s = String(raw || '').trim()
  if (s && s.length <= 64 && /^[A-Za-z0-9_-]+$/.test(s)) return s
  return fallback
}

function imagePart(img) {
  return {
    type: 'image_url',
    image_url: { url: `data:${img.mime_type};base64,${img.data}` },
    _meta: { label: String(img.label || '') }
  }
}

function enforceImageLimit(messages, meta) {
  const vision = meta?.vision !== false
  const limit = !vision ? 0 : (Number(meta?.max_images) > 0 ? Math.floor(Number(meta.max_images)) : Infinity)
  const slots = []
  let lastImgMsgIdx = -1
  messages.forEach((m, mi) => {
    if (!Array.isArray(m.content)) return
    let hasImg = false
    m.content.forEach((p, pi) => {
      if (p && p.type === 'image_url') {
        hasImg = true
        const lbl = String(p._meta?.label || '')
        slots.push({ mi, pi, isRef: mi <= 1 || lbl.startsWith('Reference picture:') })
      }
    })
    if (hasImg) lastImgMsgIdx = mi
  })

  const keep = new Set()
  if (limit === Infinity || slots.length <= limit) {
    for (let i = 0; i < slots.length; i++) keep.add(i)
  } else if (limit > 0) {
    // 1) Newest images from the latest image-bearing message first.
    const latest = []
    for (let i = slots.length - 1; i >= 0; i--) {
      if (slots[i].mi === lastImgMsgIdx) latest.push(i)
    }
    for (const idx of latest) {
      if (keep.size >= limit) break
      keep.add(idx)
    }
    // 2) User reference pictures next.
    for (let i = 0; i < slots.length && keep.size < limit; i++) {
      if (slots[i].isRef) keep.add(i)
    }
    // 3) Earlier viewed pictures, newest first.
    for (let i = slots.length - 1; i >= 0 && keep.size < limit; i--) {
      if (!keep.has(i)) keep.add(i)
    }
  }

  let slotCursor = 0
  let droppedNoticeAdded = false
  return messages.map(m => {
    if (!Array.isArray(m.content)) return m
    const nextParts = []
    for (const p of m.content) {
      if (p && p.type === 'image_url') {
        const idx = slotCursor++
        if (keep.has(idx)) {
          const { _meta, ...clean } = p
          nextParts.push(clean)
        } else if (!vision) {
          if (!droppedNoticeAdded) {
            nextParts.push({ type: 'text', text: '[Picture omitted: selected model does not accept images.]' })
            droppedNoticeAdded = true
          }
        } else {
          nextParts.push({ type: 'text', text: `[Earlier picture omitted to fit the ${limit}-picture request limit.]` })
        }
      } else {
        nextParts.push(p)
      }
    }
    const allText = nextParts.length > 0 && nextParts.every(p => p.type === 'text')
    if (allText) return { ...m, content: nextParts.map(p => p.text).join('\n') }
    if (nextParts.length === 0) return { ...m, content: '[Picture omitted.]' }
    return { ...m, content: nextParts }
  })
}

export function veniceMessages(turns, system, model = '', meta = {}) {
  const messages = []
  if (typeof system === 'string' && system.trim()) {
    messages.push({ role: 'system', content: system })
  }
  let idSeq = 0
  let pendingIdMap = null

  for (let i = 0; i < turns.length; i++) {
    const turn = turns[i]
    if (!turn || typeof turn !== 'object') continue
    const next = turns[i + 1]
    const nextResults = next && next.role === 'tool_results' && Array.isArray(next.results) ? next.results : null

    if (turn.role === 'compaction') {
      const text = String(turn.text || '').trim()
      if (text) messages.push({ role: 'assistant', content: text })
      pendingIdMap = null
    } else if (turn.role === 'user') {
      const text = String(turn.text || '')
      const images = Array.isArray(turn.images) ? turn.images : []
      if (images.length > 0) {
        const parts = []
        if (text) parts.push({ type: 'text', text })
        for (const img of images) {
          if (img.label) parts.push({ type: 'text', text: img.label })
          parts.push(imagePart(img))
        }
        messages.push({ role: 'user', content: parts })
      } else if (text) {
        messages.push({ role: 'user', content: text })
      }
      pendingIdMap = null
    } else if (turn.role === 'assistant') {
      pendingIdMap = null
      const own = turn.provider === 'venice' && (!turn.model || !model || turn.model === model) &&
        Array.isArray(turn.raw_items) && turn.raw_items.length > 0
      if (own) {
        const resultIds = new Set((nextResults || []).map(r => String(r?.call_id || '')))
        const idMap = new Map()
        for (const raw of turn.raw_items) {
          if (!raw || typeof raw !== 'object') continue
          const msg = { ...raw, role: 'assistant' }
          if (Array.isArray(msg.tool_calls) && msg.tool_calls.length > 0) {
            if (nextResults && nextResults.length > 0) {
              const matched = msg.tool_calls.filter(tc => tc && resultIds.has(String(tc.id || '')))
              if (matched.length > 0) {
                msg.tool_calls = matched
                for (const tc of matched) idMap.set(String(tc.id), String(tc.id))
              } else {
                delete msg.tool_calls
              }
            } else {
              delete msg.tool_calls
            }
          }
          if (msg.content === undefined) msg.content = msg.tool_calls?.length ? null : ''
          if (msg.content !== '' || msg.tool_calls?.length || msg.reasoning_content) {
            messages.push(msg)
          }
        }
        if (idMap.size > 0) pendingIdMap = idMap
      } else {
        // Foreign provider turn (e.g. Astra/OpenAI, Claude, Gemini, or another Venice model):
        // NEVER send foreign raw_items (encrypted reasoning / thought signatures); emit plain
        // messages and paired tool calls + results instead.
        const text = String(turn.text || '').trim()
        const tcs = Array.isArray(turn.tool_calls) ? turn.tool_calls.filter(c => c && typeof c === 'object' && c.name) : []
        const resultIds = new Set((nextResults || []).map(r => String(r?.call_id || '')))
        const idMap = new Map()
        const mappedCalls = []
        if (tcs.length > 0 && nextResults && nextResults.length > 0) {
          for (const tc of tcs) {
            const origId = String(tc.id || '')
            if (!resultIds.has(origId)) continue
            const safeId = sanitizeToolId(origId, `xcall_${++idSeq}`)
            idMap.set(origId, safeId)
            const argStr = typeof tc.arguments === 'string' ? tc.arguments : JSON.stringify(tc.arguments || {})
            mappedCalls.push({ id: safeId, type: 'function', function: { name: String(tc.name), arguments: argStr } })
          }
        }
        if (mappedCalls.length > 0) {
          messages.push({ role: 'assistant', content: text || null, tool_calls: mappedCalls })
          pendingIdMap = idMap
        } else {
          const extra = tcs.length > 0
            ? tcs.map(tc => `[called ${tc.name}(${JSON.stringify(tc.arguments || {})})]`).join('\n')
            : ''
          const combined = [text, extra].filter(Boolean).join('\n')
          if (combined) messages.push({ role: 'assistant', content: combined })
        }
      }
    } else if (turn.role === 'tool_results') {
      const results = Array.isArray(turn.results) ? turn.results : []
      if (!results.length) { pendingIdMap = null; continue }
      const toolImages = []
      const extraLines = []
      if (pendingIdMap && pendingIdMap.size > 0) {
        const emitted = new Set()
        for (const r of results) {
          if (!r || typeof r !== 'object') continue
          const origId = String(r.call_id || '')
          const mappedId = pendingIdMap.get(origId)
          if (mappedId && !emitted.has(mappedId)) {
            emitted.add(mappedId)
            messages.push({ role: 'tool', tool_call_id: mappedId, content: String(r.output || '') })
          } else {
            extraLines.push(`[${r.name || 'tool'}] ${r.output || ''}`)
          }
          if (Array.isArray(r.images)) toolImages.push(...r.images)
        }
      } else {
        for (const r of results) {
          if (!r || typeof r !== 'object') continue
          extraLines.push(`[${r.name || 'tool'}] ${r.output || ''}`)
          if (Array.isArray(r.images)) toolImages.push(...r.images)
        }
      }
      pendingIdMap = null
      if (toolImages.length > 0 || extraLines.length > 0) {
        const parts = []
        if (extraLines.length > 0) parts.push({ type: 'text', text: extraLines.join('\n') })
        if (toolImages.length > 0) {
          parts.push({ type: 'text', text: 'Viewed pictures from tool call:' })
          for (const img of toolImages) {
            if (img.label) parts.push({ type: 'text', text: img.label })
            parts.push(imagePart(img))
          }
        }
        messages.push({ role: 'user', content: parts })
      }
    }
  }
  return enforceImageLimit(messages, meta)
}

export function estimateCostUsd(usage, pricing) {
  if (!usage || !pricing) return 0
  const inp = Math.max(0, Number(usage.input_tokens || 0))
  const cached = Math.min(inp, Math.max(0, Number(usage.cached_input_tokens || 0)))
  const write = Math.min(inp - cached, Math.max(0, Number(usage.cache_write_tokens || 0)))
  const uncached = Math.max(0, inp - cached - write)
  const out = Math.max(0, Number(usage.output_tokens || 0))
  const inRate = Number(pricing.input || 0)
  const cacheInRate = Number(pricing.cache_input || inRate)
  const cacheWriteRate = Number(pricing.cache_write || inRate)
  const outRate = Number(pricing.output || 0)
  return (uncached * inRate + cached * cacheInRate + write * cacheWriteRate + out * outRate) / 1e6
}

function buildUsageAndCost(rawUsage, rawCost, pricing) {
  let usage
  if (rawUsage && typeof rawUsage === 'object') {
    const input_tokens = Number(rawUsage.prompt_tokens || 0)
    const output_tokens = Number(rawUsage.completion_tokens || 0)
    const cached_input_tokens = Number(rawUsage.prompt_tokens_details?.cached_tokens || 0)
    const cache_write_tokens = Number(rawUsage.prompt_tokens_details?.cache_creation_input_tokens ?? rawUsage.prompt_tokens_details?.cache_write_tokens ?? 0)
    const reasoning_tokens = Number(rawUsage.completion_tokens_details?.reasoning_tokens || 0)
    if (input_tokens > 0 || output_tokens > 0) {
      usage = { input_tokens, output_tokens }
      if (cached_input_tokens > 0) usage.cached_input_tokens = cached_input_tokens
      if (cache_write_tokens > 0) usage.cache_write_tokens = cache_write_tokens
      if (reasoning_tokens > 0) usage.reasoning_tokens = reasoning_tokens
    }
  }
  const estimated_usd = estimateCostUsd(usage, pricing)
  const usd = Number(rawCost?.usd || 0)
  const diem = Number(rawCost?.diem || 0)
  const billed = (Number.isFinite(usd) ? usd : 0) + (Number.isFinite(diem) ? diem : 0)
  let cost
  if (billed > 0) {
    cost = { usd: Number.isFinite(usd) ? usd : 0, diem: Number.isFinite(diem) ? diem : 0, total_usd: billed, estimated: false }
  } else if (estimated_usd > 0) {
    cost = { usd: estimated_usd, diem: 0, total_usd: estimated_usd, estimated: true }
  }
  return { usage, cost }
}

function promptCacheKey(model, system, messages) {
  const firstUser = messages.find(m => m.role === 'user')
  const seed = typeof firstUser?.content === 'string'
    ? firstUser.content.slice(0, 512)
    : JSON.stringify(firstUser?.content || '').slice(0, 512)
  const h = createHash('sha256').update(`${model}\n${system.slice(0, 512)}\n${seed}`).digest('hex').slice(0, 24)
  return `grove-${h}`
}

async function streamCompletion({ model, messages, tools, signal, effort, meta, onTextChunk, onThinking, onTool, system }) {
  const key = apiKey()
  if (!key) throw Error(KEY_HELP)

  const body = {
    model,
    messages,
    stream: true,
    stream_options: { include_usage: true },
    venice_parameters: { include_venice_system_prompt: false },
    prompt_cache_key: promptCacheKey(model, system || '', messages)
  }
  if (meta?.max_output > 0) body.max_completion_tokens = meta.max_output
  if (effort && (!meta?.efforts?.length || meta.efforts.includes(effort))) {
    body.reasoning_effort = effort
  }
  if (Array.isArray(tools) && tools.length > 0) {
    body.tools = tools.map(t => ({
      type: 'function',
      function: {
        name: t.name,
        description: t.description || '',
        parameters: t.parameters || { type: 'object', properties: {} }
      }
    }))
  }

  const res = await veniceFetch(`${baseUrl()}/chat/completions`, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${key}`,
      'Content-Type': 'application/json',
      Accept: 'text/event-stream'
    },
    body: JSON.stringify(body),
    signal
  })
  if (!res.ok) throw parseHttpError(res.status, await res.text())

  let content = ''
  let reasoningContent = ''
  const reasoningDetails = []
  let thoughtSignature = ''
  let extraContent = null
  let refusalText = ''
  let finishReason = ''
  let sawDone = false
  let rawUsage = null
  let rawCost = null
  const toolAcc = new Map()
  const announcedTools = new Set()

  function buildTurn(incomplete) {
    const rawToolCalls = []
    const parsedToolCalls = []
    const indices = [...toolAcc.keys()].sort((a, b) => a - b)
    for (const idx of indices) {
      const tc = toolAcc.get(idx)
      if (!tc || !tc.name) continue
      const argText = tc.arguments.trim()
      let parsedArgs = {}
      if (argText) {
        try {
          const val = JSON.parse(argText)
          if (!val || typeof val !== 'object' || Array.isArray(val)) continue
          parsedArgs = val
        } catch {
          // Drop unfinished/malformed tool call if stream cut mid-arguments.
          continue
        }
      } else if (incomplete) {
        continue
      }
      const id = tc.id || `vcall_${idx + 1}`
      const rawTc = { id, type: 'function', function: { name: tc.name, arguments: argText || '{}' } }
      if (tc.thought_signature) rawTc.thought_signature = tc.thought_signature
      if (tc.extra_content) rawTc.extra_content = tc.extra_content
      rawToolCalls.push(rawTc)
      parsedToolCalls.push({ id, name: tc.name, arguments: parsedArgs })
    }
    const assistantMsg = { role: 'assistant', content: content || (rawToolCalls.length ? null : '') }
    if (reasoningContent) assistantMsg.reasoning_content = reasoningContent
    if (reasoningDetails.length) assistantMsg.reasoning_details = reasoningDetails
    if (thoughtSignature) assistantMsg.thought_signature = thoughtSignature
    if (extraContent) assistantMsg.extra_content = extraContent
    if (rawToolCalls.length) assistantMsg.tool_calls = rawToolCalls

    const { usage, cost } = buildUsageAndCost(rawUsage, rawCost, meta?.pricing)
    const out = {
      provider: 'venice',
      model,
      raw_items: (content || reasoningContent || rawToolCalls.length || reasoningDetails.length || thoughtSignature) ? [assistantMsg] : [],
      messages: content.trim() ? [content.trim()] : [],
      tool_calls: parsedToolCalls,
      incomplete
    }
    if (usage) out.usage = usage
    if (cost) out.cost = cost
    if (meta?.context_limit > 0) out.context_limit = meta.context_limit
    return out
  }

  function processEvent(dataText) {
    if (!dataText) return
    if (dataText === '[DONE]') { sawDone = true; return }
    let chunk
    try { chunk = JSON.parse(dataText) } catch { return }
    if (!chunk || typeof chunk !== 'object') return
    if (chunk.error) {
      const eobj = typeof chunk.error === 'object' ? chunk.error : { message: String(chunk.error) }
      const msg = String(eobj.message || 'Venice stream failed.').trim()
      const code = String(eobj.code || '')
      const type = String(eobj.type || '')
      if (isVenicePolicyText(`${code} ${type} ${msg}`)) {
        throw Object.assign(Error(msg), { code, type, refused: true, policy_refusal: true })
      }
      const err = Object.assign(Error(msg), { code, type, error: eobj })
      if (eobj.retry_after || /server_error|overloaded|rate_limit|timeout|api_error|unavailable/i.test(`${code} ${type} ${msg}`)) {
        err.retryable = true
      }
      throw err
    }
    if (chunk.usage && typeof chunk.usage === 'object') rawUsage = chunk.usage
    if (chunk.cost && typeof chunk.cost === 'object') rawCost = chunk.cost
    if (!Array.isArray(chunk.choices) || chunk.choices.length === 0) return
    const choice = chunk.choices[0]
    if (!choice || typeof choice !== 'object') return
    if (typeof choice.finish_reason === 'string' && choice.finish_reason) {
      finishReason = choice.finish_reason
    }
    const delta = choice.delta
    if (!delta || typeof delta !== 'object') return
    const hasReasoningContent = typeof delta.reasoning_content === 'string' && delta.reasoning_content
    if (hasReasoningContent) {
      reasoningContent += delta.reasoning_content
      onThinking?.(delta.reasoning_content)
    }
    if (Array.isArray(delta.reasoning_details)) {
      for (const rd of delta.reasoning_details) {
        if (rd && typeof rd === 'object') {
          reasoningDetails.push(rd)
          if (!hasReasoningContent) {
            const readable = typeof rd.summary === 'string' ? rd.summary : (typeof rd.text === 'string' ? rd.text : '')
            if (readable) onThinking?.(readable)
          }
        }
      }
    }
    if (typeof delta.thought_signature === 'string' && delta.thought_signature) {
      thoughtSignature = delta.thought_signature
    }
    if (delta.extra_content && typeof delta.extra_content === 'object') {
      extraContent = delta.extra_content
    }
    if (typeof delta.refusal === 'string' && delta.refusal) {
      refusalText += delta.refusal
    }
    if (typeof delta.content === 'string' && delta.content) {
      content += delta.content
      onTextChunk?.(delta.content)
    }
    if (Array.isArray(delta.tool_calls)) {
      for (const dtc of delta.tool_calls) {
        if (!dtc || typeof dtc !== 'object') continue
        const idx = Number.isInteger(dtc.index) ? dtc.index : toolAcc.size
        let cur = toolAcc.get(idx)
        if (!cur) {
          cur = { id: '', name: '', arguments: '', thought_signature: '', extra_content: null }
          toolAcc.set(idx, cur)
        }
        const argDelta = typeof dtc.function?.arguments === 'string' ? dtc.function.arguments : ''
        if (typeof dtc.id === 'string' && dtc.id) cur.id = dtc.id
        if (typeof dtc.function?.name === 'string' && dtc.function.name) cur.name += dtc.function.name
        if (argDelta) cur.arguments += argDelta
        if (typeof dtc.thought_signature === 'string' && dtc.thought_signature) cur.thought_signature = dtc.thought_signature
        if (dtc.extra_content && typeof dtc.extra_content === 'object') cur.extra_content = dtc.extra_content
        if (cur.name && !announcedTools.has(idx)) {
          announcedTools.add(idx)
          const tid = cur.id || `vcall_${idx + 1}`
          if (onTool) {
            onTool({ phase: 'start', id: tid, name: cur.name })
            if (cur.arguments) onTool({ phase: 'delta', id: tid, name: cur.name, delta: cur.arguments })
          } else {
            onThinking?.('\nTool · ' + cur.name.replaceAll('_', ' ') + '\n')
          }
        } else if (announcedTools.has(idx) && argDelta && onTool) {
          onTool({ phase: 'delta', id: cur.id || `vcall_${idx + 1}`, name: cur.name, delta: argDelta })
        }
      }
    }
  }

  const reader = res.body?.pipeThrough(new TextDecoderStream()).getReader()
  if (!reader) throw Error('Venice returned an empty response stream.')
  let buf = ''
  let eventLines = []
  try {
    while (true) {
      const { value, done } = await reader.read()
      if (done) break
      buf += value
      let nl
      while ((nl = buf.indexOf('\n')) >= 0) {
        const line = buf.slice(0, nl).replace(/\r$/, '')
        buf = buf.slice(nl + 1)
        if (line.startsWith('data:')) {
          eventLines.push(line.slice(5).trimStart())
        } else if (line === '' && eventLines.length > 0) {
          processEvent(eventLines.join('\n'))
          eventLines = []
        }
      }
    }
    if (buf.startsWith('data:')) eventLines.push(buf.slice(5).trimStart())
    if (eventLines.length > 0) processEvent(eventLines.join('\n'))
  } catch (error) {
    if (error?.refused || error?.policy_refusal) throw error
    const partialTurn = buildTurn(true)
    for (let cause = error; cause; cause = cause.cause) {
      if (['ECONNRESET', 'UND_ERR_SOCKET'].includes(cause.code)) {
        throw Object.assign(Error('The provider connection dropped.'), { retryable: true, turn: partialTurn })
      }
    }
    if (partialTurn.raw_items.length > 0 || partialTurn.tool_calls.length > 0) {
      error.turn = partialTurn
    }
    throw error
  }

  if (finishReason === 'content_filter' || refusalText.trim()) {
    const rmsg = refusalText.trim() || content.trim() || 'Venice declined this request due to content filtering.'
    throw Object.assign(Error(rmsg), { refused: true, policy_refusal: true })
  }
  if (finishReason === 'length') {
    throw Object.assign(Error('Venice reached its output limit.'), { retryable: true, turn: buildTurn(true) })
  }
  if (!sawDone && !finishReason) {
    throw Object.assign(Error('Venice left the reply incomplete.'), { retryable: true, turn: buildTurn(true) })
  }
  const finalTurn = buildTurn(false)
  if (onTool) {
    for (const tc of finalTurn.tool_calls) {
      onTool({ phase: 'done', id: tc.id, name: tc.name, arguments: tc.arguments })
    }
  }
  return finalTurn
}

export async function plan(model, prompt, signal, system, onTextChunk, onThinking, effort, images = []) {
  const meta = await getModelMeta(model, signal)
  const turns = [{ role: 'user', text: prompt, images }]
  const messages = veniceMessages(turns, system, model, meta)
  try {
    const turn = await streamCompletion({ model, messages, tools: [], signal, effort, meta, onTextChunk, onThinking, system })
    return turn.messages.join('\n\n')
  } catch (error) {
    if (error?.turn && !error.refused) {
      throw Object.assign(Error(error.message), { partial: (error.turn.messages || []).join('\n\n'), retryable: error.retryable })
    }
    throw error
  }
}

export async function chat(model, turns, tools, signal, system, onTextChunk, onThinking, effort, onTool) {
  const meta = await getModelMeta(model, signal)
  const messages = veniceMessages(turns, system, model, meta)
  return await streamCompletion({ model, messages, tools, signal, effort, meta, onTextChunk, onThinking, onTool, system })
}

export function problem(error) {
  if (error?.name === 'CredentialsError' || error?.status === 401) return KEY_HELP
  if (error?.status === 402) {
    if (/spend limit|balance|credit|diem/i.test(String(error.message || ''))) return error.message
    return KEY_HELP
  }
  return error?.message || 'Venice request failed.'
}
