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

export function problem(error) {
  if (error.code === 'ERR_MODULE_NOT_FOUND') return 'Run npm install inside tools/bridge first.'
  if (error.status === 401 || error.status === 403 || (error.status === 400 && /API key/i.test(error.message))) return keyHelp
  return error.message
}
