import test from 'node:test';
import assert from 'node:assert/strict';
import { handleHomeMessage } from '../src/xiaozhi-home.mjs';
import { classifyHomeIntent } from '../src/home-intents.mjs';

test('trained classifier identifies held-out Vietnamese phrases', () => {
  const heldOut = {
    control: ['mở đèn hiên giúp tôi', 'tắt quạt đi nhé', 'hãy bật đèn chính'],
    live: ['trong phòng bao nhiêu độ', 'độ ẩm lúc này là mấy', 'cửa hiện tại đóng chưa'],
    history: ['quạt đã chạy mấy phút hôm qua', 'thống kê đèn sân tháng này', 'kiểm tra nhật ký ra vào hôm qua'],
    other: ['một ngày có mấy giờ', 'kể một câu chuyện vui', 'chúc bạn buổi tối vui'],
  };
  for (const [label, phrases] of Object.entries(heldOut)) {
    for (const phrase of phrases) assert.equal(classifyHomeIntent(phrase), label, phrase);
  }
});

test('Vietnamese home messages use current readings and explicit device commands', async () => {
  const commands = [];
  const bridge = {
    snapshot: () => ({ temp_c: 27.5 }),
    async setFan(state) { commands.push(state); },
  };
  assert.match(await handleHomeMessage('nhà của tuấn hiện tại bao nhiêu độ', bridge), /27,5 °C/);
  assert.match(await handleHomeMessage('bật quạt', bridge), /ESP32 xác nhận đã bật quạt/);
  assert.match(await handleHomeMessage('tắt quạt', bridge), /ESP32 xác nhận đã tắt quạt/);
  assert.match(await handleHomeMessage('Bạn có thể bật quạt không?', bridge), /nói rõ lệnh/);
  assert.match(await handleHomeMessage('Đừng bật quạt', bridge), /không gửi lệnh/);
  assert.equal(await handleHomeMessage('Bậc quả.', bridge), null);
  assert.deepEqual(commands, ['on', 'off']);
});

test('explicit door commands actuate while questions and sensor readings stay read-only', async () => {
  const commands = [];
  const bridge = {
    snapshot: () => ({ door_open: false, fire: 'DETECTED', gas: 'NORMAL' }),
    async setDoor(state) { commands.push(state); },
  };
  assert.match(await handleHomeMessage('Hãy mở cửa chính giúp tôi', bridge), /tín hiệu mở cửa/);
  assert.match(await handleHomeMessage('Đóng cửa ra vào nhé', bridge), /tín hiệu đóng cửa/);
  assert.match(await handleHomeMessage('Cửa đang mở hay đóng?', bridge), /Cửa: đang đóng/);
  assert.match(await handleHomeMessage('Đừng mở cửa', bridge), /không gửi lệnh/);
  await handleHomeMessage('Mở cửa?', bridge);
  await handleHomeMessage('Đóng cửa', bridge, { allowControl: false });
  assert.match(await handleHomeMessage('Có phát hiện lửa không?', bridge), /đang phát hiện lửa/);
  assert.match(await handleHomeMessage('Cảm biến khí gas có báo không?', bridge), /không phát hiện khí gas/);
  assert.deepEqual(commands, ['open', 'close']);
});

