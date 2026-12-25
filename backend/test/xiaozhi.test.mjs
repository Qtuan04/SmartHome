import assert from 'node:assert/strict';
import test from 'node:test';
import { randomUUID } from 'node:crypto';
import { createXiaozhiHandler } from '../src/xiaozhi.mjs';
import { makeServer } from '../src/server.mjs';
import { isCompoundOutput, localCompound } from '../src/xiaozhi-actions.mjs';

const request = (handler, method, params) => handler({ jsonrpc: '2.0', id: 1, method, params });
const call = (handler, name, args) => request(handler, 'tools/call', { name, arguments: args });

test('long commands validate the complete original before applying any output', async () => {
  const message = 'Tắt đèn phòng ngay, giữ quạt chạy thêm 15 phút rồi tắt.';
  const expected = {light:'off', fan_off_timer_s:900};
  assert.deepEqual(localCompound(message).command, expected);
  assert.equal(isCompoundOutput('Tắt quạt sau 15 phút'), false);

  const input = {message:'Tắt đèn phòng ngay tiếp đến giữ quạt chạy thêm 15 phút rồi tắt.'};
  assert.equal(localCompound(input.message), null);
  const commands = [];
  const handler = createXiaozhiHandler({
    setLight: async state => commands.push({light:state}),
    applyCompound: async actions => commands.push(actions),
  }, false, {allowControl:true, voiceCompoundInput:async()=>input});
  const ask = phrases => call(handler, 'iothome_plan_outputs', {phrases});

  const partial = await call(handler, 'iothome_home_request', {message:'Tắt đèn phòng'});
  assert.match(partial.result.content[0].text, /iothome_plan_outputs/);
  const changedTime = await ask(['Tắt đèn phòng ngay', 'tiếp đến giữ quạt chạy thêm 5 phút rồi tắt']);
  assert.equal(changedTime.result.isError, true);
  assert.deepEqual(commands, []);

  const phrases = ['Tắt đèn phòng ngay', 'tiếp đến giữ quạt chạy thêm 15 phút rồi tắt'];
  const replies = await Promise.all([ask(phrases), ask(phrases)]);
  assert.deepEqual(commands, [expected]);
  for (const reply of replies) assert.match(reply.result.content[0].text, /ESP32 đã xác nhận.*tắt đèn phòng.*hẹn tắt quạt sau 15 phút/);
});

test('an unspecified timer asks for the duration and sends neither step', async () => {
  const phrases = ['Tắt đèn phòng ngay', 'giữ quạt chạy thêm một lúc rồi tắt'];
  const input = {message:phrases.join(', ')};
  const commands = [];
  const handler = createXiaozhiHandler({
    applyCompound: async actions => commands.push(actions),
  }, false, {allowControl:true, voiceCompoundInput:async()=>input});
  const result = await call(handler, 'iothome_plan_outputs', {phrases});
  assert.equal(result.result.isError, true);
  assert.match(result.result.content[0].text, /hẹn sau bao lâu/);
  assert.deepEqual(commands, []);
});

test('Xiaozhi text bridge executes clear compound commands and sends unsplit phrasing to Xiaozhi', async t => {
  const commands = [];
  const spoken = [];
  const server = makeServer({synthesize:async text=>{spoken.push(text);return Buffer.from('voice');}});
  server.homeBridge = () => ({applyCompound:async actions=>commands.push(actions)});
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  t.after(()=>server.close());
  const ask = text => fetch(`http://127.0.0.1:${server.address().port}/xiaozhi/text-audio`, {
    method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({text}),
  });
  const response = await ask('Tắt đèn phòng ngay, giữ quạt chạy thêm 15 phút rồi tắt.');
  assert.match((await response.json()).reply, /15 phút/);
  const unsplit = 'Tắt đèn phòng ngay tiếp đến giữ quạt chạy thêm 15 phút rồi tắt.';
  assert.equal((await ask(unsplit)).headers.get('content-type'), 'audio/wav');
  assert.deepEqual(spoken, [unsplit]);
  assert.deepEqual(commands, [{light:'off',fan_off_timer_s:900}]);
});

test('Xiaozhi discovers temperature and reads only available sensor data', async () => {
  let temp = 26.5;
  const handler = createXiaozhiHandler({ snapshot: () => ({ temp_c: temp }) }, false);
  const init = await request(handler, 'initialize', { protocolVersion: '2024-11-05' });
  assert.equal(init.result.protocolVersion, '2024-11-05');
  const list = await request(handler, 'tools/list');
  assert.deepEqual(list.result.tools.map(tool => tool.name), ['iothome_get_temperature']);
  assert.match((await call(handler, 'iothome_get_temperature', {})).result.content[0].text, /26\.5/);
  temp = null;
  assert.equal((await call(handler, 'iothome_get_temperature', {})).result.isError, true);
  assert.equal((await call(handler, 'iothome_set_light', { state: 'on' })).error.code, -32602);
});

test('Xiaozhi restricts light commands and reports confirmation failures', async () => {
  const calls = [];
  const handler = createXiaozhiHandler({
    async setLight(state) {
      calls.push(state);
      if (state === 'off') throw new Error('ESP32 chưa xác nhận.');
    },
  }, true);
  assert.equal((await call(handler, 'iothome_set_light', { state: 'on', device: 'other' })).error.code, -32602);
  assert.equal((await call(handler, 'iothome_set_light', { state: 'toggle' })).error.code, -32602);
  assert.equal((await call(handler, 'iothome_set_light', { state: 'on' })).result.isError, false);
  assert.equal((await call(handler, 'iothome_set_light', { state: 'off' })).result.isError, true);
  assert.deepEqual(calls, ['on', 'off']);
});

test('Xiaozhi text endpoint isolates conversations and only reports confirmed device commands', async t => {
  const commands = [];
  const server = makeServer({ synthesize: async () => Buffer.from('audio') });
  server.homeBridge = () => ({
    snapshot: () => ({ fan: 'OFF' }),
    async setFan(state) {
      commands.push(state);
      throw new Error('ESP32 chưa xác nhận.');
    },
  });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(() => new Promise(resolve => server.close(resolve)));
  const url = `http://127.0.0.1:${server.address().port}/xiaozhi/text-audio`;
  const speech = await fetch(new URL('/xiaozhi/speech', url), {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ text: 'Bật quạt' }),
  });
  assert.equal(speech.headers.get('content-type'), 'audio/wav');
  assert.equal(await speech.text(), 'audio');
  assert.deepEqual(commands, []);
  const ask = async (conversation, text) => {
    const response = await fetch(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ conversation, text }),
    });
    assert.equal(response.status, 200);
    return (await response.json()).reply;
  };
  const first = randomUUID();
  const second = randomUUID();
  assert.match(await ask(first, 'Quạt đang chạy không?'), /đang tắt/);
  assert.match(await ask(second, 'Giờ sao rồi?'), /thiết bị hoặc cảm biến nào/);
  assert.match(await ask(first, 'Bật nó đi'), /ESP32 chưa xác nhận/);
  assert.match(await ask(first, 'Bật lại đi'), /thiết bị nào/);
  assert.deepEqual(commands, ['on']);
});
