// Gemini through Google's official SDK and the Interactions API. The SDK reads
// GEMINI_API_KEY (or GOOGLE_API_KEY) from the bridge's environment, so the key
// never passes through Grove. The SDK is imported only when a Gemini route is used.

const keyHelp = 'Set GEMINI_API_KEY to a key from Google AI Studio, then restart the bridge.'

async function client() {
  // Without a key the SDK tries Google Cloud credentials instead, slowly and with a confusing error.
  if (!process.env.GEMINI_API_KEY && !process.env.GOOGLE_API_KEY) throw Error(keyHelp)
  const { GoogleGenAI } = await import('@google/genai')
  return new GoogleGenAI({})
}

export async function models() {
  const names = []
  for await (const model of await (await client()).models.list()) {
    if (model.supportedActions?.includes('generateContent')) names.push(model.name.replace(/^models\//, ''))
  }
  return names
}

// Streams thought summaries and reply text as they arrive. Returns the reply text.
// store: false keeps the request out of Google's stored interaction history.
export async function plan(model, prompt, signal, system, onTextChunk, onThinking) {
  const stream = await (await client()).interactions.create({
    model,
    input: prompt,
    system_instruction: system,
    generation_config: { thinking_summaries: 'auto' },
    store: false,
    stream: true
  }, { signal })
  let raw = ''
  let status = ''
  for await (const event of stream) {
    if (event.event_type === 'error') throw Error(event.error?.message || 'Gemini request failed.')
    // The SDK continues long replies itself. Only the last completed event has the final status.
    if (event.event_type === 'interaction.completed') status = event.interaction.status
    if (event.event_type !== 'step.delta') continue
    if (event.delta.type === 'thought_summary' && event.delta.content?.type === 'text') onThinking?.(event.delta.content.text)
    if (event.delta.type === 'text') {
      raw += event.delta.text
      onTextChunk?.(event.delta.text)
    }
  }
  if (status === 'incomplete') throw Error('Gemini reached its output limit. Split this change.')
  if (status !== 'completed') throw Error('Gemini stopped before finishing. Nothing changed.')
  return raw
}

export function problem(error) {
  if (error.code === 'ERR_MODULE_NOT_FOUND') return 'Run npm install inside tools/bridge first.'
  if (error.status === 401 || error.status === 403 || (error.status === 400 && /API key/i.test(error.message))) return keyHelp
  return error.message
}