test('relative timers accept minutes and hours without switching devices immediately', async () => {
  const timers = [];
  const bridge = {
    snapshot: () => ({ fan: 'OFF', light: 'ON' }),
    async setTimer(...args) { timers.push(args); },
    async setFan() { assert.fail('Unexpected immediate fan command'); },
    async setLight() { assert.fail('Unexpected immediate light command'); },
  };
  assert.match(await handleHomeMessage('Tắt quạt sau 15 phút', bridge), /hẹn tắt quạt sau 15 phút/);
  assert.match(await handleHomeMessage('Hẹn giờ bật đèn sau 1 giờ 30 phút', bridge), /sau 1 giờ 30 phút/);
  assert.match(await handleHomeMessage('Hẹn giờ tắt quạt hai mươi lăm phút nữa nhé', bridge), /sau 25 phút/);
  assert.match(await handleHomeMessage('Tắt đèn sau sáu phút', bridge), /sau 6 phút/);
  assert.match(await handleHomeMessage('Bật quạt sau 25 giờ', bridge), /1 giây đến 24 giờ/);
  assert.match(await handleHomeMessage('Tắt quạt mười giây nữa', bridge), /sau 10 giây/);
  assert.match(await handleHomeMessage('Bật đèn sau 1 giây', bridge), /sau 1 giây/);
  assert.match(await handleHomeMessage('Tắt đèn sau 1 phút 20 giây', bridge), /sau 1 phút 20 giây/);
  assert.match(await handleHomeMessage('Tắt quạt sau 0 giây', bridge), /1 giây đến 24 giờ/);
  await handleHomeMessage('Đừng tắt quạt sau 10 phút', bridge);
  await handleHomeMessage('Bật đèn sau 10 phút?', bridge);
  await handleHomeMessage('Tắt đèn sau 5 phút', bridge, { allowControl: false });
  await handleHomeMessage('Tắt đèn sau phút', bridge);
  assert.deepEqual(timers, [
    ['fan', 'off', 900], ['light', 'on', 5400], ['fan', 'off', 1500], ['light', 'off', 360],
    ['fan', 'off', 10], ['light', 'on', 1], ['light', 'off', 80],
  ]);
  const context = {};
  await handleHomeMessage('Đèn phòng hiện giờ thế nào?', bridge, { context });
  assert.match(await handleHomeMessage('Còn hiện giờ thì sao?', bridge, { context }), /Đèn phòng: đang bật/);
});

test('conversational commands handle arrival and leading duration without guessing', async () => {
  const calls = [];
  const bridge = {
    snapshot: () => ({ door_open: false, fan: 'OFF' }),
    async setDoor(state) { calls.push(['door', state]); },
    async setTimer(...args) { calls.push(args); },
  };
  const context = {};
  assert.match(await handleHomeMessage('Tôi về nhà rồi mở cửa đi', bridge, { context }), /tín hiệu mở cửa/);
  assert.match(await handleHomeMessage('Còn quạt thì sao?', bridge, { context }), /Quạt: đang tắt/);
  assert.match(await handleHomeMessage('5 giây nữa bật đèn với quạt', bridge), /đèn phòng sau 5 giây[\s\S]*quạt sau 5 giây/);
  assert.match(await handleHomeMessage('5 giây nữa bật đèn múa quạt', bridge), /đèn phòng sau 5 giây[\s\S]*quạt sau 5 giây/);
  assert.match(await handleHomeMessage('5 giây nữa bật đèn mua quạt', bridge), /Chưa đặt được hẹn/);
  assert.match(await handleHomeMessage('Sau 10 giây thì tắt quạt đi', bridge), /tắt quạt sau 10 giây/);
  await handleHomeMessage('Nếu tôi về nhà rồi mở cửa đi', bridge);
  await handleHomeMessage('Tôi về nhà rồi mở cửa đi?', bridge);
  await handleHomeMessage('Tôi về nhà rồi đừng mở cửa', bridge);
  await handleHomeMessage('5 giây nữa bật đèn với quạt?', bridge);
  assert.deepEqual(calls, [
    ['door', 'open'], ['light', 'on', 5], ['fan', 'on', 5],
    ['light', 'on', 5], ['fan', 'on', 5], ['fan', 'off', 10],
  ]);
});

