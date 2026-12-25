import test from 'node:test';
import assert from 'node:assert/strict';
import { conversationalReply, readVoiceQuestion, resolveVoiceQuestion } from '../src/xiaozhi-voice.mjs';
import { groupedOutputRequest, handleHomeMessage } from '../src/xiaozhi-home.mjs';
import { createXiaozhiHandler } from '../src/xiaozhi.mjs';

test('the full voice command applies one action to both explicit outputs', async () => {
  const message = 'Bật đèn trong nhà và quạt cho tôi đi';
  const calls = [];
  const bridge = {
    setLight: state => calls.push(['light', state]),
    setFan: state => calls.push(['fan', state]),
  };
  assert.equal(groupedOutputRequest(message), true);
  assert.equal(groupedOutputRequest('Bật đèn và quạt được không?'), false);
  assert.equal(groupedOutputRequest('Bật đèn nhưng đừng bật quạt'), false);
  assert.equal(groupedOutputRequest('Bật đèn và quạt sau 1 phút'), false);
  const reply = await handleHomeMessage(message, bridge, {context: {smart: {subject: 'fan'}}});
  assert.deepEqual(calls, [['light', 'on'], ['fan', 'on']]);
  assert.match(reply, /đã bật đèn phòng.*\s+.*đã bật quạt/);
});

test('a cloud request for one output does not replay a locally handled voice turn', async () => {
  const turn = Promise.withResolvers();
  const calls = [];
  const handler = createXiaozhiHandler({setLight: state => calls.push(state)}, true, {
    voiceOutputTurn: () => turn.promise,
  });
  const result = handler({jsonrpc:'2.0', id:1, method:'tools/call', params:{
    name:'iothome_home_request', arguments:{message:'Bật đèn phòng'},
  }});
  turn.resolve('Đã bật đèn phòng và quạt.');
  assert.equal((await result).result.content[0].text, 'Đã bật đèn phòng và quạt.');
  assert.deepEqual(calls, []);
});

test('spoken summaries combine readings and retain alerts and offline status', () => {
  const report = conversationalReply('Nhiệt độ: 33,5 °C\nĐộ ẩm: 79 %\nKhí gas: đang phát hiện khí gas');
  assert.match(report, /^Cảnh báo!/);
  assert.match(report, /33,5 °C, độ ẩm là 79 %/);
  const stale = conversationalReply('Nhiệt độ: chưa có dữ liệu mới\nESP32: chưa nhận được bản tin mới\nBản ghi gần nhất lúc 12:05:00 19/12/2026 có nhiệt độ 30°C.');
  assert.match(stale, /chưa nhận được dữ liệu mới.*12:05 ngày 19\/12\/2026.*30°C/);
});
import { spokenVietnamese } from '../src/xiaozhi-text.mjs';

test('spoken sensor readings preserve decimals and Vietnamese units', () => {
  assert.equal(spokenVietnamese('Nhiệt độ: 33,5 °C\nĐộ ẩm: 79.4 %'),
    'Nhiệt độ: 33 phẩy 5 độ xê. Độ ẩm: 79 phẩy 4 phần trăm');
});

test('local acoustic evidence recovers only read-only questions', () => {
  const words = 'độ ẩm hiện tại là bao nhiêu'.split(' ');
  assert.match(resolveVoiceQuestion('Cô không tin tay là bao nhiêu', words), /Độ ẩm/);
  assert.match(resolveVoiceQuestion('Nhiệt bố chân yêu', ['độ','trong','nhà','nhiêu']), /Nhiệt độ/);
  assert.match(resolveVoiceQuestion('Bao tạo kinh chăm bội nha', ['cáo','tình','trạng','ngôi']), /Báo cáo/);
  for (const input of ['Đừng mở cửa', 'Bật quạt', 'Nhiệt độ hôm qua', 'Tắt đèn']) {
    assert.equal(resolveVoiceQuestion(input, words), input);
  }
  assert.equal(resolveVoiceQuestion('Xin chào', ['ẩm','hiện']), 'Xin chào');
});

test('voice reads the house and follows up without duplicating MCP commands', async () => {
  const context = {};
  const calls = [];
  const bridge = {
    snapshot: () => ({ online:true, temp_c:28, hum_pct:65, porch_light:'ON' }),
    setPorchLight: value => calls.push(value),
    setDoor: value => calls.push(value),
  };
  const ask = text => readVoiceQuestion(text, bridge, null, context);
  assert.match(await ask('Cho tôi xem dữ liệu trong nhà'), /Nhiệt độ: 28/);
  assert.match(await ask('Nhà tôi có gì?'), /Độ ẩm: 65/);
  assert.match(await ask('Đèn xăng đang bật không?'), /Đèn sân: đang bật/);
  assert.equal(await ask('Bật đèn sân'), null);
  assert.equal(await ask('Mở cửa'), null);
  assert.equal(await ask('Xin chào'), 'Chào bạn! Mình có thể giúp gì cho bạn?');
  assert.equal(await ask('Chọn lựa những yếu tố'), null);
  assert.deepEqual(calls, []);
});
