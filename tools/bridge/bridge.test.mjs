import test from 'node:test'
import assert from 'node:assert/strict'
import { once } from 'node:events'
import { createServer } from 'node:http'
import { serve } from './bridge.mjs'
import { loadGGUFs } from './gguf.mjs'
import * as venice from './venice.mjs'

test('loopback bridge rejects browser and unknown requests, allows large prompts, passes real context errors, and keeps system separate', async t => {
  let calls = []
  const bridge = serve([{name:'demo.gguf',plan:async(prompt,signal,system)=>{
    if (prompt === 'too-big') throw Object.assign(Error('Prompt (9000 tokens) exceeds the model context size (8192 tokens).'), {context:true})
    calls.push({prompt,system})
    return '{"texture":"wood"}'
  }}])
  bridge.listen(0,'127.0.0.1')
  await once(bridge,'listening')
  t.after(()=>{ bridge.close();bridge.closeAllConnections() })
  const base = 'http://127.0.0.1:' + bridge.address().port
  const headers={'x-grove-client':'editor','content-type':'application/json'}
  const post = (options,extra={})=>fetch(base+'/api/plan',{method:'POST',headers:{...headers,...extra},body:JSON.stringify({model:'demo.gguf',prompt:'Use wood.',system:'Materials',...options})})
  assert.deepEqual(await (await fetch(base+'/api/models',{headers})).json(),{models:['demo.gguf']})
  assert.equal((await fetch(base+'/api/claude/models',{headers})).status,404)
  assert.equal((await post({},{origin:'https://example.com'})).status,403)
  assert.equal((await post({},{'x-grove-client':''})).status,403)
  assert.equal((await post({model:'other.gguf'})).status,400)
  const bigPrompt = 'x'.repeat(300000)
  assert.deepEqual(await (await post({prompt:bigPrompt})).json(),{raw:'{"texture":"wood"}'})
  const tooBig = await post({prompt:'too-big'})
  assert.equal(tooBig.status,422)
  assert.deepEqual(await tooBig.json(),{error:'Prompt (9000 tokens) exceeds the model context size (8192 tokens).'})
  assert.equal((await post({system:'x'.repeat(8001)})).status,400)
  assert.deepEqual(await (await post({})).json(),{raw:'{"texture":"wood"}'})
  assert.deepEqual(calls,[{prompt:bigPrompt,system:'Materials'},{prompt:'Use wood.',system:'Materials'}])
})
test('duplicate names are rejected before model allocation', async ()=>{
  await assert.rejects(loadGGUFs(['a/foo.gguf','b/foo.gguf'],()=>{throw Error('must not load')}),/unique basename/)
})

test('streamed plans deliver text before completion and preserve the final result', {timeout:5000}, async t => {
  let resume
  const gate = new Promise(resolve => { resume = resolve })
  const raw = '{"text":"Café"}'
  const bridge = serve([{name:'demo.gguf', async plan(prompt,signal,system,onTextChunk) {
    if (onTextChunk) {
      onTextChunk('{"text":"')
      await gate
      if (prompt === 'fail') throw Error('internal detail')
      onTextChunk('Café"}')
    }
    return raw
  }}])
  bridge.listen(0,'127.0.0.1')
  await once(bridge,'listening')
  t.after(()=>{ resume(); bridge.close(); bridge.closeAllConnections() })
  const post = (stream,prompt='Write a sign.') => fetch('http://127.0.0.1:'+bridge.address().port+'/api/plan',{
    method:'POST',headers:{'x-grove-client':'editor','content-type':'application/json'},
    body:JSON.stringify({model:'demo.gguf',system:'Writing',prompt,stream})
  })
  const expected = await (await post(false)).json()
  const reply = await post(true)
  assert.match(reply.headers.get('content-type'),/^application\/x-ndjson/)
  const reader = reply.body.pipeThrough(new TextDecoderStream()).getReader()
  let text = ''
  while (!text.includes('\n')) {
    const part = await reader.read()
    assert.equal(part.done,false)
    text += part.value
  }
  assert.deepEqual(JSON.parse(text),{delta:'{"text":"'})
  resume()
  for (;;) {
    const part = await reader.read()
    if (part.done) break
    text += part.value
  }
  const rows = text.trim().split('\n').map(JSON.parse)
  assert.deepEqual(rows,[{delta:'{"text":"'}, {delta:'Café"}'}, expected])
  const failed = await (await post(true,'fail')).text()
  const error = failed.trim().split('\n').map(JSON.parse)
  assert.equal(error.length,2)
  assert.match(error[1].error,/Model failed/)
  assert.doesNotMatch(failed,/internal detail/)
})

