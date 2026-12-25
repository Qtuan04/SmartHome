import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { smartAnswer } from '../src/smart-assistant.mjs';
import { conversationalReply, readVoiceQuestion } from '../src/xiaozhi-voice.mjs';
import { handleHomeMessage } from '../src/xiaozhi-home.mjs';
import { HomeData } from '../src/home-data.mjs';
import { CommandLog } from '../src/command-log.mjs';
import { DEVICE, L, fakeSupabase, offlineDiagnostics, onlineDiagnostics } from './fake-supabase.mjs';

const NOW = new Date(L(19, 20, 0));          // 20:00 ngày 19/12/2026 giờ Việt Nam

function setup({ diag = onlineDiagnostics(NOW.getTime()), down = false, commandLog, extra = {} } = {}) {
  const calls = [];
  const reader = { url: 'https://demo.supabase.co', key: 'anon', device: DEVICE,
    fetcher: fakeSupabase({ now: NOW.getTime(), down, calls }) };
  const historyReader = { ...reader, smart: new HomeData(reader, { commandLog }) };
  const bridge = { diagnostics: () => diag, snapshot: () => diag?.values ?? {}, commandLog, ...extra };
  const context = {};
  const ask = message => handleHomeMessage(message, bridge, { historyReader, now: NOW, context });
  return { ask, bridge, historyReader, context, calls };
}

test('voice follows the switch from temperature to monthly light usage', async () => {
  const { bridge, historyReader, context } = setup();
  const talk = async message => conversationalReply(await readVoiceQuestion(message, bridge, historyReader, context));
  assert.doesNotMatch(await talk('Nhiệt độ cao nhất tháng này là bao nhiêu?'), /Lưu ý/);
  assert.match(await talk('Tháng này bật đèn'), /đèn phòng/i);
  const comparison = await talk('So với tháng trước thì sao?');
  assert.match(comparison, /đèn phòng.*tháng này.*tháng trước/i);
  assert.doesNotMatch(comparison, /nhiệt độ|Lưu ý/i);
});

test('spoken climate comparisons, abbreviated periods, gas and last light change', async () => {
  const { ask } = setup();
  const comparison = conversationalReply(await ask('Nhiệt độ độ ẩm ngày hôm nay so với ngày hôm qua thì như thế nào?'));
  assert.match(comparison, /Nhiệt độ trung bình: hôm nay .*hôm qua/);
  assert.match(comparison, /Độ ẩm trung bình: hôm nay 65%; hôm qua 70%.*5 điểm phần trăm/);
  const peak = await ask('Nhiệt độ cao nhất trong tháng này là bao nhiêu?');
  assert.match(peak, /Nhiệt độ cao nhất tháng này/);
  assert.equal(await ask('Trong tháng này'), peak);
  assert.match(await ask('Cảnh báo cháy với khí ghe ấy'), /lửa.*khí gas/s);
  const gas = conversationalReply(await ask('Cho tôi hỏi ngày hôm nay rò rỉ khí ghe bao nhiêu lần?'));
  assert.match(gas, /2 đợt cảnh báo rò rỉ khí gas/);
  assert.equal(gas.match(/18:00:00/g)?.length, 1);
  const question = 'Cho tôi biết lần cuối cùng tôi tắt đèn là là mấy giờ?';
  assert.match(await ask(question), /Không tìm thấy lần tắt đèn phòng/);
  const { ask: askWithEvent, historyReader } = setup();
  historyReader.smart.lastDeviceEvent = async (device, action) => {
    assert.equal(device, 'light');
    assert.equal(action, 'off');
    return { at: L(19, 19, 49) };
  };
  assert.match(await askWithEvent(question), /đèn phòng được tắt là 19:49 hôm nay/);
});

