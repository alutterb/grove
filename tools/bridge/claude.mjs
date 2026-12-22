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

// The Models API reports the effort levels each model accepts. Anthropic's effort
// docs give the default: medium on Opus 5.5 and Haiku 5.5, high on every other model.
// https://platform.claude.com/docs/en/build-with-claude/effort
export async function models() {
  const rows = []
  for await (const model of (await client()).models.list()) {
    const levels = model.capabilities?.effort
    const efforts = ['low', 'medium', 'high', 'xhigh', 'max'].filter(level => levels?.supported && levels[level]?.supported)
    const effort = ['claude-opus-5-5', 'claude-haiku-5-5'].includes(model.id) ? 'medium' : 'high'
    rows.push({ id: model.id, efforts, effort })
  }
  return rows
}

// Streams summarized thinking and reply text as they arrive. Returns the reply text.
// effort is the level picked in AI setup, sent as output_config.effort.
export async function plan(model, prompt, signal, system, onTextChunk, onThinking, effort) {
  const api = await client(signal)
  // Messages requires max_tokens, which varies with the selected model.
  // Read the body directly so the SDK's non-streaming deadline cannot end a build.
  const info = await api.models.retrieve(model, {}, { signal }).asResponse()
  const { max_tokens } = await info.json()
  const request = {
    model,
    max_tokens,
    system,
    thinking: { type: 'adaptive', display: 'summarized' },
    messages: [{ role: 'user', content: prompt }]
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

export function problem(error) {
  if (error.code === 'ERR_MODULE_NOT_FOUND') return 'Run npm install inside tools/bridge first.'
  if (error.name === 'CredentialsError' || error.status === 401)
    return 'Sign in to Claude: run ant auth login in a terminal, or set ANTHROPIC_API_KEY and restart the bridge.'
  if (/credit balance/i.test(error.message))
    return 'Your Claude Console organization has no API credits. Buy credits in the Console, or claim the monthly API credits in a Max, Ultra or Team plan.'
  return error.message
}
