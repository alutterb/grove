// Claude through Anthropic's official SDK. A client without explicit credentials
// finds the user's own `ant auth login` sign-in or ANTHROPIC_API_KEY, so no
// credential passes through Grove. Usage bills the user's Claude Console
// organization. The SDK is imported only when a Claude route is used.

async function client(signal) {
  const { default: Anthropic } = await import('@anthropic-ai/sdk')
  const { hostedFetch } = await import('./hosted.mjs')
  return new Anthropic({
    streamIdleTimeout: null,
    fetch: (url, init) => hostedFetch(url, { ...init, signal })
  })
}

// The Models API reports the effort levels and image input support each model
// accepts. Anthropic's effort docs give the default: medium on Opus 5.5 and
// Haiku 5.5, high on every other model.
// https://platform.claude.com/docs/en/build-with-claude/effort
// https://platform.claude.com/docs/en/api/models
export async function models() {
  const rows = []
  for await (const model of (await client()).models.list()) {
    const levels = model.capabilities?.effort
    const efforts = ['low', 'medium', 'high', 'xhigh', 'max'].filter(level => levels?.supported && levels[level]?.supported)
    const effort = ['claude-opus-5-5', 'claude-haiku-5-5'].includes(model.id) ? 'medium' : 'high'
    const vision = model.capabilities?.image_input?.supported !== false
    rows.push({ id: model.id, efforts, effort, vision })
  }
  return rows
}

// Streams summarized thinking and reply text as they arrive. Returns the reply text.
// effort is the level picked in AI setup, sent as output_config.effort.
// images follow Anthropic's Vision guide (images before text):
// https://platform.claude.com/docs/en/build-with-claude/vision
export async function plan(model, prompt, signal, system, onTextChunk, onThinking, effort, images = []) {
  const api = await client(signal)
  // Messages requires max_tokens, which varies with the selected model.
  // Read the body directly so the SDK's non-streaming deadline cannot end a build.
  const info = await api.models.retrieve(model, {}, { signal }).asResponse()
  const { max_tokens } = await info.json()
  let content = prompt
  if (Array.isArray(images) && images.length > 0) {
    content = []
    for (const img of images) {
      if (img.label) content.push({ type: 'text', text: img.label })
      content.push({
        type: 'image',
        source: { type: 'base64', media_type: img.mime_type, data: img.data }
      })
    }
    content.push({ type: 'text', text: prompt })
  }
  const request = {
    model,
    max_tokens,
    system,
    thinking: { type: 'adaptive', display: 'summarized' },
    messages: [{ role: 'user', content }]
  }
  if (effort) request.output_config = { effort }
  const stream = api.messages.stream(request, { signal })
  if (onThinking) {
    stream.on('thinking', delta => onThinking(delta))
    stream.on('streamEvent', event => {
      if (event.type !== 'content_block_start') return
      const block = event.content_block
      if (block.type === 'server_tool_use' || block.type === 'tool_use')
        onThinking('\nTool · ' + block.name.replaceAll('_', ' ') + '\n')
    })
  }
  if (onTextChunk) stream.on('text', delta => onTextChunk(delta))
  const message = await stream.finalMessage().catch(error => {
    // The SDK reports a stream that ends before message_stop only by message.
    if (!/^(stream|request) ended without/.test(error.message)) throw error
    throw Object.assign(Error('Claude left the reply incomplete.'), {partial:''})
  })
  if (message.stop_reason === 'refusal') throw Object.assign(Error('Claude declined this request. Nothing changed.'), {refused:true})
  const raw = message.content.filter(block => block.type === 'text').map(block => block.text).join('')
  if (message.stop_reason === 'max_tokens') throw Object.assign(Error('Claude reached its output limit.'), {partial:raw})
  return raw
}