test('hosted providers stream thinking and reply rows and report their own errors', {timeout:5000}, async t => {
  const calls = []
  const claude = {
    async models() { return ['claude-opus-5-5'] },
    async plan(model, prompt, signal, system, onTextChunk, onThinking, effort, images) {
      calls.push({model, prompt, system, effort, images})
      if (prompt === 'fail') throw Error('not signed in')
      onThinking?.('Check the sign.')
      onTextChunk?.('{"text":')
      if (prompt === 'late') throw Object.assign(Error('connection dropped'), {code:'ECONNRESET'})
      onTextChunk?.('"Open"}')
      return '{"text":"Open"}'
    },
    problem: e => 'Claude: ' + e.message
  }
  const gemini = { async models() { throw Error('no key') }, problem: e => 'Gemini: ' + e.message }
  const bridge = serve([], {claude, gemini})
  bridge.listen(0,'127.0.0.1')
  await once(bridge,'listening')
  t.after(()=>{ bridge.close(); bridge.closeAllConnections() })
  const base = 'http://127.0.0.1:' + bridge.address().port
  const headers = {'x-grove-client':'editor','content-type':'application/json'}
  const post = (route, options) => fetch(base+route,{method:'POST',headers,
    body:JSON.stringify({model:'claude-opus-5-5',prompt:'Write a sign.',system:'Writing',...options})})
  const rows = async reply => (await reply.text()).trim().split('\n').map(JSON.parse)
  assert.deepEqual(await (await fetch(base+'/api/models',{headers})).json(),{models:[]})
  assert.deepEqual(await (await fetch(base+'/api/claude/models',{headers})).json(),{models:['claude-opus-5-5']})
  const noKey = await fetch(base+'/api/gemini/models',{headers})
  assert.equal(noKey.status,502)
  assert.deepEqual(await noKey.json(),{error:'Gemini: no key'})
  assert.equal((await post('/api/other/plan',{})).status,404)
  assert.equal((await post('/api/claude/plan',{model:' '})).status,400)
  assert.deepEqual(await (await post('/api/claude/plan',{})).json(),{raw:'{"text":"Open"}'})
  const streamed = await post('/api/claude/plan',{stream:true})
  assert.match(streamed.headers.get('content-type'),/^application\/x-ndjson/)
  assert.deepEqual(await rows(streamed),
    [{thinking:'Check the sign.'}, {delta:'{"text":'}, {delta:'"Open"}'}, {raw:'{"text":"Open"}'}])
  const failed = await post('/api/claude/plan',{prompt:'fail',stream:true})
  assert.equal(failed.status,502)
  assert.deepEqual(await failed.json(),{error:'Claude: not signed in'})
  assert.deepEqual(await rows(await post('/api/claude/plan',{prompt:'late',stream:true})),
    [{thinking:'Check the sign.'}, {delta:'{"text":'}, {error:'The provider connection dropped.',partial:'',retryable:true}])
  assert.deepEqual(calls[0],{model:'claude-opus-5-5',prompt:'Write a sign.',system:'Writing',effort:undefined,images:[]})
  await post('/api/claude/plan',{effort:'high'})
  assert.equal(calls.at(-1).effort,'high')
  const sampleImage = [{data:'AQID', mime_type:'image/jpeg', label:'Picture 1'}]
  assert.equal((await post('/api/claude/plan',{images:sampleImage})).status,200)
  assert.deepEqual(calls.at(-1).images,sampleImage)
  assert.equal((await post('/api/claude/plan',{images:'bad'})).status,400)
  assert.equal((await post('/api/claude/plan',{images:[{data:'not base64!', mime_type:'image/jpeg'}]})).status,400)
  assert.equal((await post('/api/claude/plan',{images:[{data:'AQID', mime_type:'image/svg+xml'}]})).status,400)
  const gguf = serve([{name:'demo.gguf', plan:async()=>'{}'}])
  gguf.listen(0,'127.0.0.1')
  await once(gguf,'listening')
  t.after(()=>{ gguf.close(); gguf.closeAllConnections() })
  const ggufImg = await fetch('http://127.0.0.1:'+gguf.address().port+'/api/plan',{
    method:'POST',headers,body:JSON.stringify({model:'demo.gguf',prompt:'Look.',system:'Writing',images:sampleImage})
  })
  assert.equal(ggufImg.status,400)
  assert.match((await ggufImg.json()).error,/GGUF models do not accept images/)
  const prompt = 'x'.repeat(300000)
  const system = 'y'.repeat(9000)
  assert.equal((await post('/api/claude/plan',{prompt,system})).status,200)
  assert.equal(calls.at(-1).prompt,prompt)
  assert.equal(calls.at(-1).system,system)
})