test('live readings answer only what was asked, concisely', async () => {
  const { ask } = setup();
  assert.equal(await ask('Nhiệt độ bao nhiêu?'), 'Nhiệt độ trong nhà hiện là 27,5°C.');
  assert.equal(await ask('độ ẩm trong phòng thế nào'), 'Độ ẩm trong nhà hiện là 65%.');
  const both = await ask('nhiệt độ với độ ẩm bây giờ');
  assert.match(both, /nhiệt độ 27,5°C, độ ẩm 65%/);
  assert.doesNotMatch(both, /ánh sáng|Quạt|gas/i);
  assert.match(await ask('quạt đang chạy không'), /^Quạt đang bật, mức mạnh\.$/);
  assert.match(await ask('đèn phòng với đèn sân thế nào'), /Đèn phòng đang tắt, đèn sân đang bật/);
});

test('offline ESP32 and failed sensors are reported as such, never as current values', async () => {
  const last = { temp_c: { value: 33.5, at: L(19, 19, 59, 35) }, hum_pct: { value: 77.1, at: L(19, 19, 59, 35) },
    fan: { value: 'OFF', at: L(19, 19, 59, 35) } };
  const offline = setup({ diag: offlineDiagnostics(L(19, 19, 59, 35), last) });
  const reply = await offline.ask('nhiệt độ bao nhiêu');
  assert.match(reply, /ESP32 đang mất kết nối: bản tin cuối lúc 19:59 hôm nay \(25 giây trước\)/);
  assert.match(reply, /Giá trị ghi nhận cuối cùng: nhiệt độ 33,5°C lúc 19:59 hôm nay\. Đây không phải số liệu hiện tại\./);
  assert.match(await offline.ask('quạt đang bật không'), /Trạng thái cuối cùng ghi nhận: quạt tắt.*chưa xác định/);
  const broker = setup({ diag: { ...offlineDiagnostics(null), mqtt_connected: false } });
  assert.match(await broker.ask('độ ẩm bao nhiêu'), /mất kết nối tới MQTT broker/);
  const failed = setup({ diag: { ...onlineDiagnostics(NOW.getTime(), { temp_c: null, hum_pct: null }), sensors: { dht: { status: 'FAIL' } } } });
  const sensor = await failed.ask('nhiệt độ hiện tại');
  assert.match(sensor, /ESP32 vẫn kết nối nhưng chưa gửi giá trị nhiệt độ hợp lệ.*cảm biến báo lỗi đọc/);
  assert.match(sensor, /Giá trị cuối: 27,4°C lúc 19:59 hôm nay/);   // newest stored DHT row in Supabase
});

test('statistics return the requested aggregate with the time it was recorded', async () => {
  const { ask } = setup();
  const max = await ask('Nhiệt độ cao nhất hôm qua là bao nhiêu?');
  assert.equal(max, 'Nhiệt độ cao nhất hôm qua là 30°C, ghi nhận lúc 14:00.');
  assert.equal(await ask('nhiệt độ thấp nhất hôm qua'), 'Nhiệt độ thấp nhất hôm qua là 21,6°C, ghi nhận lúc 00:00.');
  const two = await ask('nhiệt độ trung bình và cao nhất hôm qua');
  assert.match(two, /^Hôm qua, nhiệt độ trung bình [\d,]+°C; cao nhất 30°C lúc 14:00\.$/);
  const multi = await ask('nhiệt độ và độ ẩm trung bình hôm qua');
  assert.match(multi, /Nhiệt độ trung bình hôm qua là [\d,]+°C\.\nĐộ ẩm trung bình hôm qua là 70%\./);
  const today = await ask('hôm nay nóng không');
  assert.match(today, /^Nhiệt độ trong nhà hiện là 27,5°C, mức dễ chịu\.\nHôm nay, nhiệt độ thấp nhất 22,6°C lúc 00:00; cao nhất 31°C lúc 14:00\./);
  assert.match(await ask('nhiệt độ tuần này'), /Tuần này, nhiệt độ trung bình .*thấp nhất 21,6°C lúc 00:00 hôm qua; cao nhất 31°C lúc 14:00 hôm nay/);
  assert.match(await ask('nhiệt độ hôm nay tăng hay giảm'), /nhiệt độ (tăng|giảm) .* từ 22,6°C lúc 00:00/);
});

