import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync,rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {SceneStore, runSavedScene, sceneCommand, sceneFromSpeech} from '../src/scenes.mjs';
import {sceneAckMatches} from '../src/bridge.mjs';
import {makeServer} from '../src/server.mjs';
import {createXiaozhiHandler} from '../src/xiaozhi.mjs';
test('Scenes persist across restart and reject unsupported or unsafe actions',()=>{
  const dir=mkdtempSync(join(tmpdir(),'iothome-scenes-'));
  try {
    const path=join(dir,'scenes.json');const store=new SceneStore(path);
    const actions={light:'off',fan:'on',fan_speed:215,fan_off_timer_s:3600};
    store.save('Đi ngủ',actions);
    assert.deepEqual(new SceneStore(path).values['Đi ngủ'],actions);
    for(const invalid of [{door:'open'},{fan_speed:1},{fan_off_timer_s:-1},{fan_off_timer_s:86401},{light:'toggle'},{alarm:false}])assert.throws(()=>store.save('Đi ngủ',invalid));
    assert.deepEqual(new SceneStore(path).values['Đi ngủ'],actions);
    assert.throws(()=>store.save('Unknown',actions));
    store.save('Về nhà',{light:'off',fan:'off',light_on_at_minute:1080,light_off_at_minute:1200,fan_on_timer_s:600});
    assert.equal(new SceneStore(path).values['Về nhà'].light_on_at_minute,1080);
    for(const invalid of [{light_on_at_minute:1440},{light_on_at_minute:-1},{light_on_at_minute:30,light_on_timer_s:60}])assert.throws(()=>store.save('Về nhà',invalid));
    store.save('Về nhà',{});assert.deepEqual(store.values['Về nhà'],{});
  } finally {rmSync(dir,{recursive:true,force:true});}
});

test('voice recognizes scene names and explicit requests, while questions stay read-only', () => {
  for (const [message, name] of [
    ['Về nhà', 'Về nhà'],
    ['Xiaozhi ơi, chạy ngữ cảnh Rời nhà giúp mình', 'Rời nhà'],
    ['Tôi chuẩn bị đi ngủ', 'Đi ngủ'],
    ['Cho tôi bật chế độ đi ngủ nhé', 'Đi ngủ'],
  ]) assert.equal(sceneFromSpeech(message), name);
  for (const message of ['Rồi nha', 'Đừng chạy ngữ cảnh đi ngủ', 'Ngữ cảnh đi ngủ là gì?', 'Khi nào tôi về nhà?', 'Tôi đi ngủ lúc mấy giờ']) {
    assert.equal(sceneFromSpeech(message), null);
  }
});

test('scene commands resolve Vietnam wall clocks and require a matching full ESP32 state', () => {
  const now = new Date('2026-12-26T14:59:30.500Z');
  const command = sceneCommand({light:'off', fan:'on', fan_speed:235,
    fan_on_at_minute:1320, fan_off_at_minute:30}, now);
  assert.deepEqual(command, {light:'off', fan:'off', fan_on_timer_s:30, fan_off_timer_s:9030});
  assert.equal(sceneCommand({light_on_at_minute:1319}, now).light_on_timer_s, 86370);
  assert.throws(() => sceneCommand({fan_on_timer_s:30, fan_off_timer_s:20}, now), /hẹn tắt phải sau/);
  const ack = {light:'OFF', fan:'OFF', fan_on_remaining_s:29, fan_off_remaining_s:9030};
  assert.equal(sceneAckMatches(command, ack), true);
  assert.equal(sceneAckMatches(command, {...ack, fan_off_remaining_s:0}), false);
  assert.equal(sceneAckMatches({fan:'on', fan_speed:235}, {fan:'ON', fan_speed:255}), false);
  assert.equal(sceneAckMatches({light_off_timer_s:0}, {light_off_remaining_s:4}), false);
});

test('Xiaozhi runs the latest saved scene through the shared backend dispatcher', async t => {
  const store = {values:{'Về nhà':{light:'off',fan:'on',fan_speed:235},'Rời nhà':{},'Đi ngủ':{light:'off'}}};
  const commands = [];
  const fakeBridge = {applyScene: async (name, actions) => { commands.push({name, actions}); }};
  const server = makeServer({sceneStore:store,synthesize:async()=>{throw Error('not expected');}});
  server.homeBridge = () => fakeBridge;
  await new Promise(resolve => server.listen(0,'127.0.0.1',resolve));
  t.after(() => server.close());
  const url = `http://127.0.0.1:${server.address().port}/xiaozhi/text-audio`;
  const response = await fetch(url, {
    method:'POST', headers:{'content-type':'application/json'},
    body:JSON.stringify({text:'Kích hoạt ngữ cảnh về nhà'}),
  });
  assert.match((await response.json()).reply, /ESP32 đã xác nhận.*Về nhà/);
  assert.deepEqual(commands, [{name:'Về nhà', actions:store.values['Về nhà']}]);

  const mcp = createXiaozhiHandler(fakeBridge, false, {runScene:server.runScene,allowControl:true});
  const call = {jsonrpc:'2.0', id:1, method:'tools/call',params:{
    name:'iothome_run_scene',arguments:{name:'Đi ngủ'},
  }};
  store.values['Đi ngủ'] = {light:'on'};
  assert.match((await mcp(call)).result.content[0].text, /ESP32 đã xác nhận.*Đi ngủ/);
  assert.deepEqual(commands.at(-1), {name:'Đi ngủ',actions:{light:'on'}});
  const reused = createXiaozhiHandler(fakeBridge, false, {
    runScene:server.runScene, allowControl:true, voiceOutputTurn:async()=> 'Kết quả của phiên thoại',
  });
  assert.equal((await reused(call)).result.content[0].text, 'Kết quả của phiên thoại');
  const disabled = createXiaozhiHandler(fakeBridge, false, {runScene:server.runScene,allowControl:false});
  assert.match((await disabled(call)).result.content[0].text, /chưa được bật/);
  assert.match(await server.runScene('Rời nhà'), /chưa có hành động/);
  assert.equal(commands.length, 2);
  assert.match(await runSavedScene('Đi ngủ',store,{
    applyScene:async()=>{throw Error('ESP32 chưa trả lời.');},
  }), /Chưa xác nhận.*ESP32 chưa trả lời/);
});