test('hosted bridge marks only transient errors as retryable', {timeout:5000}, async t => {
  const geminiQuota = '429 You exceeded your current quota, please check your plan and billing details. ' +
    '* Quota exceeded for metric: generativelanguage.googleapis.com/generate_content_free_tier_requests, '
  const quotaBody = quotaId => ({code:429, status:'RESOURCE_EXHAUSTED', details:[
    {'@type':'type.googleapis.com/google.rpc.QuotaFailure', violations:[{quotaId}]},
    {'@type':'type.googleapis.com/google.rpc.RetryInfo', retryDelay:'28s'}]})
  const cases = [
    ['rate-limit', Object.assign(Error('Rate limited'), {status:429}), true],
    ['daily-quota', Object.assign(Error('GenerateRequestsPerDay exceeded'), {status:429}), false],
    ['gemini-per-minute', Object.assign(Error(geminiQuota + 'limit: 5, model: gemini-helium\nPlease retry in 28.6s.'),
      {status:429, error:quotaBody('GenerateRequestsPerMinutePerProjectPerModel-FreeTier')}), true],
    ['gemini-per-day', Object.assign(Error(geminiQuota + 'limit: 50, model: gemini-helium\nPlease retry in 28.6s.'),
      {status:429, error:quotaBody('GenerateRequestsPerDayPerProjectPerModel-FreeTier')}), false],
    ['gemini-no-quota', Object.assign(Error(geminiQuota + 'limit: 0, model: gemini-helium'), {status:429}), false],
    ['insufficient-quota', Object.assign(Error('No quota'), {status:429, error:{error:{type:'insufficient_quota'}}}), false],
    ['stream-overloaded', Object.assign(Error('Busy'), {type:'overloaded_error'}), true],
    ['stream-api-error', Object.assign(Error('Unknown'), {type:'api_error'}), true],
    ['stream-rate-limit', Object.assign(Error('Slow down'), {type:'rate_limit_error'}), true],
    ['stream-code', Object.assign(Error('Late'), {code:'gateway_timeout'}), true],
    ['stream-invalid', Object.assign(Error('Bad input'), {type:'invalid_request_error'}), false],
    ['usage-limit', Object.assign(Error('Usage limit reached'), {status:429}), false],
    ['server-503', Object.assign(Error('Service unavailable'), {status:503}), true],
    ['server-529', Object.assign(Error('Overloaded'), {status:529}), true],
    ['timeout', Object.assign(Error('Request timed out'), {code:'ETIMEDOUT'}), true],
    ['auth-401', Object.assign(Error('Unauthorized'), {status:401}), false],
    ['credits-400', Object.assign(Error('Your credit balance is too low'), {status:400}), false],
    ['refusal', Object.assign(Error('Claude declined this request. Nothing changed.'), {refused:true}), false],
  ]
  const claude = {
    async plan(_model, prompt) {
      const entry = cases.find(([k]) => k === prompt)
      throw entry[1]
    },
    problem: e => e.message
  }
  const bridge = serve([], {claude})
  bridge.listen(0, '127.0.0.1')
  await once(bridge, 'listening')
  t.after(() => { bridge.close(); bridge.closeAllConnections() })
  const base = 'http://127.0.0.1:' + bridge.address().port
  const headers = {'x-grove-client':'editor', 'content-type':'application/json'}
  for (const [kind, err, retryable] of cases) {
    const res = await fetch(base + '/api/claude/plan', {
      method:'POST', headers, body:JSON.stringify({model:'claude-opus-5-5', prompt:kind, system:'Writing'})
    })
    assert.equal(res.status, 502)
    const body = await res.json()
    assert.equal(body.error, err.message, kind)
    assert.equal(Boolean(body.retryable), retryable, kind)
    assert.equal(Boolean(body.refused), kind === 'refusal', kind)
  }
})

test('hosted bridge serves concurrent plans in parallel and finishes out of order', {timeout:5000}, async t => {
  const gates = {a: Promise.withResolvers(), b: Promise.withResolvers(), c: Promise.withResolvers()}
  let active = 0
  let peak = 0
  const finished = []
  const claude = {
    async plan(_model, prompt) {
      active++
      peak = Math.max(peak, active)
      try {
        await gates[prompt].promise
        finished.push(prompt)
        return JSON.stringify({done: prompt})
      } finally {
        active--
      }
    }
  }
  const server = serve([], {claude})
  server.listen(0, '127.0.0.1')
  await once(server, 'listening')
  t.after(() => { server.close(); server.closeAllConnections() })
  const base = 'http://127.0.0.1:' + server.address().port
  const headers = {'x-grove-client':'editor', 'content-type':'application/json'}
  const send = prompt => fetch(base + '/api/claude/plan', {
    method:'POST', headers, body:JSON.stringify({model:'claude-opus-5-5', prompt, system:'Writing'})
  }).then(r => r.json())
  const pa = send('a')
  const pb = send('b')
  const pc = send('c')
  while (active < 3) await new Promise(r => setTimeout(r, 5))
  assert.equal(peak, 3)
  gates.c.resolve()
  gates.a.resolve()
  gates.b.resolve()
  const [ra, rb, rc] = await Promise.all([pa, pb, pc])
  assert.deepEqual(ra, {raw: '{"done":"a"}'})
  assert.deepEqual(rb, {raw: '{"done":"b"}'})
  assert.deepEqual(rc, {raw: '{"done":"c"}'})
  assert.deepEqual(finished, ['c', 'a', 'b'])
})

test('closing the editor request cancels a silent hosted plan', {timeout:5000}, async t => {
  const started = Promise.withResolvers()
  const stopped = Promise.withResolvers()
  const claude = {
    async plan(model, prompt, signal) {
      started.resolve()
      await once(signal, 'abort')
      stopped.resolve()
    }
  }
  const server = serve([], {claude})
  server.listen(0,'127.0.0.1')
  await once(server,'listening')
  t.after(() => { server.close(); server.closeAllConnections() })
  const controller = new AbortController()
  const request = fetch('http://127.0.0.1:'+server.address().port+'/api/claude/plan', {
    method:'POST', signal:controller.signal,
    headers:{'x-grove-client':'editor','content-type':'application/json'},
    body:JSON.stringify({model:'test',system:'Write',prompt:'Build the island.'})
  })
  await started.promise
  controller.abort()
  await assert.rejects(request,{name:'AbortError'})
  await stopped.promise
})