test('comparisons compute the exact difference in both directions', async () => {
  const { ask } = setup();
  const reply = await ask('So sánh nhiệt độ trung bình hôm nay với hôm qua');
  assert.match(reply, /^Nhiệt độ trung bình: hôm nay ([\d,]+)°C; hôm qua ([\d,]+)°C\. Hôm nay (cao|thấp) hơn hôm qua [\d,]+°C \([+−][\d,]+%\)\./);
  const max = await ask('nhiệt độ cao nhất hôm nay so với hôm qua');
  assert.match(max, /hôm nay 31°C \(lúc 14:00\); hôm qua 30°C \(lúc 14:00\)\. Hôm nay cao hơn hôm qua 1°C \(\+3,3%\)/);
  const humidity = await ask('độ ẩm hôm qua và hôm nay khác nhau thế nào');
  assert.match(humidity, /hôm qua 70%; hôm nay 65%\. Hôm qua cao hơn hôm nay 5% \(\+7,7%\)/);
  const auto = await ask('độ ẩm hôm nay so với hôm qua');
  assert.match(auto, /Hôm nay thấp hơn hôm qua 5% \(−7,1%\)/);
  assert.match(await ask('nhiệt độ hôm kia và hôm qua'), /hôm kia không có dữ liệu; hôm qua [\d,]+°C/);
});

test('follow-up questions keep subject, period and aggregate across the conversation', async () => {
  const { ask } = setup();
  assert.match(await ask('nhiệt độ trung bình hôm qua'), /^Nhiệt độ trung bình hôm qua là/);
  assert.match(await ask('còn hôm nay?'), /^Nhiệt độ trung bình hôm nay là/);
  assert.match(await ask('thế còn độ ẩm'), /^Độ ẩm trung bình hôm nay là 65%\./);
  assert.match(await ask('cao nhất thì sao'), /^Độ ẩm cao nhất hôm nay là 65%, ghi nhận lúc/);
  assert.match(await ask('trong tuần này'), /^Độ ẩm cao nhất tuần này là 70%, ghi nhận lúc 00:00 hôm qua\./);
  assert.match(await ask('bây giờ thì sao'), /^Độ ẩm trong nhà hiện là 65%\./);
  assert.match(await ask('thế còn quạt'), /^Quạt đang bật, mức mạnh\./);
});

test('typos, abbreviations and speech errors are understood', async () => {
  const { ask } = setup();
  assert.match(await ask('nd hqua max'), /^Nhiệt độ cao nhất hôm qua là 30°C/);
  assert.match(await ask('nhieet đọ hum qua cao nhất'), /hôm qua là 30°C/);
  assert.match(await ask('đồ ẩm bnhieu'), /^Độ ẩm trong nhà hiện là 65%\./);
  assert.match(await ask('qaut dangg chay ko'), /^Quạt đang bật/);
  assert.match(await ask('Nhiệt độ tb 3 ngày qua'), /^Nhiệt độ trung bình 3 ngày qua là/);
  assert.match(await ask('nhiệt độ trung bình từ 18/12 đến 19/12'), /từ hôm qua đến hôm nay là/);
  assert.match(await ask('nhiệt độ cao nhất chiều hôm qua'), /chiều hôm qua là 30°C, ghi nhận lúc 14:00/);
  assert.match(await ask('nhiệt độ cao nhất từ 8h đến 10h hôm qua'), /cao nhất 8h–10h hôm qua là 27,6°C, ghi nhận lúc 09:59/);
});

