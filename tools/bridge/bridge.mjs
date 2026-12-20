// Standalone Grove model adapter. Only explicitly supplied local files can run.
import { createServer } from 'node:http'
import { pathToFileURL } from 'node:url'
import { parseArgs } from 'node:util'
import { loadGGUFs } from './gguf.mjs'

const maxBytes = 256 * 1024
function serve(models) {
  const registry = new Map(models.map(model => [model.name, model]))
  if (!registry.size || registry.size !== models.length) throw Error('Supply unique GGUF filenames.')
  return createServer({ requestTimeout: 10000, headersTimeout: 6000 }, async (req, res) => {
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
    if (req.method === 'GET' && req.url === '/api/models')
      return send(200,{models:[...registry.keys()]})
    if (req.method !== 'POST' || req.url !== '/api/plan') return fail(404, 'Unknown request.')
    if (!/^application\/json(?:\s*;|$)/i.test(req.headers['content-type'] || ''))
      return fail(415, 'Send JSON.')
    let data
    try {
      const chunks = []
      let n = 0
      for await (const chunk of req.iterator({destroyOnReturn:false})) {
        n += chunk.length
        if (n > maxBytes) return fail(413, 'Request exceeds 256 KiB.')
        chunks.push(chunk)
      }
      data = JSON.parse(Buffer.concat(chunks).toString('utf8'))
    } catch { return fail(400, 'Invalid JSON.') }
    const {model, prompt, system} = data || {}
    if (!registry.has(model)) return fail(400, 'Unknown model. Use the filename of a loaded GGUF.')
    if (typeof prompt !== 'string' || !prompt.trim() || typeof system !== 'string' ||
        !system.trim() || system.length > 8000)
      return fail(400, 'Check your model prompt and instructions.')
    const abort = new AbortController()
    res.once('close', () => abort.abort())
    const signal = AbortSignal.any([abort.signal, AbortSignal.timeout(175000)])
    // Keep normal JSON errors until the first token. Once streaming, end
    // with exactly one raw result or error record, even if generation fails.
    const onTextChunk = data.stream === true ? delta => {
      if (!delta || signal.aborted || res.destroyed || res.writableEnded) return
      if (!res.headersSent) start(200, 'application/x-ndjson')
      res.write(JSON.stringify({delta}) + '\n')
    } : undefined
    try {
      const raw = await registry.get(model).plan(prompt, signal, system, onTextChunk)
      send(200, {raw})
    } catch (e) {
      const context = e.message?.includes('local context')
      fail(422, context ? 'Prompt exceeds 6,000 tokens. Select a single object or shorten the request.' :
        'Model failed or busy. Retry with a shorter request.')
    }
  })
}
export {serve}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  let models
  try {
    const args = parseArgs({ options:{gguf:{type:'string',multiple:true}} }).values
    if (!args.gguf?.length || args.gguf.some(f => !/\.gguf$/i.test(f)))
      throw Error('Usage: node bridge.mjs --gguf /path/one.gguf [--gguf /path/two.gguf]')
    models = await loadGGUFs(args.gguf)
    const server = serve(models)
    server.on('error', async e => {
      console.error(e.code === 'EADDRINUSE' ? 'Port 4389 is occupied. Stop the other Grove server first.' : e.message)
      await Promise.allSettled(models.map(m => m.dispose()))
      process.exitCode = 1
    })
    server.listen(4389, '127.0.0.1', () => console.log('Grove GGUF ready at 127.0.0.1:4389',models.map(m=>m.name)))
  } catch (e) {
    console.error(e.code === 'ERR_MODULE_NOT_FOUND' ? 'Run npm install inside tools/bridge first.' : e.message)
    process.exitCode = 1
  }
}
