import test from 'node:test'
import assert from 'node:assert/strict'
import { once } from 'node:events'
import { serve } from './bridge.mjs'
import { loadGGUFs } from './gguf.mjs'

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
