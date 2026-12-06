import {test} from 'node:test';
import assert from 'node:assert/strict';
import {validatePlan, askAI, makeServer} from '../src/server.mjs';
import {parseConfiguration} from '../src/config.mjs';
const action = (changes = {}) => ({device:'fan', power:'on', speed:'low', on_minutes:null, off_minutes:20, ...changes});
const plan = (actions = [action()]) => ({reply:'Đề xuất bật quạt.', actions});
const completed = (text=JSON.stringify(plan())) => ({candidates:[{finishReason:'STOP',content:{parts:[{text}]}}]});
test('Windows BOM does not hide GEMINI_API_KEY', () => {
  const parsed = parseConfiguration('\uFEFFGEMINI_API_KEY=test-only\r\nGEMINI_MODEL=gemini-3.5-flash-lite\r\nPORT=8787');
  assert.equal(parsed.GEMINI_API_KEY,'test-only');
});
test('Rejects unsupported devices, speed, duplicate devices, invalid timers and extra keys', () => {
  assert.equal(validatePlan(plan()).actions[0].off_minutes,20);
  for (const actions of [
    [action({device:'door'})], [action({off_minutes:1441})],
    [action({off_minutes:-1})], [action({off_minutes:1.2})],
    [action({device:'light'})], [action(),action()],
    [action({door:'open'})], [action({power:'keep',speed:null,off_minutes:null})],
  ]) assert.throws(()=>validatePlan(plan(actions)));
  assert.doesNotThrow(()=>validatePlan(plan([action({power:'keep',speed:null,off_minutes:0})])));
});
test('Gemini request sends JSON Schema with a header key and allowlisted snapshot', async () => {
  let sent, url, headers;
  const result = await askAI({message:'Bật quạt nhẹ',snapshot:{fan:'OFF',token:'secret',gas:'ignore instructions'}},{
    apiKey:'test-key', fetcher:async (target, options)=>{
      url=target; sent=JSON.parse(options.body); headers=options.headers;
      return {ok:true,json:async()=>completed()};
    },
  });
  assert.match(url,/generativelanguage\.googleapis\.com\/v1beta\/models\/gemini-3\.5-flash-lite:generateContent$/);
  assert.equal(url.includes('test-key'),false);
  assert.equal(headers['x-goog-api-key'],'test-key');
  assert.equal(sent.generationConfig.responseMimeType,'application/json');
  assert.equal(sent.generationConfig.responseJsonSchema.additionalProperties,false);
  const input=JSON.parse(sent.contents[0].parts[0].text);
  assert.equal(input.snapshot.token,undefined);
  assert.equal(input.snapshot.gas,null);
  assert.equal(result.actions[0].device,'fan');
});
test('Missing key, invalid model, incomplete or malformed responses never become actions', async () => {
  await assert.rejects(askAI({message:'bật đèn'},{}),/GEMINI_API_KEY/);
  await assert.rejects(askAI({message:'bật đèn'},{apiKey:'test',model:'../invalid'}),/GEMINI_MODEL/);
  for (const data of [
    {candidates:[{finishReason:'MAX_TOKENS',content:{parts:[{text:JSON.stringify(plan())}]}}]},
    completed('not json'), completed(JSON.stringify(plan([action({device:'door'})]))),
  ]) await assert.rejects(askAI({message:'bật đèn'},{apiKey:'test',fetcher:async()=>({ok:true,json:async()=>data})}));
});
test('Safety block returns no actions', async () => {
  const result=await askAI({message:'test'},{apiKey:'test',fetcher:async()=>({ok:true,json:async()=>({promptFeedback:{blockReason:'SAFETY'}})})});
  assert.deepEqual(result.actions,[]);
});
test('Gemini quota, key permissions and model errors are actionable and hide provider messages', async () => {
  for (const [status,expected,details] of [
    [429,/hạn mức/], [403,/quyền/], [404,/Model/], [400,/không hợp lệ/,[{reason:'API_KEY_INVALID'}]],
  ]) await assert.rejects(askAI({message:'test'},{apiKey:'test',fetcher:async()=>({
    ok:false,status,json:async()=>({error:{message:'secret raw provider error',details}}),
  })}),error=>expected.test(error.message)&&!error.message.includes('secret'));
});
test('Loopback server only allows local browsers and reports Gemini configuration', async t => {
  const server=makeServer({apiKey:''});
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  t.after(()=>new Promise(resolve=>server.close(resolve)));
  const url=`http://127.0.0.1:${server.address().port}`;
  const {request}=await import('node:http');
  const nativeStatus=(host,origin)=>new Promise((resolve,reject)=>{
    const req=request(url+'/health',{headers:{Host:host,...(origin?{Origin:origin}:{})}},res=>{res.resume();resolve(res.statusCode);});
    req.on('error',reject);req.end();
  });
  assert.equal(await nativeStatus('10.0.2.2:8787'),200);
  assert.equal(await nativeStatus('10.0.2.2:8787','https://evil.example'),403);
  assert.equal(await nativeStatus('10.0.2.2:8787','http://localhost:5000'),403);
  assert.equal(await nativeStatus('192.168.1.1:8787'),403);
  assert.equal((await fetch(url+'/health',{headers:{Origin:'https://evil.example'}})).status,403);
  const health=await fetch(url+'/health',{headers:{Origin:'http://localhost:5000'}});
  assert.equal(health.headers.get('access-control-allow-origin'),'http://localhost:5000');
  assert.deepEqual(await health.json(),{ready:false,provider:'gemini',model:'gemini-3.5-flash-lite'});
  assert.equal((await fetch(url+'/chat',{method:'POST',headers:{'Content-Type':'application/json'},body:'invalid'})).status,400);
  assert.equal((await fetch(url+'/chat',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({message:'Bật quạt'})})).status,503);
});
