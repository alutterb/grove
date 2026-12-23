// Gemini through Google's official SDK and the Interactions API. The SDK reads
// GEMINI_API_KEY (or GOOGLE_API_KEY) from the bridge's environment, so the key
// never passes through Grove. The SDK is imported only when a Gemini route is used.

const keyHelp = 'Set GEMINI_API_KEY to a key from Google AI Studio, then restart the bridge.'

async function client() {
  // Without a key the SDK tries Google Cloud credentials instead, slowly and with a confusing error.
  if (!process.env.GEMINI_API_KEY && !process.env.GOOGLE_API_KEY) throw Error(keyHelp)
  const { GoogleGenAI } = await import('@google/genai')
  const { hostedFetch } = await import('./hosted.mjs')
  return new GoogleGenAI({httpOptions: {fetch: hostedFetch}})
}

// Each model's default thinking level and the levels it accepts, from Google's table:
// https://aistudio.google.com/docs/thinking#thinking-levels
// The API does not list levels per model. gemini-2.5-flash-lite is left out
// because its default is thinking off, which is not a level.
const thinkingLevels = {
  'gemini-4-carbon': { effort: 'medium', efforts: ['low', 'medium', 'high'] },
  'gemini-4-neon': { effort: 'high', efforts: ['low', 'medium', 'high', 'xhigh'] },
  'gemini-helium': { effort: 'high', efforts: ['minimal', 'low', 'medium', 'high', 'xhigh'] },
  'gemini-4-hydrogen': { effort: 'high', efforts: ['low', 'medium', 'high', 'xhigh'] },
  'gemini-3.8-flash': { effort: 'medium', efforts: ['low', 'medium', 'high'] },
  'gemini-3.6-flash': { effort: 'medium', efforts: ['minimal', 'low', 'medium', 'high'] },
  'gemini-3.5-flash-lite': { effort: 'minimal', efforts: ['minimal', 'low', 'medium', 'high'] },
  'gemini-3.1-pro-preview': { effort: 'high', efforts: ['low', 'medium', 'high'] },
  'gemini-3.1-flash-lite': { effort: 'minimal', efforts: ['minimal', 'low', 'medium', 'high'] },
  'gemini-nano-banana-3': { effort: 'medium', efforts: ['minimal', 'medium', 'high'] },
  'gemini-nano-banana-2.1': { effort: 'medium', efforts: ['minimal', 'medium', 'high'] },
  'gemini-3.1-flash-lite-image': { effort: 'minimal', efforts: ['minimal', 'high'] },
  'gemini-3-flash-preview': { effort: 'high', efforts: ['minimal', 'low', 'medium', 'high'] },
  'gemini-3-pro-preview': { effort: 'high', efforts: ['low', 'high'] },
  'gemini-robotics-er-2-preview': { effort: 'high', efforts: ['minimal', 'low', 'medium', 'high'] }
}