test('hosted bridge streams native tool turns and preserves finished turn on cut', {timeout:5000}, async t => {
  const seen = []
  const claude = {
    async chat(model, turns, tools, _signal, system, onText, onThinking, effort) {
      seen.push({ model, turns, tools, system, effort })
      onThinking?.('Planning tool call')
      onText?.('Working on it.')
      if (turns[0].text === 'cut') {
        const partial = { provider: 'claude', raw_items: [{ type: 'thinking', thinking: 'ok', signature: 'sig_cut' }], messages: ['Working on it.'], tool_calls: [], incomplete: true }
        throw Object.assign(Error('Claude left the reply incomplete.'), { retryable: true, turn: partial })
      }
      return {
        provider: 'claude',
        raw_items: [
          { type: 'thinking', thinking: 'ok', signature: 'sig_1' },
          { type: 'tool_use', id: 'tu_1', name: 'run', input: { argv: ['echo', 'hi'] } }
        ],
        messages: ['Working on it.'],
        tool_calls: [{ id: 'tu_1', name: 'run', arguments: { argv: ['echo', 'hi'] } }],
        incomplete: false
      }
    },
    problem: e => e.message
  }
  const server = serve([], { claude })
  server.listen(0, '127.0.0.1')
  await once(server, 'listening')
  t.after(() => { server.close(); server.closeAllConnections() })
  const base = 'http://127.0.0.1:' + server.address().port
  const headers = { 'x-grove-client': 'editor', 'content-type': 'application/json' }
  const tools = [{ name: 'run', description: 'Run command', parameters: { type: 'object', properties: {} } }]
  const okRes = await fetch(base + '/api/claude/plan', {
    method: 'POST', headers,
    body: JSON.stringify({ model: 'claude-opus-5-6', system: 'Build.', turns: [{ role: 'user', text: 'go' }], tools, effort: 'high', stream: true })
  })
  assert.equal(okRes.status, 200)
  const okRows = (await okRes.text()).trim().split('\n').map(l => JSON.parse(l))
  assert.deepEqual(okRows[0], { thinking: 'Planning tool call' })
  assert.deepEqual(okRows[1], { delta: 'Working on it.' })
  assert.equal(okRows[2].turn.raw_items[0].signature, 'sig_1')
  assert.equal(okRows[2].turn.tool_calls[0].id, 'tu_1')
  assert.equal(seen[0].effort, 'high')
  const cutRes = await fetch(base + '/api/claude/plan', {
    method: 'POST', headers,
    body: JSON.stringify({ model: 'claude-opus-5-6', system: 'Build.', turns: [{ role: 'user', text: 'cut' }], tools, stream: true })
  })
  assert.equal(cutRes.status, 200)
  const cutRows = (await cutRes.text()).trim().split('\n').map(l => JSON.parse(l))
  assert.equal(cutRows.at(-1).retryable, true)
  assert.equal(cutRows.at(-1).turn.raw_items[0].signature, 'sig_cut')
})

test('hosted bridge serves /compact and tags http_status + context_too_long on 400 errors', {timeout:5000}, async t => {
  const claude = {
    async compact(model, turns) {
      return { provider: 'claude', raw_items: [{ type: 'compaction', content: 'S', signature: 'sig_b' }], summary: 'S', count: turns.length, model }
    },
    async chat() {
      throw Object.assign(Error('prompt is too long: 210000 tokens > 200000 maximum'), { status: 400 })
    },
    problem: e => e.message
  }
  const gemini = {
    async chat() { throw Object.assign(Error('Invalid image payload'), { status: 400 }) },
    problem: e => e.message
  }
  const server = serve([], { claude, gemini })
  server.listen(0, '127.0.0.1')
  await once(server, 'listening')
  t.after(() => { server.close(); server.closeAllConnections() })
  const base = 'http://127.0.0.1:' + server.address().port
  const headers = { 'x-grove-client': 'editor', 'content-type': 'application/json' }
  const cOk = await fetch(base + '/api/claude/compact', {
    method: 'POST', headers, body: JSON.stringify({ model: 'claude-opus-5-6', system: 'Sys', turns: [{ role: 'user', text: 'Hi' }] })
  })
  assert.equal(cOk.status, 200)
  const cJson = await cOk.json()
  assert.equal(cJson.ok, true)
  assert.equal(cJson.raw_items[0].signature, 'sig_b')
  const gUnsup = await fetch(base + '/api/gemini/compact', {
    method: 'POST', headers, body: JSON.stringify({ model: 'gemini-helium', system: 'Sys', turns: [{ role: 'user', text: 'Hi' }] })
  })
  assert.equal(gUnsup.status, 404)
  assert.equal((await gUnsup.json()).unsupported, true)
  const tooLong = await fetch(base + '/api/claude/plan', {
    method: 'POST', headers, body: JSON.stringify({ model: 'claude-opus-5-6', system: 'Sys', turns: [{ role: 'user', text: 'Hi' }], tools: [] })
  })
  const tlJson = await tooLong.json()
  assert.equal(tlJson.http_status, 400)
  assert.equal(tlJson.context_too_long, true)
  const bad400 = await fetch(base + '/api/gemini/plan', {
    method: 'POST', headers, body: JSON.stringify({ model: 'gemini-helium', system: 'Sys', turns: [{ role: 'user', text: 'Hi' }], tools: [] })
  })
  const bJson = await bad400.json()
  assert.equal(bJson.http_status, 400)
  assert.equal(Boolean(bJson.context_too_long), false)

  const polClaude = {
    async chat() { throw Object.assign(Error('Output blocked by content filtering policy.'), { status: 400 }) },
    problem: () => 'reworded should not be used'
  }
  const polSrv = serve([], { claude: polClaude })
  polSrv.listen(0, '127.0.0.1')
  await once(polSrv, 'listening')
  t.after(() => { polSrv.close(); polSrv.closeAllConnections() })
  const polRes = await fetch('http://127.0.0.1:' + polSrv.address().port + '/api/claude/plan', {
    method: 'POST', headers, body: JSON.stringify({ model: 'claude-opus-5-6', system: 'Sys', turns: [{ role: 'user', text: 'Hi' }], tools: [] })
  })
  const polJson = await polRes.json()
  assert.equal(polJson.error, 'Output blocked by content filtering policy.')
  assert.equal(polJson.refused, true)
  assert.equal(polJson.policy_refusal, true)
  assert.equal(Boolean(polJson.retryable), false)
})