test('device history: last on/off, count and total running time', async () => {
  const { ask } = setup();
  assert.equal(await ask('Lần cuối bật quạt lúc nào?'),
    'Lần gần nhất quạt được bật là 19:00 hôm nay.');
  assert.match(await ask('quạt tắt lần gần nhất khi nào'), /quạt được tắt là 19:30 hôm nay/);
  assert.match(await ask('Hôm nay quạt bật mấy lần?'), /^Hôm nay, quạt được bật 1 lần \(dữ liệu trạng thái phủ khoảng \d+% thời gian/);
  assert.match(await ask('quạt chạy bao lâu hôm qua'), /^Hôm qua, quạt tổng thời gian bật 1 giờ/);
  assert.match(await ask('quạt hôm qua và hôm nay chạy bao lâu'), /Quạt: hôm qua 1 giờ.*hôm nay 30 phút.*Hôm qua nhiều hơn hôm nay 30 phút/);
  assert.match(await ask('lần cuối bật đèn sân'), /Không tìm thấy lần bật đèn sân nào trong 90 ngày/);
  assert.equal(await ask('tháng 1 quạt chạy bao lâu'), 'Không có dữ liệu về quạt tháng 1/2026.');
});

test('alerts count real episodes with start, end and duration instead of sensor rows', async () => {
  const { ask } = setup();
  const gas = await ask('Hôm nay có mấy lần cảnh báo gas?');
  assert.match(gas, /^Hôm nay có 2 đợt cảnh báo rò rỉ khí gas, tổng thời gian khoảng 1 phút 30 giây\./);
  assert.match(gas, /• bắt đầu 16:50:00 hôm nay, kết thúc 16:51:05 \(kéo dài 1 phút 5 giây\)/);
  assert.match(gas, /• bắt đầu 18:00:00 hôm nay, kết thúc 18:00:25 \(kéo dài 25 giây\)/);
  assert.equal(await ask('lần cảnh báo cháy gần nhất'), 'Cảnh báo cháy gần nhất: bắt đầu 10:00:00 hôm qua, kết thúc 10:00:15 (kéo dài 15 giây).');
  assert.match(await ask('có cảnh báo cháy không'), /^Hiện không phát hiện lửa\. Lần cảnh báo cháy gần nhất: bắt đầu 10:00:00 hôm qua/);
  assert.match(await ask('hôm nay có báo động cửa không'), /1 đợt báo động cửa.*17:00:00.*17:02:00 \(kéo dài 2 phút\)/);
  assert.equal(await ask('tháng 3 có rò rỉ gas không'), 'Không có dữ liệu cảm biến khí gas tháng 3/2026.');
  assert.equal(await ask('tháng 3 rò rỉ gas bao nhiêu lần'), 'Không có dữ liệu cảm biến khí gas tháng 3/2026.');
  assert.match(await ask('hôm qua có rò rỉ khí gas không'), /^Không có đợt cảnh báo rò rỉ khí gas nào hôm qua/);
  assert.match(await ask('số lần cảnh báo gas hôm nay so với hôm qua'), /hôm nay 2 đợt; hôm qua 0 đợt\. Hôm nay nhiều hơn 2 đợt/);
});

test('home safety summary uses sensors, freshness and connection; missing data is never safe', async () => {
  const ok = await setup().ask('Nhà mình có an toàn không?');
  assert.match(ok, /^Hiện nhà an toàn: không phát hiện khí gas hay lửa, không có báo động cửa \(dữ liệu cập nhật 3 giây trước\)\. Cửa đang đóng\./);
  assert.match(ok, /Hôm nay đã ghi nhận 2 đợt cảnh báo rò rỉ khí gas \(gần nhất 18:00\), 1 lần báo động cửa\./);
  const offline = await setup({ diag: offlineDiagnostics(L(19, 19, 0), { gas: { value: 'NORMAL', at: L(19, 19) } }) }).ask('nhà có an toàn không');
  assert.match(offline, /^Chưa thể xác nhận nhà an toàn\. ESP32 đang mất kết nối: bản tin cuối lúc 19:00 hôm nay \(1 giờ trước\)/);
  assert.match(offline, /Mất kết nối không đồng nghĩa với an toàn/);
  assert.doesNotMatch(offline, /Hiện nhà an toàn/);
  const missing = await setup({ diag: onlineDiagnostics(NOW.getTime(), { gas: null }) }).ask('kiểm tra an ninh trong nhà');
  assert.match(missing, /^Chưa đủ dữ liệu để kết luận an toàn: thiếu dữ liệu mới từ cảm biến khí gas/);
  const danger = await setup({ diag: onlineDiagnostics(NOW.getTime(), { fire: 'DETECTED' }) }).ask('nhà có sao không');
  assert.match(danger, /^CẢNH BÁO: đang phát hiện lửa!/);
});

test('indoor questions are never treated as outdoor weather; real weather questions are left to the general assistant', async () => {
  const { ask, historyReader, bridge } = setup();
  assert.match(await ask('trời hôm nay có nóng không'), /^Nhiệt độ trong nhà hiện là 27,5°C, mức dễ chịu\./);
  assert.match(await ask('độ ẩm hôm nay'), /Độ ẩm trong nhà hiện là 65%\.\nHôm nay, độ ẩm thấp nhất 65%/);
  assert.equal(await smartAnswer({ message: 'Thời tiết Hà Nội hôm nay thế nào?', bridge, historyReader, now: NOW }), null);
  assert.equal(await smartAnswer({ message: 'ngoài trời có mưa không', bridge, historyReader, now: NOW }), null);
  assert.match(await ask('nhiệt độ ngày mai'), /không có dự báo cho tương lai/);
  assert.equal(await smartAnswer({ message: 'Bạn ơi kể chuyện cười đi', bridge, historyReader, now: NOW }), null);
  assert.equal(await smartAnswer({ message: 'hôm nay ăn gà rán nhé', bridge, historyReader, now: NOW }), null);
  assert.equal(await smartAnswer({ message: 'từ nhà đến trường bao xa', bridge, historyReader, now: NOW }), null);
});

test('multi-intent requests run the confirmed command and answer the question', async () => {
  const commands = [];
  const { ask } = setup({ extra: { async setFan(state, speed) { commands.push([state, speed]); } } });
  const reply = await ask('Bật quạt và cho mình biết nhiệt độ');
  assert.match(reply, /^ESP32 xác nhận đã bật quạt mức mạnh\.\nNhiệt độ trong nhà hiện là 27,5°C\.$/);
  assert.deepEqual(commands, [['on', 255]]);
  const failing = setup({ extra: { async setFan() { throw new Error('ESP32 đang mất kết nối (bản tin cuối lúc 19:59) nên lệnh chưa được gửi.'); } } });
  assert.match(await failing.ask('tắt quạt rồi xem độ ẩm'), /^Lệnh quạt: ESP32 đang mất kết nối.*chưa được gửi\.\nĐộ ẩm trong nhà hiện là 65%\./);
});

test('follow-up commands target the device the conversation is about', async () => {
  const calls = [];
  const { ask } = setup({ extra: { async setFan(state) { calls.push(state); } } });
  await ask('quạt đang chạy không');
  assert.match(await ask('tắt đi'), /ESP32 xác nhận đã tắt quạt/);
  assert.deepEqual(calls, ['off']);
});

test('door history, connection and invalid dates', async () => {
  const { ask } = setup();
  assert.equal(await ask('lần cuối mở cửa lúc nào'), 'Lần mở cửa gần nhất là 18:04 hôm nay qua ứng dụng.');
  assert.match(await ask('hôm nay cửa mở mấy lần'), /^Hôm nay, cửa được mở 1 lần \(RFID 0, ứng dụng 1\), 1 lần báo động\./);
  assert.match(await ask('cửa đang mở hay đóng'), /^Cửa đang đóng, không có báo động\.$/);
  assert.match(await ask('esp32 còn kết nối không'), /^ESP32 đang kết nối bình thường, bản tin gần nhất 3 giây trước\./);
  assert.match(await ask('nhiệt độ ngày 31/11'), /không hợp lệ/);
});

test('Supabase failures are explained instead of reported as missing data', async () => {
  const { ask } = setup({ down: true });
  assert.match(await ask('nhiệt độ trung bình hôm qua'), /Chưa truy vấn được Supabase/);
  assert.match(await ask('nhiệt độ bao nhiêu'), /hiện là 27,5°C/);   // live data does not need Supabase
});

test('command log records source, send time and ESP32 confirmation, and answers questions about it', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'cmdlog-'));
  const log = new CommandLog({ file: join(dir, 'log.json'), device: DEVICE });
  log.record({ request_id: 'a', source: 'chat', target: 'fan', action: 'on', status: 'sent', sent_at: new Date(L(19, 19, 0, 0)).toISOString() });
  log.record({ request_id: 'a', source: 'chat', target: 'fan', action: 'on', status: 'confirmed', sent_at: new Date(L(19, 19, 0, 0)).toISOString(), confirmed_at: new Date(L(19, 19, 0, 1)).toISOString() });
  log.record({ request_id: 'b', source: 'xiaozhi-voice', target: 'light', action: 'off', status: 'timeout', sent_at: new Date(L(19, 19, 40)).toISOString(), error: 'x' });
  assert.equal(new CommandLog({ file: join(dir, 'log.json') }).entries.length, 2);   // persisted, deduplicated
  const { ask } = setup({ commandLog: log });
  assert.match(await ask('lệnh điều khiển gần nhất'), /tắt đèn phòng lúc 19:40:00 hôm nay qua giọng nói Xiaozhi — đã gửi nhưng ESP32 không xác nhận, kết quả chưa rõ/);
  assert.match(await ask('ai bật quạt'), /^Lệnh gần nhất: bật quạt lúc 19:00:00 hôm nay qua khung chat trợ lý — ESP32 xác nhận lúc 19:00:01\.$/);
  assert.equal(await ask('Lần cuối bật quạt lúc nào?'), 'Lần gần nhất quạt được bật là 19:00 hôm nay.');
});