test('door requests from the conversation act directly with an explicit or known target', async () => {
  const moves = [];
  const bridge = { snapshot: () => ({ door_open: false }), async setDoor(action) { moves.push(action); } };
  const context = {};
  assert.match(await handleHomeMessage('Tôi về rồi mở cửa cho tôi', bridge, { context }), /tín hiệu mở cửa/);
  assert.match(await handleHomeMessage('Đóng lại đi', bridge, { context }), /tín hiệu đóng cửa/);
  assert.match(await handleHomeMessage('hội đóng cửa đi', bridge, { context }), /tín hiệu đóng cửa/);
  assert.match(await handleHomeMessage('tôi vô nhà rồi đóng cửa', bridge, { context }), /tín hiệu đóng cửa/);
  await handleHomeMessage('hỏi đóng cửa đi', bridge, { context });
  await handleHomeMessage('hội đóng cửa đi?', bridge, { context });
  await handleHomeMessage('Mở đi?', bridge, { context });
  await handleHomeMessage('Nếu tôi về rồi mở cửa cho tôi', bridge);
  assert.match(await handleHomeMessage('Tôi về rồi đừng mở cửa', bridge), /không gửi lệnh/);
  await handleHomeMessage('Mở đi', bridge, { context: {} });
  assert.deepEqual(moves, ['open', 'close', 'close', 'close']);
});

test('home overview and safety questions use fresh readings without issuing commands', async () => {
  const bridge = { snapshot: () => ({ online: true, door_open: false, door_alarm: true,
    gas: 'NORMAL', fire: 'DETECTED', temp_c: 27, fan: 'ON' }) };
  assert.match(await handleHomeMessage('trạng thái nhà của tôi hiện tại', bridge), /27 °C[\s\S]*Quạt: đang bật/);
  const context = {};
  const safety = await handleHomeMessage('trạng thái nhà của tôi hiện tại ví dụ là có an toàn hay không', bridge, { context });
  assert.match(safety, /không phát hiện khí gas[\s\S]*đang phát hiện lửa[\s\S]*đang báo động/);
  assert.equal(await handleHomeMessage('Còn hiện giờ thì sao?', bridge, { context }), safety);
  assert.match(await handleHomeMessage('Nhà mình an toàn không?', null), /chưa có dữ liệu mới[\s\S]*chưa nhận được bản tin mới/);
});

test('direct commands reuse the last confirmed devices without reading their state', async () => {
  const calls = [];
  const bridge = {
    snapshot() { assert.fail('A clear control command must not read a snapshot'); },
    async setFan(value) { calls.push(['fan', value]); },
    async setLight(value) { calls.push(['light', value]); },
    async setPorchLight(value) { calls.push(['porch', value]); },
  };
  const context = {};
  const ask = message => handleHomeMessage(message, bridge, { context });
  await ask('Bật quạt');
  assert.match(await ask('Tắt'), /đã tắt quạt/);
  await ask('Tắt đèn sân');
  assert.match(await ask('Bật lại'), /đã bật đèn sân/);
  await ask('Bật đèn và quạt');
  assert.match(await ask('Tắt cả hai đi'), /đã tắt đèn phòng[\s\S]*đã tắt quạt/);
  await ask('Tắt?');
  assert.deepEqual(calls, [
    ['fan', 'on'], ['fan', 'off'], ['porch', 'off'], ['porch', 'on'],
    ['light', 'on'], ['fan', 'on'], ['light', 'off'], ['fan', 'off'],
  ]);
});

test('history is read for the requested device and Vietnam calendar day', async () => {
  let requested;
  const reply = await handleHomeMessage('Quạt đã chạy mấy phút hôm qua?', null, {
    now: new Date('2026-12-01T19:30:00Z'),
    historyReader: {
      async read(query) {
        requested = query;
        return { range: { label: 'Ngày 1/12/2026' }, groups: {
          devices: { summary: [{ entity: 'fan', observed: true, on_count: 2, off_count: 2, on_seconds: 600 }] },
        } };
      },
    },
  });
  assert.deepEqual(requested, { group: 'devices', entity: 'fan', period: 'day', date: '2026-12-01' });
  assert.match(reply, /10 phút/);
});