export async function models() {
  const rows = []
  for await (const model of await (await client()).models.list()) {
    if (!model.supportedActions?.includes('generateContent')) continue
    const id = model.name.replace(/^models\//, '')
    const levels = thinkingLevels[id] || { effort: '', efforts: [] }
    rows.push({ id, efforts: levels.efforts, effort: levels.effort })
  }
  return rows
}

// Streams thought summaries and reply text as they arrive. Returns the reply text.
// store: false keeps the request out of Google's stored interaction history.
// effort is the level picked in AI setup, sent as generation_config.thinking_level.
// images follow Google's Interactions API multimodal input format:
// https://ai.google.dev/gemini-api/docs/interactions
// https://ai.google.dev/gemini-api/docs/image-understanding
export async function plan(model, prompt, signal, system, onTextChunk, onThinking, effort, images = []) {
  const config = { thinking_summaries: 'auto' }
  if (effort) config.thinking_level = effort
  let input = prompt
  if (Array.isArray(images) && images.length > 0) {
    input = [{ type: 'text', text: prompt }]
    for (const img of images) {
      if (img.label) input.push({ type: 'text', text: img.label })
      input.push({ type: 'image', data: img.data, mime_type: img.mime_type, resolution: 'medium' })
    }
  }
  const stream = await (await client()).interactions.create({
    model,
    input,
    system_instruction: system,
    generation_config: config,
    store: false,
    stream: true
  }, { signal })
  let raw = ''
  let status = ''
  for await (const event of stream) {
    if (event.event_type === 'error')
      throw Object.assign(Error(event.error?.message || 'Gemini request failed.'), {code:event.error?.code})
    // The SDK continues long replies itself. Only the last completed event has the final status.
    if (event.event_type === 'interaction.completed') status = event.interaction.status
    if (event.event_type === 'step.start' && event.step.type.endsWith('_call')) {
      const name = event.step.name || event.step.type.slice(0, -5)
      onThinking?.('\nTool · ' + name.replaceAll('_', ' ') + '\n')
    }
    if (event.event_type !== 'step.delta') continue
    if (event.delta.type === 'thought_summary' && event.delta.content?.type === 'text') onThinking?.(event.delta.content.text)
    if (event.delta.type === 'text') {
      raw += event.delta.text
      onTextChunk?.(event.delta.text)
    }
  }
  if (!status || status === 'incomplete') throw Object.assign(Error('Gemini left the reply incomplete.'), {partial:raw})
  if (status !== 'completed') throw Error('Gemini stopped before finishing.')
  return raw
}

function geminiSteps(turns) {
  const steps = []
  let prevWasGemini = false
  for (const turn of turns) {
    if (!turn || typeof turn !== 'object') continue
    if (turn.role === 'compaction') {
      const text = String(turn.text || '').trim()
      if (text) steps.push({ type: 'model_output', content: [{ type: 'text', text }] })
      prevWasGemini = false
    } else if (turn.role === 'user') {
      const content = []
      const text = String(turn.text || '')
      if (text) content.push({ type: 'text', text })
      for (const img of Array.isArray(turn.images) ? turn.images : []) {
        if (img.label) content.push({ type: 'text', text: img.label })
        content.push({ type: 'image', data: img.data, mime_type: img.mime_type, resolution: 'medium' })
      }
      if (content.length > 0) steps.push({ type: 'user_input', content })
      prevWasGemini = false
    } else if (turn.role === 'assistant') {
      if (turn.provider === 'gemini' && Array.isArray(turn.raw_items) && turn.raw_items.length > 0) {
        for (const item of turn.raw_items) steps.push(item)
        prevWasGemini = true
      } else {
        const parts = []
        const text = String(turn.text || '').trim()
        if (text) parts.push(text)
        if (Array.isArray(turn.tool_calls) && turn.tool_calls.length > 0) {
          for (const tc of turn.tool_calls) {
            if (tc && typeof tc === 'object' && tc.name) {
              parts.push(`[Tool call ${tc.name}: ${JSON.stringify(tc.arguments || {})}]`)
            }
          }
        }
        if (parts.length > 0) steps.push({ type: 'model_output', content: [{ type: 'text', text: parts.join('\n') }] })
        prevWasGemini = false
      }
    } else if (turn.role === 'tool_results') {
      const results = Array.isArray(turn.results) ? turn.results : []
      if (!results.length) continue
      if (prevWasGemini) {
        for (const r of results) {
          const imgs = Array.isArray(r.images) ? r.images : []
          const result = imgs.length > 0
            ? [
                ...(r.output ? [{ type: 'text', text: String(r.output) }] : []),
                ...imgs.flatMap(img => [
                  ...(img.label ? [{ type: 'text', text: img.label }] : []),
                  { type: 'image', data: img.data, mime_type: img.mime_type, resolution: 'medium' }
                ])
              ]
            : String(r.output || '')
          const step = { type: 'function_result', call_id: String(r.call_id || ''), name: String(r.name || ''), result }
          if (r.is_error) step.is_error = true
          steps.push(step)
        }
      } else {
        const content = []
        for (const r of results) {
          content.push({ type: 'text', text: `[${r.name || 'tool'}] ${r.output || ''}` })
          for (const img of Array.isArray(r.images) ? r.images : []) {
            if (img.label) content.push({ type: 'text', text: img.label })
            content.push({ type: 'image', data: img.data, mime_type: img.mime_type, resolution: 'medium' })
          }
        }
        steps.push({ type: 'user_input', content })
      }
      prevWasGemini = false
    }
  }
  return steps
}

function summarizeSteps(steps, incomplete = false, usage = undefined) {
  const messages = []
  const tool_calls = []
  for (const s of steps) {
    if (!s || typeof s !== 'object') continue
    if (s.type === 'model_output' && Array.isArray(s.content)) {
      const txt = s.content.filter(c => c?.type === 'text' && typeof c.text === 'string').map(c => c.text).join('').trim()
      if (txt) messages.push(txt)
    } else if (s.type === 'function_call') {
      tool_calls.push({ id: String(s.id || ''), name: String(s.name || ''), arguments: s.arguments && typeof s.arguments === 'object' ? s.arguments : {} })
    }
  }
  const out = { provider: 'gemini', raw_items: steps, messages, tool_calls, incomplete }
  if (usage) out.usage = usage
  return out
}

// Native multi-turn tool-calling turn over Google's Interactions API.
// Preserves thought steps (including thought signatures), model_output, and
// function_call steps verbatim across turns and across dropped streams.
export async function chat(model, turns, tools, signal, system, onTextChunk, onThinking, effort, onTool) {
  const config = { thinking_summaries: 'auto' }
  if (effort) config.thinking_level = effort
  const body = {
    model,
    input: geminiSteps(turns),
    system_instruction: system,
    generation_config: config,
    store: false,
    stream: true
  }
  if (Array.isArray(tools) && tools.length > 0) {
    body.tools = tools.map(t => ({ type: 'function', name: t.name, description: t.description || '', parameters: t.parameters || { type: 'object', properties: {} } }))
  }
  const stream = await (await client()).interactions.create(body, { signal })
  const openSteps = new Map()
  const completedSteps = []
  let finalSteps = null
  let usage = undefined
  let status = ''
  let interactionError = null
  try {
    for await (const event of stream) {
      if (event.event_type === 'error') {
        const msg = event.error?.message || 'Gemini request failed.'
        const code = event.error?.code
        const isPolicy = /safety|prohibited_content|blocklist|recitation|policy|content[_ ]filter/i.test(`${code || ''} ${msg}`)
        throw Object.assign(Error(msg), { code, status: event.error?.status ?? code, ...(isPolicy ? { refused: true, policy_refusal: true } : {}) })
      }
      if (event.event_type === 'interaction.completed') {
        status = event.interaction?.status || ''
        if (event.interaction?.error) interactionError = event.interaction.error
        const u = event.interaction?.usage
        if (u && typeof u === 'object') {
          const input_tokens = Number(u.total_input_tokens || u.initial_input_tokens || 0)
          const output_tokens = Number(u.total_output_tokens || 0)
          if (input_tokens > 0 || output_tokens > 0) usage = { input_tokens, output_tokens }
        }
        if (Array.isArray(event.interaction?.steps) && event.interaction.steps.length >= completedSteps.length) {
          finalSteps = event.interaction.steps
        }
      } else if (event.event_type === 'step.start') {
        const s = event.step || {}
        const rec = { ...s }
        if (s.type === 'thought') {
          rec.summary = Array.isArray(s.summary) ? [...s.summary] : []
          rec.signature = typeof s.signature === 'string' ? s.signature : ''
        } else if (s.type === 'model_output') {
          rec._text = ''
          rec._other = Array.isArray(s.content) ? s.content.filter(c => c?.type !== 'text') : []
        } else if (s.type === 'function_call') {
          rec._argJson = ''
          rec.arguments = s.arguments && typeof s.arguments === 'object' ? s.arguments : {}
        }
        openSteps.set(event.index, rec)
        if (typeof s.type === 'string' && s.type.endsWith('_call')) {
          const name = s.name || s.type.slice(0, -5)
          if (onTool) {
            const ev = { phase: 'start', id: String(s.id || `gcall_${event.index}`), name: String(name) }
            if (rec.arguments && typeof rec.arguments === 'object' && Object.keys(rec.arguments).length > 0) {
              ev.arguments = rec.arguments
            }
            onTool(ev)
          } else {
            onThinking?.('\nTool · ' + name.replaceAll('_', ' ') + '\n')
          }
        }
      } else if (event.event_type === 'step.delta') {
        const cur = openSteps.get(event.index)
        const d = event.delta || {}
        if (d.type === 'thought_summary') {
          if (cur && cur.type === 'thought' && d.content) cur.summary.push(d.content)
          if (d.content?.type === 'text' && d.content.text) onThinking?.(d.content.text)
        } else if (d.type === 'thought_signature') {
          if (cur && cur.type === 'thought' && typeof d.signature === 'string') cur.signature = d.signature
        } else if (d.type === 'text') {
          if (cur && cur.type === 'model_output') cur._text += d.text || ''
          if (d.text) onTextChunk?.(d.text)
        } else if (d.type === 'arguments_delta') {
          if (cur && cur.type === 'function_call') {
            cur._argJson += d.arguments || ''
            if (typeof d.arguments === 'string' && d.arguments) {
              onTool?.({ phase: 'delta', id: String(cur.id || `gcall_${event.index}`), name: String(cur.name || ''), delta: d.arguments })
            }
          }
        }
      } else if (event.event_type === 'step.stop') {
        const cur = openSteps.get(event.index)
        openSteps.delete(event.index)
        if (!cur) continue
        if (cur.type === 'thought') {
          const out = { ...cur }
          if (!cur.signature) delete out.signature
          if (cur.summary.length === 0) delete out.summary
          completedSteps.push(out)
        } else if (cur.type === 'model_output') {
          const { _text, _other, ...rest } = cur
          const content = [..._other]
          if (_text) content.unshift({ type: 'text', text: _text })
          if (content.length > 0) completedSteps.push({ ...rest, content })
        } else if (cur.type === 'function_call') {
          const { _argJson, ...rest } = cur
          let args = cur.arguments || {}
          if (_argJson.trim()) {
            try { args = JSON.parse(_argJson) } catch { continue }
          }
          onTool?.({ phase: 'done', id: String(cur.id || `gcall_${event.index}`), name: String(cur.name || ''), arguments: args })
          completedSteps.push({ ...rest, id: String(cur.id || ''), name: String(cur.name || ''), arguments: args })
        } else {
          completedSteps.push(cur)
        }
      }
    }
  } catch (error) {
    if (error?.refused) throw error
    const partialTurn = summarizeSteps(completedSteps, true)
    for (let cause = error; cause; cause = cause.cause) {
      if (['ECONNRESET', 'UND_ERR_SOCKET'].includes(cause.code)) {
        throw Object.assign(Error('The provider connection dropped.'), { retryable: true, turn: partialTurn })
      }
    }
    if (completedSteps.length > 0) error.turn = partialTurn
    throw error
  }
  if (!status || status === 'incomplete') {
    throw Object.assign(Error('Gemini left the reply incomplete.'), { retryable: true, turn: summarizeSteps(completedSteps, true, usage) })
  }
  if (status !== 'completed' && status !== 'requires_action') {
    const emsg = String(interactionError?.message || '')
    const isPolicy = /safety|prohibited_content|blocklist|recitation|policy|blocked/i.test(`${status} ${interactionError?.code || ''} ${emsg}`)
    if (isPolicy) throw Object.assign(Error(emsg || `Gemini refused the request (${status}).`), { refused: true, policy_refusal: true })
    throw Error(emsg || 'Gemini stopped before finishing.')
  }
  return summarizeSteps(finalSteps || completedSteps, false, usage)
}

export function problem(error) {
  if (error.code === 'ERR_MODULE_NOT_FOUND') return 'Run npm install inside tools/bridge first.'
  if (error.status === 401 || error.status === 403 || (error.status === 400 && /API key/i.test(error.message))) return keyHelp
  return error.message
}
