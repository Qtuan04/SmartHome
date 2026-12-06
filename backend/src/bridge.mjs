import mqtt from 'mqtt';
import {randomUUID} from 'node:crypto';
import {setTimeout as delay} from 'node:timers/promises';
import {fileURLToPath} from 'node:url';
import {HomeBridge,telemetryTopics} from './bridge-core.mjs';
export function startBridge(env=process.env) {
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
  async function sendCommand(output, value, controlsAt, matches) {
    if (commandPending) throw new Error('Một lệnh thiết bị đang chờ xác nhận.');
    if (!client.connected || controlsAt == null || Date.now() - controlsAt >= 20000) {
      throw new Error('Chưa có trạng thái mới từ ESP32 hỗ trợ xác nhận lệnh.');
    }
    const requestId = randomUUID();
    commandPending = true;
    try {
      client.publish('esp32/light/cmd', JSON.stringify({
        device: bridge.device, request_id: requestId, [output]: value,
      }), { qos: 0, retain: false });
      const deadline = Date.now() + 10000;
      while (Date.now() < deadline && client.connected) {
        const ack = bridge.commandAcks.get(requestId);
        if (ack && matches(ack)) return;
        await delay(100, undefined, { signal: shutdown.signal });
      }
      throw new Error('Chưa nhận được xác nhận trạng thái thiết bị từ ESP32.');
    } finally {
      commandPending = false;
    }
  }
  async function setOutput(output, state) {
    if (!['on', 'off'].includes(state)) throw new Error('Trạng thái thiết bị không hợp lệ.');
    return sendCommand(output, state, bridge.manualControlsAt, ack => ack[output] === state.toUpperCase());
  }
  async function setDoor(state) {
    if (!['open', 'close'].includes(state)) throw new Error('Trạng thái thiết bị không hợp lệ.');
    return sendCommand('door', state, bridge.doorControlsAt, ack => {
      if (ack.door_error) throw new Error(ack.door_error);
      return ack.door_ready === true && ack.door_open === (state === 'open');
    });
  }
  async function setTimer(device, direction, seconds) {
    if (!['light', 'fan'].includes(device) || !['on', 'off'].includes(direction) ||
        !Number.isInteger(seconds) || seconds < 1 || seconds > 86400) {
      throw new Error('Thời gian hẹn phải từ 1 giây đến 24 giờ.');
    }
    const timer = `${device}_${direction}`;
    return sendCommand(`${timer}_timer_s`, seconds, bridge.timerControlsAt?.[device], ack => {
      const remaining = ack[`${timer}_remaining_s`];
      return Number.isInteger(remaining) && remaining >= Math.max(1, seconds - 10) && remaining <= seconds;
    });
  }
  return {status:()=>bridge.status(),snapshot:()=>bridge.snapshot(),setTelegram:value=>bridge.setTelegram(value),
    setLight:state=>setOutput('light',state),setFan:state=>setOutput('fan',state),
    setPorchLight:state=>setOutput('porch_light',state),
    setDoor,setTimer,
    stop:()=>{shutdown.abort();clearInterval(interval);client.end(true);}};
}
