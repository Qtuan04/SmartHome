import mqtt from 'mqtt';
import {randomUUID} from 'node:crypto';
import {setTimeout as delay} from 'node:timers/promises';
import {fileURLToPath} from 'node:url';
import {HomeBridge,telemetryTopics} from './bridge-core.mjs';
import {currentCommandSource} from './command-log.mjs';
import {clock} from './vi-time.mjs';

const stateOf = value => value === true ? 'open' : value === false ? 'closed' : typeof value === 'string' ? value : value ?? null;
const timerMatches = (remaining, seconds) => Number.isInteger(remaining) &&
  (seconds === 0 ? remaining === 0 : remaining >= Math.max(1, seconds - 10) && remaining <= seconds);

export function sceneAckMatches(actions, ack) {
  return Object.entries(actions).every(([key, value]) => {
    if (key.endsWith('_timer_s')) return timerMatches(ack[key.replace(/_timer_s$/, '_remaining_s')], value);
    if (key === 'fan_speed') return ack.fan_speed === value;
    return ack[key] === value.toUpperCase() &&
      (key !== 'fan' || value !== 'on' || ack.fan_speed === (actions.fan_speed ?? 255));
  });
}

export function startBridge(env=process.env, {commandLog}={}) {
  if(!env.BRIDGE_DEVICE_ID||!env.SUPABASE_URL||!env.SUPABASE_KEY) {
    console.log('Bộ thu nền chưa có đủ cấu hình MQTT/Supabase trong .env.');return null;
  }
  const bridge=new HomeBridge({device:env.BRIDGE_DEVICE_ID,url:env.SUPABASE_URL,key:env.SUPABASE_KEY,
    botToken:env.TELEGRAM_BOT_TOKEN,chatId:env.TELEGRAM_CHAT_ID,
    directory:fileURLToPath(new URL('../data/',import.meta.url))});
  const client=mqtt.connect(env.MQTT_URL||'mqtt://broker.emqx.io:1883',{
    clientId:`home_bridge_${env.BRIDGE_DEVICE_ID}`,clean:true,protocolVersion:4,
    reconnectPeriod:5000,connectTimeout:15000,keepalive:30,queueQoSZero:false,
  });
  client.on('connect',()=>{bridge.state.mqtt_connected=true;client.subscribe(telemetryTopics,{qos:1},error=>{
    if(error)console.log('Bộ thu chưa đăng ký được kênh MQTT.');else console.log('Bộ thu nền đã kết nối MQTT.');
  });});
  client.on('close',()=>{bridge.state.mqtt_connected=false;});
  client.on('error',()=>{bridge.state.mqtt_connected=false;});
  client.on('message',(topic,payload,packet)=>{
    try{bridge.accept(topic,payload,packet);}catch{bridge.state.database_error='Không ghi được hàng đợi trên đĩa. Kiểm tra dung lượng và quyền thư mục backend/data.';}
  });
  const interval=setInterval(()=>{
    void bridge.flush().catch(()=>{bridge.state.database_error='Bộ thu gặp lỗi lưu dữ liệu. Kiểm tra ổ đĩa.';});
    void bridge.sendAlerts().catch(()=>{bridge.state.telegram_error='Không lưu được trạng thái Telegram. Kiểm tra ổ đĩa.';});
  },2000);
  let commandPending = false;
  const shutdown = new AbortController();
  const log = entry => { try { commandLog?.record({ ...entry }); } catch { /* logging never blocks control */ } };

  /**
   * Publishes one command and waits for the ESP32 state message carrying the same request_id.
   * Success is reported only when that acknowledgement matches the requested state.
   */
  async function sendCommand(output, value, controlsAt, matches, extra = {}, meta = {}) {
    const snapshot = bridge.snapshot();
    const entry = { request_id: randomUUID(), device_id: bridge.device, source: currentCommandSource(),
      target: meta.target ?? output, action: meta.action ?? String(value), value: meta.value ?? null,
      previous_state: meta.previous ? stateOf(meta.previous(snapshot)) : null, requested_state: meta.requested ?? null,
      result_state: null, status: 'rejected', error: null, created_at: new Date().toISOString(), sent_at: null, confirmed_at: null };
    const reject = message => { entry.error = message; log(entry); throw new Error(message); };
    if (commandPending) reject('Một lệnh thiết bị khác đang chờ ESP32 xác nhận. Hãy thử lại sau vài giây.');
    if (!client.connected) reject('Bộ thu nền đang mất kết nối MQTT broker nên chưa gửi được lệnh.');
    const lastSeen = bridge.state.last_received_at ? Date.parse(bridge.state.last_received_at) : null;
    if (lastSeen === null) reject('Bộ thu chưa nhận được bản tin nào từ ESP32 kể từ khi khởi động (ESP32 có thể đang mất kết nối) nên lệnh chưa được gửi.');
    if (Date.now() - lastSeen >= 20000) reject(`ESP32 đang mất kết nối (bản tin cuối lúc ${clock(lastSeen)}) nên lệnh chưa được gửi.`);
    if (controlsAt == null || Date.now() - controlsAt >= 20000) reject('Firmware ESP32 hiện tại chưa báo hỗ trợ xác nhận lệnh này.');
    commandPending = true;
    let lastAck = null;
    try {
      client.publish('esp32/light/cmd', JSON.stringify({
        device: bridge.device, request_id: entry.request_id, ...(output ? {[output]: value} : {}), ...extra,
      }), { qos: 0, retain: false });
      entry.status = 'sent'; entry.sent_at = new Date().toISOString(); log(entry);
      const deadline = Date.now() + 10000;
      while (Date.now() < deadline && client.connected) {
        const ack = bridge.commandAcks.get(entry.request_id);
        if (ack) {
          lastAck = ack;
          let ok;
          try { ok = matches(ack); } catch (error) {
            entry.status = 'failed'; entry.error = error.message; entry.confirmed_at = ack.received_at;
            entry.result_state = meta.result ? stateOf(meta.result(ack)) : null; log(entry);
            throw new Error(`ESP32 báo lỗi khi thực hiện: ${error.message}`);
          }
          if (ok) {
            entry.status = 'confirmed'; entry.confirmed_at = ack.received_at;
            entry.result_state = meta.result ? stateOf(meta.result(ack)) : null; log(entry);
            return entry;
          }
        }
        await delay(100, undefined, { signal: shutdown.signal });
      }
      if (lastAck) {
        entry.status = 'failed'; entry.confirmed_at = lastAck.received_at;
        entry.result_state = meta.result ? stateOf(meta.result(lastAck)) : null;
        entry.error = 'ESP32 đã nhận lệnh nhưng trạng thái báo về không khớp yêu cầu.'; log(entry);
        throw new Error(entry.error);
      }
      entry.status = 'timeout';
      entry.error = `Đã gửi lệnh lúc ${clock(Date.parse(entry.sent_at), true)} nhưng chưa nhận được xác nhận từ ESP32 sau 10 giây; trạng thái thực tế chưa rõ.`;
      log(entry);
      throw new Error(entry.error);
    } finally {
      commandPending = false;
    }
  }
  async function setOutput(output, state) {
    if (!['on', 'off'].includes(state)) throw new Error('Trạng thái thiết bị không hợp lệ.');
    return sendCommand(output, state, bridge.manualControlsAt, ack => ack[output] === state.toUpperCase(), {},
      { target: output, action: state, requested: state.toUpperCase(), previous: s => s[output], result: ack => ack[output] });
  }
  async function setDoor(state) {
    if (!['open', 'close'].includes(state)) throw new Error('Trạng thái thiết bị không hợp lệ.');
    return sendCommand('door', state, bridge.doorControlsAt, ack => {
      if (ack.door_error) throw new Error(ack.door_error);
      return ack.door_ready === true && ack.door_open === (state === 'open');
    }, {}, { target: 'door', action: state, requested: state === 'open' ? 'open' : 'closed',
      previous: s => s.door_open, result: ack => ack.door_open });
  }
  async function setTimer(device, direction, seconds) {
    if (!['light', 'fan'].includes(device) || !['on', 'off'].includes(direction) ||
        !Number.isInteger(seconds) || seconds < 1 || seconds > 86400) {
      throw new Error('Thời gian hẹn phải từ 1 giây đến 24 giờ.');
    }
    const timer = `${device}_${direction}`;
    const result = await sendCommand(`${timer}_timer_s`, seconds, bridge.timerControlsAt?.[device],
      ack => timerMatches(ack[`${timer}_remaining_s`], seconds),
      {}, { target: device, action: `timer_${direction}`, value: { seconds }, previous: s => s[device],
      result: ack => `${ack[`${timer}_remaining_s`]}s` });
    bridge.trackTimer(device, direction, bridge.commandAcks.get(result.request_id));
    return result;
  }
  async function applyOutputBatch(actions, metadata) {
    const timers = Object.keys(actions).filter(key => key.endsWith('_timer_s'));
    const support = [bridge.manualControlsAt, ...timers.map(key => bridge.timerControlsAt?.[key.split('_')[0]])];
    const controlsAt = support.every(Number.isFinite) ? Math.min(...support) : null;
    const result = await sendCommand(null, null, controlsAt, ack => sceneAckMatches(actions, ack), actions, metadata);
    const ack = bridge.commandAcks.get(result.request_id);
    for (const key of timers) {
      const [device, direction] = key.split('_');
      if (actions[key] > 0) bridge.trackTimer(device, direction, ack);
    }
    return result;
  }
  return {status:()=>bridge.status(),snapshot:()=>bridge.snapshot(),setTelegram:value=>bridge.setTelegram(value),
    timerEvents:()=>bridge.completedTimers,
    diagnostics:()=>({...bridge.diagnostics(),mqtt_connected:client.connected}),commandLog,
    setLight:state=>setOutput('light',state),
    setFan(state, speed = 255) {
      if (state !== 'on') return setOutput('fan', state);
      if (![215, 235, 255].includes(speed)) throw new Error('Mức quạt không hợp lệ.');
      return sendCommand('fan', state, bridge.manualControlsAt,
        ack => ack.fan === 'ON' && ack.fan_speed === speed, { fan_speed: speed },
        { target: 'fan', action: 'on', value: { fan_speed: speed }, requested: 'ON', previous: s => s.fan,
          result: ack => `${ack.fan}${ack.fan === 'ON' ? ':' + ack.fan_speed : ''}` });
    },
    setPorchLight:state=>setOutput('porch_light',state),
    setDoor,setTimer,
    applyScene: (name, actions) => applyOutputBatch(actions,
      {target: 'scene', action: 'run_scene', value: {name, actions}}),
    applyCompound: actions => applyOutputBatch(actions,
      {target: 'outputs', action: 'compound_control', value: {actions}}),
    stop:()=>{shutdown.abort();clearInterval(interval);client.end(true);}};
}