test('independent clauses, inherited action and door access questions', async () => {
  const { ask } = setup();
  const reply = await ask('nhiệt độ hôm nay và số lần bật quạt hôm qua');
  assert.match(reply, /Hôm nay, nhiệt độ thấp nhất 22,6°C lúc 00:00; cao nhất 31°C lúc 14:00\./);
  assert.match(reply, /\nHôm qua, quạt được bật 1 lần/);
  assert.match(await ask('lần cuối tắt đèn phòng'), /Không tìm thấy lần tắt đèn phòng/);
  assert.match(await ask('thế còn quạt'), /^Lần gần nhất quạt được tắt là 19:30 hôm nay\./);
  assert.match(await ask('hôm nay có ai mở cửa không'), /^Hôm nay, cửa được mở 1 lần/);
  assert.match(await ask('nhà mình thế nào'), /Đèn phòng đang tắt; quạt đang bật, mức mạnh; đèn sân đang bật\.\nKhông phát hiện khí gas hay lửa; cửa đang đóng\./);
});

test('issues found in a real chat session: polite requests, natural commands, door close, speech aliases', async () => {
  const calls = [];
  const { ask } = setup({ extra: {
    async setFan(state, speed) { calls.push(['fan', state, speed]); },
    async setLight(state) { calls.push(['light', state]); },
  } });
  assert.equal(await ask('Bạn có thể bật quạt với đèn trong nhà cho tôi được không?'),
    'Bạn muốn mình bật đèn phòng và quạt ngay bây giờ? Trả lời “có” để thực hiện.');
  assert.deepEqual(calls, []);                                   // a question never actuates by itself
  assert.match(await ask('Có'), /ESP32 xác nhận đã bật đèn phòng\.\nESP32 xác nhận đã bật quạt mức mạnh\./);
  assert.match(await ask('Tôi muốn bật đèn phòng với quạt'), /đã bật đèn phòng[\s\S]*đã bật quạt/);
  assert.match(await ask('Tắt quạt luôn'), /ESP32 xác nhận đã tắt quạt\./);
  assert.match(await ask('Bật đèn với quạt trong nhà'), /đã bật đèn phòng[\s\S]*đã bật quạt/);
  assert.equal(calls.length, 7);
  await ask('Có');                                               // no pending request → nothing is executed again
  assert.equal(calls.length, 7);
  assert.match(await ask('Điểm xăng thì sao?'), /^Đèn sân đang bật\.$/);
  assert.equal(await ask('Cho tôi biết lần đóng cửa gần nhất là khi nào?'), 'Lần đóng cửa gần nhất là 18:04 hôm nay.');
  assert.equal(await ask('Còn mở cửa thì sao?'), 'Lần mở cửa gần nhất là 18:04 hôm nay qua ứng dụng.');
  assert.equal(await ask('Cho tôi biết lần đóng cửa'), 'Lần đóng cửa gần nhất là 18:04 hôm nay.');
  const both = await ask('Cho tôi biết nhiệt độ độ ẩm cao nhất trong tuần này');
  assert.equal((both.match(/Lưu ý/g) ?? []).length, 1);
  assert.match(both, /^Nhiệt độ cao nhất tuần này là 31°C.*\nĐộ ẩm cao nhất tuần này là 70%/);
});

