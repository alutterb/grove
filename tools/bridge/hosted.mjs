// Node fetch closes a quiet stream after five minutes. Supply the dispatcher
// here because the Gemini SDK clones the Request before calling fetch.
import { Agent } from 'undici'

const dispatcher = new Agent({ connectTimeout: 0, headersTimeout: 0, bodyTimeout: 0 })

export function hostedFetch(input, init) {
  return fetch(input, { ...init, dispatcher, redirect: 'error' })
}