test('an unconfirmed command returns the device error', async () => {
  const reply = await handleHomeMessage('bật quạt', {
    async setFan() { throw new Error('Chưa nhận được xác nhận.'); },
  });
  assert.equal(reply, 'Lệnh quạt: Chưa nhận được xác nhận.');
});

test('a chat resolves short follow-ups and clarification using its confirmed device', async () => {
  const actions = [];
  const bridge = { async setLight(state) { actions.push(state); } };
  const context = {};
  const ask = text => handleHomeMessage(text, bridge, { context });
  assert.match(await ask('Bật đi'), /thiết bị nào/);
  assert.match(await ask('đèn trong nhà á'), /đã bật đèn phòng/);
  assert.match(await ask('tắt đi'), /đã tắt đèn phòng/);
  assert.match(await handleHomeMessage('tắt đi', bridge, { context: {} }), /thiết bị nào/);
  assert.deepEqual(actions, ['on', 'off']);
});

test('natural requests distinguish current state from historical data', async () => {
  const calls = [];
  const bridge = {
    snapshot: () => ({ temp_c: 27, lux: 70, door_open: false }),
    async setFan(state) { calls.push(`fan:${state}`); },
    async setLight(state) { calls.push(`light:${state}`); },
    async setPorchLight(state) { calls.push(`porch:${state}`); },
  };
  const ask = text => handleHomeMessage(text, bridge);
  assert.match(await ask('Tuấn nhờ bật quạt hộ'), /đã bật quạt/);
  assert.match(await ask('Tắt ngay đèn phía trước'), /đã tắt đèn sân/);
  assert.match(await ask('Bật đèn phòng khách giùm mình'), /đã bật đèn phòng/);
  assert.match(await ask('Trong phòng nóng cỡ nào rồi'), /27 °C/);
  assert.match(await ask('Nhà lúc này có đủ sáng chứ'), /70 lux/);
  assert.match(await ask('Cửa ra vào đã đóng chưa'), /Cửa: đang đóng/);
  await ask('Nếu trời nóng thì bật quạt');
  await ask('Đừng tắt ngay đèn phía trước');
  assert.deepEqual(calls, ['fan:on', 'porch:off', 'light:on']);
});

test('history handles morning, RFID and a two-day climate comparison', async () => {
  const queries = [];
  const historyReader = { async read(query, options) {
    queries.push({ ...query, morning: options?.morning });
    const avg = query.date === '2026-12-01' ? 27 : 26;
    const stats = { min: avg, max: avg, avg };
    return { range: { label: query.date }, groups: query.group === 'climate' ? {
      climate: { samples: 4, temp: stats, humidity: stats },
    } : {} };
  } };
  const ask = text => handleHomeMessage(text, null, {
    historyReader, now: new Date('2026-12-01T07:00:00Z'),
  });
  await ask('Sáng nay quạt chạy được mấy phút');
  assert.equal(queries[0].morning, true);
  assert.equal(queries[0].entity, 'fan');
  await ask('Cho tôi số lần quẹt thẻ hôm qua');
  assert.equal(queries[1].group, 'access');
  const comparison = await ask('So sánh nhiệt độ hôm nay với hôm qua');
  assert.deepEqual(queries.slice(2).map(query => query.date), ['2026-11-30', '2026-12-01']);
  assert.match(comparison, /cao hơn 1\.0 °C/);
});