test('Compares live temperature with the requested monthly average in both chat flows', async () => {
  const { ask, bridge, historyReader } = setup();
  historyReader.smart.sensorStats = async (range, metric) => {
    assert.equal(metric, 'temp');
    assert.equal(range.label, 'tháng này');
    return { samples: 8, avg: 31.1, firstAt: range.start, lastAt: range.end };
  };
  const message = 'so với nhiệt độ trung bình tháng này thì như nào';
  const previousMessage = 'nhiệt độ nhà hiện tại là bao nhiêu';
  await ask(previousMessage);
  const followup = await ask(message);
  assert.match(followup, /27,5°C, thấp hơn 3,6°C so với mức trung bình tháng này \(31,1°C\)/);
  assert.equal(await smartAnswer({ message, previousMessage, bridge, historyReader, now: NOW }), followup);
});

test('Flutter follow-ups reuse the previous climate subject, aggregate and comparison period', async () => {
  const { bridge, historyReader } = setup();
  const read = (previousMessage, message) => smartAnswer({ previousMessage, message, bridge, historyReader, now: NOW });
  assert.match(await read('Nhiệt độ cao nhất hôm nay', 'Còn hôm qua thì sao?'), /Nhiệt độ cao nhất hôm qua/);
  assert.match(await read('Độ ẩm trung bình tuần này', 'Còn tháng này?'), /Độ ẩm trung bình tháng này/);
  assert.match(await read('Nhiệt độ trung bình tháng này', 'So với tháng trước thì sao?'),
    /Nhiệt độ trung bình.*tháng này.*tháng trước/);
  assert.match(await read('Nhiệt độ hiện tại', 'Thấp hơn mức trung bình tháng này bao nhiêu?'),
    /Nhiệt độ hiện tại.*mức trung bình tháng này/);
});

test('short Vietnamese greetings and the chòa typo get a single local reply', async () => {
  for (const message of ['chòa bạn', 'Chào bạn!', 'Xin chào Xiaozhi']) {
    assert.equal(await smartAnswer({ message }), 'Chào bạn! Mình có thể giúp gì cho bạn?');
  }
});
