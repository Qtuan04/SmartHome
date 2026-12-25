import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { HomeCoach, habits } from '../src/home-coach.mjs';
import { handleHomeMessage } from '../src/xiaozhi-home.mjs';

test('voice context, learned names, multi-output validation and profile restore', async t => {
  const dir = mkdtempSync(join(tmpdir(), 'voice-'));
  t.after(() => rmSync(dir, { recursive: true }));
  const calls = [];
  const bridge = {
    coach: new HomeCoach(join(dir, 'coach.json'), { device: 'test' }),
    snapshot: () => ({ online:true, temp_c:32, fan:'OFF', fire:'NORMAL', gas:'NORMAL' }),
    setFan: (value,speed) => calls.push(['fan', value,speed]),
    setLight: value => calls.push(['room',value]),
    setPorchLight: value => calls.push(['porch',value]),
    setDoor: value => calls.push(['door',value]),
  };
  const context = {profile:'a'};
  const ask = message => handleHomeMessage(message, bridge, {context});
  await ask('Tôi thích quạt mức 1');
  assert.match(await ask('Lần sau nghe đèn vườn thì hiểu là đèn sân nhé'), /Đã nhớ/);
  bridge.coach.restoreMemory('b',bridge.coach.memory('a'));
  context.profile = 'b';
  assert.match(await ask('Nóng quá trời'), /mức 1/);
  await ask('Ừ bật đi');
  await ask('Bật đèn vườn');
  assert.deepEqual(calls.splice(0), [['fan','on',215],['porch','on']]);
  await ask('Tôi đi chơi đây, tắt quạt, tắt đèn trong nhà và mở cửa giúp tôi');
  assert.deepEqual(calls.splice(0), [['fan','off',undefined],['room','off'],['door','open']]);
  await ask('Tắt quạt và mở cửa gì đó');
  await ask('Đừng mở cửa và bật đèn');
  await ask('Nóng quá');
  await ask('Nhiệt độ hiện tại?');
  await ask('Ừ');
  assert.deepEqual(calls, []);
});

test('fan rules require confirmation and fresh telemetry, preferences persist per profile', async t => {
  const dir = mkdtempSync(join(tmpdir(), 'coach-'));
  t.after(() => rmSync(dir, { recursive:true }));
  const load = () => new HomeCoach(join(dir,'coach.json'), { device:'test' });
  const calls = [];
  const state = { online:true, fan:'OFF', gas:'NORMAL', fire:'NORMAL', temp_c:33 };
  const bridge = { coach:load(), snapshot:()=>state, setFan:(...args)=>calls.push(args) };
  const context = { profile:'one' };
  const ask = text => handleHomeMessage(text,bridge,{context});
  await ask('Tôi thích quạt mức 1');
  bridge.coach = load();
  await ask('Bật quạt');
  assert.deepEqual(calls.pop(), ['on',215]);
  context.profile = 'two';
  assert.match(await ask('Tôi thích quạt mức mấy?'), /Chưa lưu/);
  assert.match(await ask('Gợi ý'), /33/);
  assert.match(await ask('Chẩn đoán'), /hum_pct/);
  await ask('Khi nhiệt độ vượt 32°C thì bật quạt');
  await bridge.coach.tick(bridge);
  assert.equal(calls.length,0);
  assert.match(await ask('Xác nhận quy tắc'), /Đã lưu/);
  state.gas = 'DETECTED';
  await bridge.coach.tick(bridge);
  assert.equal(calls.length,0);
  state.gas = 'NORMAL';
  await bridge.coach.tick(bridge);
  await bridge.coach.tick(bridge);
  assert.deepEqual(calls,[['on',235]]);
  assert.match(await ask('Vì sao quạt tự bật?'), /33°C vượt 32°C/);
});

test('habits count distinct local days with observed transitions', async () => {
  const rows = [];
  for (const day of [1,2,3]) {
    for (const state of [false,true,true]) {
      rows.push({entity:'fan', state, occurred_at:new Date(Date.UTC(2026,11,day,11,0,rows.length)).toISOString()});
    }
  }
  assert.match(await habits({request:async()=>({json:()=>rows})}), /18h vào 3 ngày/);
});