function claudeMessages(turns) {
  const messages = []
  let prevWasClaude = false
  for (const turn of turns) {
    if (!turn || typeof turn !== 'object') continue
    if (turn.role === 'user') {
      const text = String(turn.text || '')
      const images = Array.isArray(turn.images) ? turn.images : []
      if (images.length > 0) {
        const content = []
        for (const img of images) {
          if (img.label) content.push({ type: 'text', text: img.label })
          content.push({ type: 'image', source: { type: 'base64', media_type: img.mime_type, data: img.data } })
        }
        if (text) content.push({ type: 'text', text })
        messages.push({ role: 'user', content })
      } else if (text) {
        messages.push({ role: 'user', content: text })
      }
      prevWasClaude = false
    } else if (turn.role === 'assistant') {
      if (turn.provider === 'claude' && Array.isArray(turn.raw_items) && turn.raw_items.length > 0) {
        messages.push({ role: 'assistant', content: turn.raw_items })
        prevWasClaude = true
      } else {
        const text = String(turn.text || '').trim()
        if (text) messages.push({ role: 'assistant', content: text })
        prevWasClaude = false
      }
    } else if (turn.role === 'tool_results') {
      const results = Array.isArray(turn.results) ? turn.results : []
      if (!results.length) continue
      if (prevWasClaude) {
        const content = results.map(r => {
          const imgs = Array.isArray(r.images) ? r.images : []
          const body = imgs.length > 0
            ? [
                ...(r.output ? [{ type: 'text', text: String(r.output) }] : []),
                ...imgs.flatMap(img => [
                  ...(img.label ? [{ type: 'text', text: img.label }] : []),
                  { type: 'image', source: { type: 'base64', media_type: img.mime_type, data: img.data } }
                ])
              ]
            : String(r.output || '')
          const block = { type: 'tool_result', tool_use_id: String(r.call_id || ''), content: body }
          if (r.is_error) block.is_error = true
          return block
        })
        messages.push({ role: 'user', content })
      } else {
        const lines = results.map(r => `[${r.name || 'tool'}] ${r.output || ''}`).join('\n')
        messages.push({ role: 'user', content: lines })
      }
      prevWasClaude = false
    }
  }
  return messages
}

function summarizeBlocks(blocks, incomplete = false) {
  const messages = []
  const tool_calls = []
  for (const b of blocks) {
    if (!b || typeof b !== 'object') continue
    if (b.type === 'text' && typeof b.text === 'string' && b.text.trim()) {
      messages.push(b.text.trim())
    } else if (b.type === 'tool_use') {
      tool_calls.push({ id: String(b.id || ''), name: String(b.name || ''), arguments: b.input && typeof b.input === 'object' ? b.input : {} })
    }
  }
  return { provider: 'claude', raw_items: blocks, messages, tool_calls, incomplete }
}

