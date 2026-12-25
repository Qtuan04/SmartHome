import {test} from 'node:test';
import assert from 'node:assert/strict';
import {validatePlan, buildLocalPlan, makeServer} from '../src/server.mjs';
import {parseConfiguration} from '../src/config.mjs';
const action = (changes = {}) => ({device:'fan', power:'on', speed:'low', on_minutes:null, off_minutes:20, ...changes});
const plan = (actions = [action()]) => ({reply:'Đề xuất bật quạt.', actions});
test('Windows BOM does not hide PORT', () => {
  assert.equal(parseConfiguration('\uFEFFPORT=8787').PORT,'8787');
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
test('Local proposals support timers and reject partial or ambiguous commands',()=>{
  assert.deepEqual(buildLocalPlan('Bật quạt nhẹ và tắt sau 20 phút').actions,[action()]);
  assert.equal(buildLocalPlan('Bật đèn và quạt').actions.length,2);
  assert.equal(buildLocalPlan('Làm ơn bật đèn phòng').actions[0].device,'light');
  assert.equal(buildLocalPlan('Bật quạt mức vừa giúp tôi').actions[0].speed,'medium');
  assert.equal(buildLocalPlan('Hủy hẹn tắt quạt').actions[0].off_minutes,0);
  assert.equal(buildLocalPlan('Hẹn bật đèn sau 2 giờ').actions[0].on_minutes,120);
  for(const message of ['Không bật quạt','Bật đèn và mở cửa','Bật đèn?','Tắt quạt sau 25 giờ','Bật đèn mạnh','Bật quạt và tắt quạt'])
    assert.deepEqual(buildLocalPlan(message).actions,[]);
});
test('Loopback server allows local browsers and proposes actions without device access', async t => {
  const server=makeServer();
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
  assert.deepEqual(await health.json(),{ready:true,provider:'local'});
  assert.equal((await fetch(url+'/chat',{method:'POST',headers:{'Content-Type':'application/json'},body:'invalid'})).status,400);
  const response=await fetch(url+'/chat',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({message:'Bật quạt'})});
  assert.equal(response.status,200);
  assert.deepEqual((await response.json()).actions,[action({speed:null,off_minutes:null})]);
});

test('Flutter chat answers sensor terminology and searches public topics without actions', async t => {
  const server = makeServer({ webSearch: async query => {
    assert.equal(query, 'thiên văn học');
    return { provider: 'Test', sources: [{ title: 'Thiên văn học', summary: 'Nguồn thử nghiệm', url: 'https://example.com/' }] };
  } });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(() => new Promise(resolve => server.close(resolve)));
  const chat = async message => (await fetch('http://127.0.0.1:' + server.address().port + '/chat', {
    method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ message }),
  })).json();
  assert.match((await chat('ADC là gì?')).reply, /chuyển đổi tín hiệu tương tự sang số/);
  const search = await chat('Có tin mới về thiên văn học không?');
  assert.match(search.reply, /https:\/\/example.com/);
  assert.deepEqual(search.actions, []);
});