test('Venice provider: catalog pricing, no Venice system prompt, streaming reasoning/tools/cost, 10-image cap, cross-provider turns, and refusal/error rules', {timeout:10000}, async t => {
  const prevBase = process.env.VENICE_API_BASE
  const prevKey = process.env.VENICE_API_KEY
  const seen = []
  let rateStatus = 200
  let nextMode = 'tool'
  const mockVenice = createServer(async (req, res) => {
    if (req.method === 'GET' && req.url === '/api/v1/models?type=text') {
      res.writeHead(200, { 'Content-Type': 'application/json' })
      return res.end(JSON.stringify({
        data: [
          {
            id: 'no-tools-model',
            model_spec: { name: 'No Tools', pricing: { input: { usd: 0.1 }, output: { usd: 0.2 } }, capabilities: { supportsFunctionCalling: false } }
          },
          {
            id: 'offline-model',
            model_spec: { name: 'Offline', offline: true, pricing: { input: { usd: 0.1 }, output: { usd: 0.2 } }, capabilities: { supportsFunctionCalling: true } }
          },
          {
            id: 'z-ai-glm-5-3',
            model_spec: {
              name: 'GLM 5.3', availableContextTokens: 200000, maxCompletionTokens: 65536,
              pricing: { input: { usd: 1.75 }, output: { usd: 5.5 }, cache_input: { usd: 0.325 } },
              capabilities: { supportsFunctionCalling: true, supportsVision: false, supportsReasoningEffort: false }
            }
          },
          {
            id: 'deepseek-v4-1-flash-uncensored',
            model_spec: {
              name: 'DeepSeek V4.1 Flash Uncensored', availableContextTokens: 1000000, maxCompletionTokens: 131072,
              pricing: { input: { usd: 0.165 }, output: { usd: 0.66 }, cache_input: { usd: 0.004125 } },
              capabilities: {
                supportsFunctionCalling: true, supportsVision: true, supportsMultipleImages: true, maxImages: 10,
                supportsReasoning: true, supportsReasoningEffort: true,
                reasoningEffortOptions: ['none', 'low', 'high', 'max'], defaultReasoningEffort: 'high'
              }
            }
          }
        ]
      }))
    }
    if (req.method === 'GET' && req.url === '/api/v1/api_keys/rate_limits') {
      res.writeHead(rateStatus, { 'Content-Type': 'application/json' })
      return res.end(rateStatus === 200
        ? JSON.stringify({ data: { accessPermitted: true } })
        : JSON.stringify({ error: 'Authentication failed' }))
    }
    if (req.method === 'POST' && req.url === '/api/v1/chat/completions') {
      const chunks = []
      for await (const c of req) chunks.push(c)
      const body = JSON.parse(Buffer.concat(chunks).toString('utf8'))
      seen.push({ auth: req.headers.authorization, body })
      if (nextMode === 'refusal_422') {
        res.writeHead(422, { 'Content-Type': 'application/json' })
        return res.end(JSON.stringify({ error: 'Your prompt violates the content policy of Venice.ai or the model provider', retryable: false }))
      }
      if (nextMode === 'refusal_stream') {
        res.writeHead(200, { 'Content-Type': 'text/event-stream' })
        res.write('data: ' + JSON.stringify({ choices: [{ index: 0, delta: { refusal: 'Cannot depict that scene.' }, finish_reason: 'content_filter' }] }) + '\n\n')
        res.write('data: [DONE]\n\n')
        return res.end()
      }
      if (nextMode === 'too_long') {
        res.writeHead(400, { 'Content-Type': 'application/json' })
        return res.end(JSON.stringify({ error: { message: "Your request exceeds the model's maximum context.", code: 'context_length_exceeded', type: 'invalid_request_error' } }))
      }
      if (nextMode === 'balance_402') {
        res.writeHead(402, { 'Content-Type': 'application/json' })
        return res.end(JSON.stringify({ error: 'Insufficient USD or Diem balance to complete request.' }))
      }
      if (nextMode === 'cut') {
        res.writeHead(200, { 'Content-Type': 'text/event-stream' })
        res.write('data: ' + JSON.stringify({ choices: [{ index: 0, delta: { reasoning_content: 'Part thought', content: 'Halfway' }, finish_reason: null }] }) + '\n\n')
        res.write('data: ' + JSON.stringify({ choices: [{ index: 0, delta: { tool_calls: [{ index: 0, id: 'vc_cut', type: 'function', function: { name: 'write_file', arguments: '{"path":"a.gd","content":"x"}' } }] }, finish_reason: null }] }) + '\n\n')
        return res.end() // abrupt EOF without finish_reason or [DONE]
      }
      res.writeHead(200, { 'Content-Type': 'text/event-stream' })
      res.write('data: ' + JSON.stringify({ choices: [{ index: 0, delta: { reasoning_content: 'Thinking ' }, finish_reason: null }] }) + '\n\n')
      res.write('data: ' + JSON.stringify({ choices: [{ index: 0, delta: { reasoning_content: 'step 2.' }, finish_reason: null }] }) + '\n\n')
      res.write('data: ' + JSON.stringify({ choices: [{ index: 0, delta: { content: 'Writing monster.' }, finish_reason: null }] }) + '\n\n')
      res.write('data: ' + JSON.stringify({ choices: [{ index: 0, delta: { tool_calls: [{ index: 0, id: 'vc_1', type: 'function', function: { name: 'write_file', arguments: '{"path":"scenes/m.gd",' } }] }, finish_reason: null }] }) + '\n\n')
      res.write('data: ' + JSON.stringify({ choices: [{ index: 0, delta: { tool_calls: [{ index: 0, function: { arguments: '"content":"extends Node3D"}' } }] }, finish_reason: 'tool_calls' }] }) + '\n\n')
      // Final usage + cost chunk with empty choices array per Venice streaming docs.
      res.write('data: ' + JSON.stringify({
        choices: [],
        usage: { prompt_tokens: 10000, completion_tokens: 1000, total_tokens: 11000, prompt_tokens_details: { cached_tokens: 8000 } },
        cost: { usd: 0.001023, diem: 0 }
      }) + '\n\n')
      res.write('data: [DONE]\n\n')
      return res.end()
    }
    res.writeHead(404).end()
  })
  mockVenice.listen(0, '127.0.0.1')
  await once(mockVenice, 'listening')
  t.after(() => {
    mockVenice.close()
    mockVenice.closeAllConnections()
    if (prevBase === undefined) delete process.env.VENICE_API_BASE
    else process.env.VENICE_API_BASE = prevBase
    if (prevKey === undefined) delete process.env.VENICE_API_KEY
    else process.env.VENICE_API_KEY = prevKey
    venice.resetCatalogCache()
  })

  process.env.VENICE_API_BASE = `http://127.0.0.1:${mockVenice.address().port}/api/v1`
  delete process.env.VENICE_API_KEY
  venice.resetCatalogCache()

  const bridge = serve([], { venice })
  bridge.listen(0, '127.0.0.1')
  await once(bridge, 'listening')
  t.after(() => { bridge.close(); bridge.closeAllConnections() })
  const base = 'http://127.0.0.1:' + bridge.address().port
  const headers = { 'x-grove-client': 'editor', 'content-type': 'application/json' }

  // 1) Missing VENICE_API_KEY tells the user plainly
  const noKeyRes = await fetch(base + '/api/venice/models', { headers })
  assert.equal(noKeyRes.status, 502)
  assert.match((await noKeyRes.json()).error, /VENICE_API_KEY/)

  // 2) Invalid VENICE_API_KEY fails on rate_limits check
  process.env.VENICE_API_KEY = 'bad-key'
  rateStatus = 401
  const badKeyRes = await fetch(base + '/api/venice/models', { headers })
  assert.equal(badKeyRes.status, 502)
  assert.match((await badKeyRes.json()).error, /VENICE_API_KEY/)

  // 3) Valid key returns function-calling online models only, deepseek-v4-1-flash-uncensored FIRST, with price per 1M
  process.env.VENICE_API_KEY = 'test-venice-key'
  rateStatus = 200
  const modRes = await fetch(base + '/api/venice/models', { headers })
  assert.equal(modRes.status, 200)
  const { models: list } = await modRes.json()
  assert.deepEqual(list.map(m => m.id), ['deepseek-v4-1-flash-uncensored', 'z-ai-glm-5-3'])
  assert.match(list[0].label, /\$0\.165 \/ \$0\.66 per 1M/)
  assert.equal(list[0].context_limit, 1000000)
  assert.equal(list[0].max_output, 131072)
  assert.equal(list[0].max_images, 10)
  assert.deepEqual(list[0].efforts, ['none', 'low', 'high', 'max'])
  assert.equal(list[0].effort, 'high')

  // 4) Chat turn with prior Astra (openai) turn + 14 images (2 ref + 12 viewed) proves:
  //    - include_venice_system_prompt: false
  //    - max_completion_tokens: 131072, reasoning_effort: 'high', prompt_cache_key set
  //    - NO Astra encrypted_content sent to Venice, while plain Astra message + tool_calls + tool result ARE sent
  //    - <= 10 images sent to Venice
  //    - streamed thinking + content + tool_calls + cached usage + cost captured
  const img = label => ({ mime_type: 'image/png', data: 'iVBORw0KGgo=', label })
  const turns = [
    { role: 'user', text: 'Build horror crypt.', images: [img('Reference picture: a.png'), img('Reference picture: b.png')] },
    {
      role: 'assistant', provider: 'openai', text: 'Astra laid out the crypt.',
      raw_items: [{ id: 'rs_1', type: 'reasoning', encrypted_content: 'SECRET_OPENAI_BLOB' }, { type: 'function_call', call_id: 'call_a1', name: 'write_file', arguments: '{"path":"hall.gd","content":"x"}' }],
      tool_calls: [{ id: 'call_a1', name: 'write_file', arguments: { path: 'hall.gd', content: 'x' } }]
    },
    {
      role: 'tool_results',
      results: [
        { call_id: 'call_a1', name: 'write_file', output: 'Wrote hall.gd.', images: Array.from({ length: 12 }, (_, k) => img(`Image from /work: v${k}.png`)) }
      ]
    },
    { role: 'user', text: 'Now add the horror monster.' }
  ]
  const tools = [{ name: 'write_file', description: 'Write file', parameters: { type: 'object', properties: { path: { type: 'string' }, content: { type: 'string' } }, required: ['path', 'content'] } }]
  const chatRes = await fetch(base + '/api/venice/plan', {
    method: 'POST', headers,
    body: JSON.stringify({ model: 'deepseek-v4-1-flash-uncensored', system: 'Only Grove system.', turns, tools, effort: 'high', stream: true })
  })
  assert.equal(chatRes.status, 200)
  const rows = (await chatRes.text()).trim().split('\n').map(JSON.parse)
  assert.equal(rows[0].thinking, 'Thinking ')
  assert.equal(rows[1].thinking, 'step 2.')
  assert.equal(rows[2].delta, 'Writing monster.')
  const toolRows = rows.filter(r => r.tool).map(r => r.tool)
  assert.equal(toolRows[0].phase, 'start')
  assert.equal(toolRows[0].name, 'write_file')
  assert.equal(toolRows.filter(t => t.phase === 'delta').map(t => t.delta).join(''), '{"path":"scenes/m.gd","content":"extends Node3D"}')
  assert.equal(toolRows.at(-1).phase, 'done')
  assert.deepEqual(toolRows.at(-1).arguments, { path: 'scenes/m.gd', content: 'extends Node3D' })
  const turn = rows.at(-1).turn
  assert.equal(turn.provider, 'venice')
  assert.equal(turn.raw_items[0].reasoning_content, 'Thinking step 2.')
  assert.equal(turn.tool_calls[0].id, 'vc_1')
  assert.deepEqual(turn.tool_calls[0].arguments, { path: 'scenes/m.gd', content: 'extends Node3D' })
  assert.equal(turn.usage.input_tokens, 10000)
  assert.equal(turn.usage.cached_input_tokens, 8000)
  assert.equal(turn.usage.output_tokens, 1000)
  assert.equal(turn.cost.total_usd, 0.001023)
  assert.equal(turn.context_limit, 1000000)

  const sent = seen[0]
  assert.equal(sent.auth, 'Bearer test-venice-key')
  assert.equal(sent.body.venice_parameters.include_venice_system_prompt, false)
  assert.equal(sent.body.max_completion_tokens, 131072)
  assert.equal(sent.body.reasoning_effort, 'high')
  assert.equal(sent.body.stream, true)
  assert.equal(sent.body.stream_options.include_usage, true)
  assert.match(sent.body.prompt_cache_key, /^grove-/)
  const serialized = JSON.stringify(sent.body)
  assert.equal(serialized.includes('SECRET_OPENAI_BLOB'), false)
  assert.equal(serialized.includes('Astra laid out the crypt.'), true)
  assert.equal(serialized.includes('call_a1'), true)
  const toolMsg = sent.body.messages.find(m => m.role === 'tool')
  assert.equal(typeof toolMsg.content, 'string')
  assert.equal(toolMsg.tool_call_id, 'call_a1')
  let imgCount = 0
  for (const m of sent.body.messages) {
    if (Array.isArray(m.content)) imgCount += m.content.filter(p => p.type === 'image_url').length
  }
  assert.equal(imgCount, 10)

  // 5) Next Venice turn echoes Venice's OWN reasoning_content + tool_calls verbatim
  const turn2Res = await fetch(base + '/api/venice/plan', {
    method: 'POST', headers,
    body: JSON.stringify({
      model: 'deepseek-v4-1-flash-uncensored', system: 'Only Grove system.',
      turns: [
        { role: 'user', text: 'Go.' },
        { role: 'assistant', provider: 'venice', model: 'deepseek-v4-1-flash-uncensored', text: 'Writing monster.', raw_items: turn.raw_items, tool_calls: turn.tool_calls },
        { role: 'tool_results', results: [{ call_id: 'vc_1', name: 'write_file', output: 'Wrote scenes/m.gd.' }] }
      ],
      tools, effort: 'high'
    })
  })
  assert.equal(turn2Res.status, 200)
  const sent2 = seen.at(-1).body
  const asst2 = sent2.messages.find(m => m.role === 'assistant')
  assert.equal(asst2.reasoning_content, 'Thinking step 2.')
  assert.equal(asst2.tool_calls[0].id, 'vc_1')

  // 6) Policy refusals (HTTP 422 & stream content_filter) NEVER retry and preserve verbatim message
  nextMode = 'refusal_422'
  const ref422 = await (await fetch(base + '/api/venice/plan', { method: 'POST', headers, body: JSON.stringify({ model: 'deepseek-v4-1-flash-uncensored', system: 'Sys', turns: [{ role: 'user', text: 'x' }], tools }) })).json()
  assert.equal(ref422.refused, true)
  assert.equal(ref422.policy_refusal, true)
  assert.equal(Boolean(ref422.retryable), false)
  assert.equal(ref422.error, 'Your prompt violates the content policy of Venice.ai or the model provider')

  nextMode = 'refusal_stream'
  const refStream = await (await fetch(base + '/api/venice/plan', { method: 'POST', headers, body: JSON.stringify({ model: 'deepseek-v4-1-flash-uncensored', system: 'Sys', turns: [{ role: 'user', text: 'x' }], tools }) })).json()
  assert.equal(refStream.refused, true)
  assert.equal(refStream.policy_refusal, true)
  assert.equal(Boolean(refStream.retryable), false)
  assert.equal(refStream.error, 'Cannot depict that scene.')

  // 7) Context too long -> http_status 400 + context_too_long; HTTP 402 balance -> non-retryable; cut stream -> retryable with finished items
  nextMode = 'too_long'
  const tl = await (await fetch(base + '/api/venice/plan', { method: 'POST', headers, body: JSON.stringify({ model: 'deepseek-v4-1-flash-uncensored', system: 'Sys', turns: [{ role: 'user', text: 'x' }], tools }) })).json()
  assert.equal(tl.http_status, 400)
  assert.equal(tl.context_too_long, true)

  nextMode = 'balance_402'
  const bal = await (await fetch(base + '/api/venice/plan', { method: 'POST', headers, body: JSON.stringify({ model: 'deepseek-v4-1-flash-uncensored', system: 'Sys', turns: [{ role: 'user', text: 'x' }], tools }) })).json()
  assert.equal(bal.http_status, 402)
  assert.equal(Boolean(bal.retryable), false)

  nextMode = 'cut'
  const cutRows = (await (await fetch(base + '/api/venice/plan', { method: 'POST', headers, body: JSON.stringify({ model: 'deepseek-v4-1-flash-uncensored', system: 'Sys', turns: [{ role: 'user', text: 'x' }], tools, stream: true }) })).text()).trim().split('\n').map(JSON.parse)
  assert.equal(cutRows.at(-1).retryable, true)
  assert.equal(cutRows.at(-1).turn.tool_calls[0].id, 'vc_cut')
  assert.equal(cutRows.at(-1).turn.raw_items[0].reasoning_content, 'Part thought')
})