// Native multi-turn tool-calling turn with adaptive thinking.
// Echoes prior Claude thinking/redacted_thinking blocks (with signatures) unchanged
// and preserves every finished block if the connection cuts mid-reply.
export async function chat(model, turns, tools, signal, system, onTextChunk, onThinking, effort) {
  const api = await client(signal)
  const info = await api.models.retrieve(model, {}, { signal }).asResponse()
  const { max_tokens } = await info.json()
  const request = {
    model,
    max_tokens,
    system,
    thinking: { type: 'adaptive', display: 'summarized' },
    messages: claudeMessages(turns)
  }
  if (Array.isArray(tools) && tools.length > 0) {
    request.tools = tools.map(t => ({ name: t.name, description: t.description || '', input_schema: t.parameters || { type: 'object', properties: {} } }))
  }
  if (effort) request.output_config = { effort }
  const openBlocks = new Map()
  const completedBlocks = []
  const stream = api.messages.stream(request, { signal })
  stream.on('streamEvent', event => {
    if (event.type === 'content_block_start') {
      const b = event.content_block
      if (b.type === 'thinking') openBlocks.set(event.index, { type: 'thinking', thinking: b.thinking || '', signature: b.signature || '' })
      else if (b.type === 'redacted_thinking') openBlocks.set(event.index, { type: 'redacted_thinking', data: b.data || '' })
      else if (b.type === 'text') openBlocks.set(event.index, { type: 'text', text: b.text || '' })
      else if (b.type === 'tool_use') {
        openBlocks.set(event.index, { type: 'tool_use', id: b.id || '', name: b.name || '', _json: '', input: b.input && typeof b.input === 'object' ? b.input : {} })
        onThinking?.('\nTool · ' + String(b.name || '').replaceAll('_', ' ') + '\n')
      } else if (b.type === 'server_tool_use') {
        onThinking?.('\nTool · ' + String(b.name || '').replaceAll('_', ' ') + '\n')
      }
    } else if (event.type === 'content_block_delta') {
      const cur = openBlocks.get(event.index)
      const d = event.delta
      if (d.type === 'thinking_delta') {
        if (cur && cur.type === 'thinking') cur.thinking += d.thinking || ''
        if (d.thinking) onThinking?.(d.thinking)
      } else if (d.type === 'signature_delta') {
        if (cur && cur.type === 'thinking') cur.signature += d.signature || ''
      } else if (d.type === 'text_delta') {
        if (cur && cur.type === 'text') cur.text += d.text || ''
        if (d.text) onTextChunk?.(d.text)
      } else if (d.type === 'input_json_delta') {
        if (cur && cur.type === 'tool_use') cur._json += d.partial_json || ''
      }
    } else if (event.type === 'content_block_stop') {
      const cur = openBlocks.get(event.index)
      openBlocks.delete(event.index)
      if (!cur) return
      if (cur.type === 'thinking') {
        if (cur.signature) completedBlocks.push({ type: 'thinking', thinking: cur.thinking, signature: cur.signature })
      } else if (cur.type === 'redacted_thinking') {
        if (cur.data) completedBlocks.push({ type: 'redacted_thinking', data: cur.data })
      } else if (cur.type === 'text') {
        completedBlocks.push({ type: 'text', text: cur.text })
      } else if (cur.type === 'tool_use') {
        let input = cur.input || {}
        if (cur._json.trim()) {
          try { input = JSON.parse(cur._json) } catch { return }
        }
        completedBlocks.push({ type: 'tool_use', id: cur.id, name: cur.name, input })
      }
    }
  })
  let message
  try {
    message = await stream.finalMessage()
  } catch (error) {
    const partialTurn = summarizeBlocks(completedBlocks, true)
    if (/^(stream|request) ended without/.test(error.message || '')) {
      throw Object.assign(Error('Claude left the reply incomplete.'), { retryable: true, turn: partialTurn })
    }
    for (let cause = error; cause; cause = cause.cause) {
      if (['ECONNRESET', 'UND_ERR_SOCKET'].includes(cause.code)) {
        throw Object.assign(Error('The provider connection dropped.'), { retryable: true, turn: partialTurn })
      }
    }
    if (completedBlocks.length > 0) error.turn = partialTurn
    throw error
  }
  if (message.stop_reason === 'refusal') throw Object.assign(Error('Claude declined this request. Nothing changed.'), { refused: true })
  if (message.stop_reason === 'max_tokens') {
    throw Object.assign(Error('Claude reached its output limit.'), { retryable: true, turn: summarizeBlocks(completedBlocks, true) })
  }
  return summarizeBlocks(Array.isArray(message.content) ? message.content : completedBlocks, false)
}

export function problem(error) {
  if (error.code === 'ERR_MODULE_NOT_FOUND') return 'Run npm install inside tools/bridge first.'
  if (error.name === 'CredentialsError' || error.status === 401)
    return 'Sign in to Claude: run ant auth login in a terminal, or set ANTHROPIC_API_KEY and restart the bridge.'
  if (/credit balance/i.test(error.message))
    return 'Your Claude Console organization has no API credits. Buy credits in the Console, or claim the monthly API credits in a Max, Ultra or Team plan.'
  return error.message
}