test('short follow-ups carry the latest unambiguous subject across history and live readings', async () => {
  const queries = [];
  const context = {};
  const bridge = { snapshot: () => ({ fan: 'OFF', hum_pct: 65 }) };
  const ask = message => handleHomeMessage(message, bridge, {
    context, now: new Date('2026-12-01T07:00:00Z'),
    historyReader: {
      async read(query) {
        queries.push(query);
        return { range: { label: query.date }, groups: {} };
      },
    },
  });
  await ask('Quạt hôm nay chạy bao lâu?');
  await ask('Còn hôm qua?');
  assert.match(await ask('Giờ sao rồi?'), /Quạt: đang tắt/);
  assert.match(await ask('Còn độ ẩm?'), /65 %/);
  await ask('30/11 thì sao?');
  assert.deepEqual(queries, [
    { group: 'devices', entity: 'fan', period: 'day', date: '2026-12-01' },
    { group: 'devices', entity: 'fan', period: 'day', date: '2026-11-30' },
    { group: 'climate', entity: 'all', period: 'day', date: '2026-11-30' },
  ]);
  await ask('Quạt và đèn sân đang bật không?');
  assert.match(await ask('Còn hôm qua?'), /thiết bị hoặc cảm biến nào/);
  assert.equal(queries.length, 3);
});

test('a topic change clears the target of a short device command', async () => {
  const actions = [];
  const bridge = {
    snapshot: () => ({ temp_c: 27, fan: 'OFF' }),
    async setFan(value) { actions.push(value); },
  };
  const context = {};
  const ask = message => handleHomeMessage(message, bridge, { context });
  assert.match(await ask('Quạt đang chạy không?'), /đang tắt/);
  assert.match(await ask('Bật nó đi'), /đã bật quạt/);
  await ask('Nhiệt độ bao nhiêu?');
  assert.match(await ask('Tắt nó đi'), /thiết bị nào/);
  assert.deepEqual(actions, ['on']);
});

test('historical follow-ups can swap devices or dates and reject invalid dates before Supabase', async () => {
  const queries = [];
  const context = {};
  const historyReader = { async read(query) {
    queries.push(query);
    return { range: { label: query.date }, groups: {} };
  } };
  const ask = message => handleHomeMessage(message, null, {
    context, historyReader, now: new Date('2026-11-30T19:15:00Z'),
  });
  await ask('Đèn sân đã bật mấy lần hôm qua?');
  await ask('Thế quạt thì sao?');
  await ask('Hôm kia thì thế nào?');
  assert.deepEqual(queries.map(({ entity, date }) => [entity, date]), [
    ['porch_light', '2026-11-30'], ['fan', '2026-11-30'], ['fan', '2026-11-29'],
  ]);
  assert.match(await ask('Quạt chạy bao lâu ngày 31/11?'), /không hợp lệ/);
  assert.match(await ask('Quạt chạy bao lâu tuần trước?'), /một ngày hoặc một tháng/);
  assert.match(await ask('Ánh sáng hôm qua?'), /chỉ có chỉ số ánh sáng trực tiếp/);
  assert.equal(queries.length, 3);
});

test('typing errors are tolerated in text and follow-ups without guessing a control verb', async () => {
  const commands = [];
  const queries = [];
  const bridge = {
    snapshot: () => ({ temp_c: 27, fan: 'OFF' }),
    async setFan(state) { commands.push(state); },
  };
  const context = {};
  const ask = message => handleHomeMessage(message, bridge, {
    context, now: new Date('2026-12-01T07:00:00Z'),
    historyReader: { async read(query) {
      queries.push(query);
      return { range: { label: query.date }, groups: {} };
    } },
  });
  assert.match(await ask('Nhietj độ bao nhiêu?'), /27 °C/);
  assert.match(await ask('Qaut dangg chạy ko?'), /Quạt: đang tắt/);
  await ask('Còn hom quaa?');
  assert.equal(queries[0].entity, 'fan');
  assert.equal(queries[0].date, '2026-11-30');
  assert.match(await ask('Baat quatj'), /viết lại lệnh/);
  assert.match(await ask('Khoong bật quatj'), /không gửi lệnh/);
  assert.equal(await ask('Bậc quả.'), null);
  assert.deepEqual(commands, []);
  assert.match(await ask('Bật quatj'), /đã bật quạt/);
  assert.deepEqual(commands, ['on']);
});