test('errors that carry a finished turn keep status, refusal and length flags', {timeout:5000}, async t => {
  const turn = { provider: 'claude', raw_items: [{ type: 'text', text: 'Hi' }], messages: ['Hi'], tool_calls: [], incomplete: true }
  const cases = {
    refused: [Object.assign(Error('Response blocked due to SAFETY'), { refused: true, retryable: true, turn }), { refused: true, policy_refusal: true }],
    long: [Object.assign(Error('prompt is too long'), { status: 400, turn }), { http_status: 400, context_too_long: true }],
    quota: [Object.assign(Error('Usage limit reached'), { status: 429, turn }), { http_status: 429 }],
    busy: [Object.assign(Error('Busy'), { status: 529, turn }), { http_status: 529, retryable: true }]
  }
  const claude = { async chat(_model, turns) { throw cases[turns[0].text][0] }, problem: e => e.message }
  const server = serve([], { claude })
  server.listen(0, '127.0.0.1')
  await once(server, 'listening')
  t.after(() => { server.close(); server.closeAllConnections() })
  for (const [text, [error, flags]] of Object.entries(cases)) {
    const res = await fetch('http://127.0.0.1:' + server.address().port + '/api/claude/plan', {
      method: 'POST', headers: { 'x-grove-client': 'editor', 'content-type': 'application/json' },
      body: JSON.stringify({ model: 'claude-opus-5-6', system: 'Sys', turns: [{ role: 'user', text }], tools: [] })
    })
    assert.deepEqual(await res.json(), { error: error.message, turn, ...flags }, text)
  }
})
