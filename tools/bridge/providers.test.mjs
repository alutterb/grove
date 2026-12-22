// Runs the Claude and Gemini adapters through the real SDKs against local mock
// servers. Needs `npm install` in tools/bridge and is skipped without it.
import test, { after } from 'node:test'
import assert from 'node:assert/strict'
import { createServer } from 'node:http'
import { once } from 'node:events'
import { mkdtempSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { serve } from './bridge.mjs'
import * as claude from './claude.mjs'
import * as gemini from './gemini.mjs'

// Keep both SDKs away from this machine's own sign-ins and keys.
const home = mkdtempSync(join(tmpdir(), 'grove-providers-'))
for (const key of Object.keys(process.env)) {
  if (/^(ANTHROPIC|GEMINI|GOOGLE)_/.test(key)) delete process.env[key]
}
Object.assign(process.env, {HOME: home, XDG_CONFIG_HOME: home, ANTHROPIC_CONFIG_DIR: join(home, 'anthropic')})
after(() => rmSync(home, {recursive: true, force: true}))

const missing = async name => import(name).then(() => false, () => 'run npm install in tools/bridge first')
const json = (res, status, doc) => { res.writeHead(status, {'content-type':'application/json'}); res.end(JSON.stringify(doc)) }
const sse = rows => rows.map(([event, data]) => 'event: ' + event + '\ndata: ' + JSON.stringify(data) + '\n\n').join('')

async function listen(t, server) {
  server.listen(0, '127.0.0.1')
  await once(server, 'listening')
  t.after(() => { server.close(); server.closeAllConnections() })
  return 'http://127.0.0.1:' + server.address().port
}

// Answers each request with respond(request, res) and records the request.
async function provider(t, respond) {
  const requests = []
  const url = await listen(t, createServer(async (req, res) => {
    let body = ''
    for await (const chunk of req) body += chunk
    const request = {url: req.url, headers: req.headers, body: body ? JSON.parse(body) : null}
    requests.push(request)
    respond(request, res)
  }))
  return {url, requests}
}

// Sends the start of a reply, then resets, closes or ends the connection.
function interrupt(res, how, text) {
  res.write(text, () => setTimeout(() => {
    if (how === 'reset') res.socket.resetAndDestroy()
    else if (how === 'close') res.socket.destroy()
    else res.end()
  }, 20))
}

// Streams one plan through the bridge and returns its NDJSON rows.
async function streamed(t, route, model, extra = {}) {
  const base = await listen(t, serve([], {claude, gemini}))
  const reply = await fetch(base + route, {method:'POST',
    headers:{'x-grove-client':'editor','content-type':'application/json'},
    body:JSON.stringify({model, prompt:'Write a sign.', system:'Writing', stream:true, ...extra})})
  return (await reply.text()).trim().split('\n').map(JSON.parse)
}

test('Claude adapter streams summarized thinking and reply text', {skip: await missing('@anthropic-ai/sdk')}, async t => {
  const api = await provider(t, (request, res) => {
    if (request.url.startsWith('/v1/models/')) return json(res, 200, {max_tokens: 128000})
    if (request.url.startsWith('/v1/models')) return json(res, 200, {data:[
      {id:'claude-opus-5-5', type:'model', capabilities:{image_input:{supported:true}, effort:{supported:true, low:{supported:true}, medium:{supported:true},
        high:{supported:true}, xhigh:{supported:true}, max:{supported:true}}}},
      {id:'claude-sonnet-4-6', type:'model', capabilities:{image_input:{supported:true}, effort:{supported:true, low:{supported:true}, medium:{supported:true},
        high:{supported:true}, xhigh:null, max:{supported:true}}}},
      {id:'claude-haiku-4-5', type:'model', capabilities:{image_input:{supported:false}, effort:{supported:false, low:{supported:false}, medium:{supported:false},
        high:{supported:false}, xhigh:null, max:{supported:false}}}}], has_more:false})
    const model = request.body.model
    if (model === 'no-credits') return json(res, 400, {type:'error', error:{type:'invalid_request_error',
      message:'Your credit balance is too low to access the Anthropic API. Please go to Plans & Billing to upgrade or purchase credits.'}})
    if (model === 'bad-key') return json(res, 401, {type:'error', error:{type:'authentication_error', message:'invalid x-api-key'}})
    const stop = {refuses:'refusal', long:'max_tokens'}[model] || 'end_turn'
    res.writeHead(200, {'content-type':'text/event-stream'})
    if (['reset', 'close', 'end'].includes(model)) return interrupt(res, model, sse([
      ['message_start', {type:'message_start', message:{id:'msg_1', type:'message', role:'assistant', model, content:[],
        stop_reason:null, stop_sequence:null, usage:{input_tokens:9, output_tokens:1}}}],
      ['content_block_start', {type:'content_block_start', index:0, content_block:{type:'text', text:''}}],
      ['content_block_delta', {type:'content_block_delta', index:0, delta:{type:'text_delta', text:'{"text":'}}]
    ]))
    res.end(sse([
      ['message_start', {type:'message_start', message:{id:'msg_1', type:'message', role:'assistant', model, content:[],
        stop_reason:null, stop_sequence:null, usage:{input_tokens:9, output_tokens:1}}}],
      ['content_block_start', {type:'content_block_start', index:0, content_block:{type:'thinking', thinking:'', signature:''}}],
      ['content_block_delta', {type:'content_block_delta', index:0, delta:{type:'thinking_delta', thinking:'Check the sign.'}}],
      ['content_block_delta', {type:'content_block_delta', index:0, delta:{type:'signature_delta', signature:'unit'}}],
      ['content_block_stop', {type:'content_block_stop', index:0}],
      ['content_block_start', {type:'content_block_start', index:1, content_block:{type:'server_tool_use', name:'web_search', id:'srvtoolu_1', input:{}}}],
      ['content_block_delta', {type:'content_block_delta', index:1, delta:{type:'input_json_delta', partial_json:'{"query":"private"}'}}],
      ['content_block_stop', {type:'content_block_stop', index:1}],
      ['content_block_start', {type:'content_block_start', index:2, content_block:{type:'text', text:''}}],
      ['content_block_delta', {type:'content_block_delta', index:2, delta:{type:'text_delta', text:'{"text":'}}],
      ['content_block_delta', {type:'content_block_delta', index:2, delta:{type:'text_delta', text:'"Open"}'}}],
      ['content_block_stop', {type:'content_block_stop', index:2}],
      ['message_delta', {type:'message_delta', delta:{stop_reason:stop, stop_sequence:null}, usage:{output_tokens:12}}],
      ['message_stop', {type:'message_stop'}]
    ]))
  })
  process.env.ANTHROPIC_BASE_URL = api.url
  process.env.ANTHROPIC_API_KEY = 'unit-test-only'
  assert.deepEqual(await claude.models(), [
    {id:'claude-opus-5-5', efforts:['low', 'medium', 'high', 'xhigh', 'max'], effort:'medium', vision:true},
    {id:'claude-sonnet-4-6', efforts:['low', 'medium', 'high', 'max'], effort:'high', vision:true},
    {id:'claude-haiku-4-5', efforts:[], effort:'high', vision:false}])
  const expected = [{thinking:'Check the sign.'}, {thinking:'\nTool · web search\n'},
    {delta:'{"text":'}, {delta:'"Open"}'}, {raw:'{"text":"Open"}'}]
  assert.deepEqual(await streamed(t, '/api/claude/plan', 'claude-opus-5-5'), expected)
  assert.deepEqual(api.requests.at(-1).body, {model:'claude-opus-5-5', max_tokens:128000, system:'Writing',
    thinking:{type:'adaptive', display:'summarized'}, messages:[{role:'user', content:'Write a sign.'}], stream:true})
  const sampleImages = [{data:'AQID', mime_type:'image/jpeg', label:'Picture 1 (neutrally lit close-up, front): props.sign'}]
  assert.deepEqual(await streamed(t, '/api/claude/plan', 'claude-opus-5-5', {images:sampleImages}), expected)
  assert.deepEqual(api.requests.at(-1).body.messages, [{role:'user', content:[
    {type:'text', text:'Picture 1 (neutrally lit close-up, front): props.sign'},
    {type:'image', source:{type:'base64', media_type:'image/jpeg', data:'AQID'}},
    {type:'text', text:'Write a sign.'}
  ]}])
  for (const effort of ['low', 'max']) {
    assert.deepEqual(await streamed(t, '/api/claude/plan', 'claude-opus-5-5', {effort}), expected)
    assert.deepEqual(api.requests.at(-1).body.output_config, {effort})
    assert.deepEqual(api.requests.at(-1).body.thinking, {type:'adaptive', display:'summarized'})
  }
  assert.equal(await claude.plan('claude-opus-5-5', 'Write a sign.', undefined, 'Writing'), '{"text":"Open"}')
  const reason = async model => claude.problem(await claude.plan(model, 'Write a sign.', undefined, 'Writing').catch(e => e))
  assert.match(await reason('refuses'), /declined/)
  assert.match(await reason('long'), /output limit/)
  const dropped = {error:'The provider connection dropped.', partial:'', retryable:true}
  for (const [how, last] of [['reset', dropped], ['close', dropped], ['end', {error:'Claude left the reply incomplete.', partial:''}]])
    assert.deepEqual(await streamed(t, '/api/claude/plan', how), [{delta:'{"text":'}, last])
  assert.match(await reason('no-credits'), /no API credits/)
  assert.match(await reason('bad-key'), /ant auth login/)
  const stopped = new AbortController()
  stopped.abort()
  await assert.rejects(claude.plan('claude-opus-5-5', 'Write a sign.', stopped.signal, 'Writing'))
  delete process.env.ANTHROPIC_API_KEY
  assert.match(claude.problem(await claude.models().catch(e => e)), /ant auth login/)
})

test('Gemini adapter streams thought summaries and reply text', {skip: await missing('@google/genai')}, async t => {
  const api = await provider(t, (request, res) => {
    if (request.url.startsWith('/v1/models')) return json(res, 200, {models:[
      {name:'models/gemini-helium', supportedGenerationMethods:['generateContent', 'countTokens']},
      {name:'models/gemini-2.5-flash-lite', supportedGenerationMethods:['generateContent']},
      {name:'models/gemini-embedding-2', supportedGenerationMethods:['embedContent']}]})
    const model = request.body.model
    if (model === 'bad-key') return json(res, 400, {error:{code:400, message:'API key not valid. Please pass a valid API key.', status:'INVALID_ARGUMENT'}})
    res.writeHead(200, {'content-type':'text/event-stream'})
    if (model === 'broken') return res.end(sse([['error', {event_type:'error', error:{code:'gateway_timeout', message:'Gateway timeout.'}}]]))
    if (['reset', 'close', 'end'].includes(model)) return interrupt(res, model, sse([
      ['step.start', {event_type:'step.start', index:0, step:{type:'model_output'}}],
      ['step.delta', {event_type:'step.delta', index:0, delta:{type:'text', text:'{"text":'}}]
    ]))
    res.end(sse([
      ['interaction.created', {event_type:'interaction.created', interaction:{id:'i1', status:'in_progress', model}}],
      ['step.start', {event_type:'step.start', index:0, step:{type:'thought'}}],
      ['step.delta', {event_type:'step.delta', index:0, delta:{type:'thought_summary', content:{type:'text', text:'Check the sign.'}}}],
      ['step.delta', {event_type:'step.delta', index:0, delta:{type:'thought_signature', signature:'unit'}}],
      ['step.stop', {event_type:'step.stop', index:0}],
      ['step.start', {event_type:'step.start', index:1, step:{type:'google_search_call', id:'search1', queries:['private']}}],
      ['step.stop', {event_type:'step.stop', index:1}],
      ['step.start', {event_type:'step.start', index:2, step:{type:'model_output'}}],
      ['step.delta', {event_type:'step.delta', index:2, delta:{type:'text', text:'{"text":'}}],
      ['step.delta', {event_type:'step.delta', index:2, delta:{type:'text', text:'"Open"}'}}],
      ['step.stop', {event_type:'step.stop', index:2}],
      ['interaction.completed', {event_type:'interaction.completed',
        interaction:{id:'i1', status:model === 'long' ? 'incomplete' : 'completed', usage:{total_tokens:30}}}]
    ]))
  })
  process.env.GOOGLE_GEMINI_BASE_URL = api.url
  process.env.GEMINI_API_KEY = 'unit-test-only'
  assert.deepEqual(await gemini.models(), [
    {id:'gemini-helium', efforts:['minimal', 'low', 'medium', 'high', 'xhigh'], effort:'high'},
    {id:'gemini-2.5-flash-lite', efforts:[], effort:''}])
  const expected = [{thinking:'Check the sign.'}, {thinking:'\nTool · google search\n'},
    {delta:'{"text":'}, {delta:'"Open"}'}, {raw:'{"text":"Open"}'}]
  assert.deepEqual(await streamed(t, '/api/gemini/plan', 'gemini-helium'), expected)
  const sent = api.requests.at(-1)
  assert.equal(sent.url, '/v1/interactions')
  assert.equal(sent.headers['x-goog-api-key'], 'unit-test-only')
  assert.deepEqual(sent.body, {model:'gemini-helium', input:'Write a sign.', system_instruction:'Writing',
    generation_config:{thinking_summaries:'auto'}, store:false, stream:true})
  const sampleImages = [{data:'AQID', mime_type:'image/jpeg', label:'Picture 1 (in-scene lighting and fog, arrival): zones.main'}]
  assert.deepEqual(await streamed(t, '/api/gemini/plan', 'gemini-helium', {images:sampleImages}), expected)
  assert.deepEqual(api.requests.at(-1).body.input, [
    {type:'text', text:'Write a sign.'},
    {type:'text', text:'Picture 1 (in-scene lighting and fog, arrival): zones.main'},
    {type:'image', data:'AQID', mime_type:'image/jpeg', resolution:'medium'}
  ])
  for (const effort of ['minimal', 'xhigh']) {
    assert.deepEqual(await streamed(t, '/api/gemini/plan', 'gemini-helium', {effort}), expected)
    assert.deepEqual(api.requests.at(-1).body.generation_config, {thinking_summaries:'auto', thinking_level:effort})
  }
  assert.equal(await gemini.plan('gemini-helium', 'Write a sign.', undefined, 'Writing'), '{"text":"Open"}')
  const reason = async model => gemini.problem(await gemini.plan(model, 'Write a sign.', undefined, 'Writing').catch(e => e))
  assert.match(await reason('long'), /incomplete/)
  assert.equal((await streamed(t, '/api/gemini/plan', 'long')).at(-1).partial, '{"text":"Open"}')
  const dropped = {error:'The provider connection dropped.', partial:'', retryable:true}
  for (const [how, last] of [['reset', dropped], ['close', dropped], ['end', {error:'Gemini left the reply incomplete.', partial:'{"text":'}]])
    assert.deepEqual(await streamed(t, '/api/gemini/plan', how), [{delta:'{"text":'}, last])
  assert.match(await reason('broken'), /Gateway timeout/)
  assert.match(await reason('bad-key'), /GEMINI_API_KEY/)
  const stopped = new AbortController()
  stopped.abort()
  await assert.rejects(gemini.plan('gemini-helium', 'Write a sign.', stopped.signal, 'Writing'))
  delete process.env.GEMINI_API_KEY
  assert.match(gemini.problem(await gemini.models().catch(e => e)), /GEMINI_API_KEY/)
})
