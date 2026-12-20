import test from 'node:test'
import assert from 'node:assert/strict'
import { once } from 'node:events'
import { serve } from './bridge.mjs'
import { loadGGUFs } from './gguf.mjs'

test('loopback bridge rejects browser, oversized and unknown requests and keeps system separate', async t => {
  let calls = []
  const bridge = serve([{name:'demo.gguf',plan:async(prompt,signal,system)=>{calls.push({prompt,system});return '{"texture":"wood"}'}}])
  bridge.listen(0,'127.0.0.1')
  await once(bridge,'listening')
  t.after(()=>{ bridge.close();bridge.closeAllConnections() })
  const base = 'http://127.0.0.1:' + bridge.address().port
  const headers={'x-grove-client':'editor','content-type':'application/json'}
  const post = (options,extra={})=>fetch(base+'/api/plan',{method:'POST',headers:{...headers,...extra},body:JSON.stringify({model:'demo.gguf',prompt:'Use wood.',system:'Materials',...options})})
  assert.deepEqual(await (await fetch(base+'/api/models',{headers})).json(),{models:['demo.gguf']})
  assert.equal((await post({},{origin:'https://example.com'})).status,403)
  assert.equal((await post({},{'x-grove-client':''})).status,403)
  assert.equal((await post({model:'other.gguf'})).status,400)
  assert.equal((await post({prompt:'x'.repeat(264000)})).status,413)
  assert.equal((await post({system:'x'.repeat(8001)})).status,400)
  assert.deepEqual(await (await post({})).json(),{raw:'{"texture":"wood"}'})
  assert.deepEqual(calls,[{prompt:'Use wood.',system:'Materials'}])
})
test('duplicate names are rejected before model allocation', async ()=>{
  await assert.rejects(loadGGUFs(['a/foo.gguf','b/foo.gguf'],()=>{throw Error('must not load')}),/unique basename/)
})
