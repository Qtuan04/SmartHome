import assert from 'node:assert/strict';
import test from 'node:test';
import { randomUUID } from 'node:crypto';
import { createXiaozhiHandler } from '../src/xiaozhi.mjs';
import { makeServer } from '../src/server.mjs';

const request = (handler, method, params) => handler({ jsonrpc: '2.0', id: 1, method, params });
const call = (handler, name, args) => request(handler, 'tools/call', { name, arguments: args });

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
  const server = makeServer({ apiKey: '', synthesize: async () => Buffer.from('audio') });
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
