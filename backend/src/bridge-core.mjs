import {randomUUID} from 'node:crypto';
import {mkdirSync,readdirSync,readFileSync,writeFileSync,renameSync,unlinkSync,existsSync} from 'node:fs';
import {join} from 'node:path';

export const telemetryTopics = ['esp32/dht22/data','esp32/mqsensor/data','esp32/flamesensor/data',
  'esp32/bh1750/data','esp32/device/state','esp32/sys/status','esp32/door/event'];
const snapshotFields = ['temp_c','hum_pct','lux','light','porch_light','fan','fan_speed','gas','fire','door_open','door_alarm',
  'light_on_remaining_s','light_off_remaining_s','fan_on_remaining_s','fan_off_remaining_s'];
const read = (path, fallback) => {try{return JSON.parse(readFileSync(path,'utf8'));}catch{return fallback;}};
function atomicJson(path,value) {writeFileSync(path+'.tmp',JSON.stringify(value),{mode:0o600});renameSync(path+'.tmp',path);}

export class HomeBridge {
  constructor({device, url, key, botToken, chatId, directory, fetcher=fetch, now=()=>new Date()}) {
    this.device=device;this.url=url?.replace(/\/$/,'');this.key=key;this.botToken=botToken;this.chatId=chatId;
    this.directory=directory;this.fetcher=fetcher;this.now=now;
    this.queueDirectory=join(directory,'queue');mkdirSync(this.queueDirectory,{recursive:true});
    this.settings=read(join(directory,'settings.json'),{telegram_enabled:true});
    this.alarms=read(join(directory,'alarms.json'),{});
    this.queue=readdirSync(this.queueDirectory).filter(file=>file.endsWith('.json')).map(file=>read(join(this.queueDirectory,file),null)).filter(Boolean)
      .sort((a,b)=>a.received_at.localeCompare(b.received_at));
    this.sending=new Set();this.flushing=false;
    this.readings={};this.commandAcks=new Map();this.lastGood={};this.sensorStatus={};
    this.pendingTimers=new Map();this.completedTimers=[];
    this.state={mqtt_connected:false,last_received_at:null,last_saved_at:null,database_error:null,telegram_error:null,last_telegram_at:null,dropped:0};
  }
  /** Live view with freshness: distinguishes offline ESP32, failed sensor and normal readings. */
  diagnostics(){
    const now=this.now().getTime();const last=this.state.last_received_at?Date.parse(this.state.last_received_at):null;
    return {now,mqtt_connected:this.state.mqtt_connected,last_received_at:last,online:last!==null&&now-last<20000,
      values:this.snapshot(),last:Object.fromEntries(Object.entries(this.lastGood).map(([k,v])=>[k,{...v}])),
      sensors:Object.fromEntries(Object.entries(this.sensorStatus).map(([k,v])=>[k,{...v}])),
      alarms:Object.fromEntries(Object.entries(this.alarms).map(([k,v])=>[k,{active:Boolean(v?.active),at:v?.at?Date.parse(v.at):null}]))};
  }
  status() {return {...this.state,configured:Boolean(this.device&&this.url&&this.key),device:this.device,
    queued:this.queue.length,command_acks:[...this.commandAcks.values()].filter(row=>this.now().getTime()-Date.parse(row.received_at)<120000),telegram_configured:Boolean(this.botToken&&this.chatId),telegram_enabled:this.settings.telegram_enabled};}
  snapshot(){const now=this.now().getTime();return {online:this.state.last_received_at!==null&&now-Date.parse(this.state.last_received_at)<20000,
    ...Object.fromEntries(snapshotFields.map(key=>[
      key,this.readings[key]&&now-this.readings[key].at<20000?this.readings[key].value:null]))};}
  setTelegram(enabled) {this.settings.telegram_enabled=enabled;atomicJson(join(this.directory,'settings.json'),this.settings);}
  trackTimer(output, direction, ack) {
    const key = `${output}_${direction}_remaining_s`;
    const observed = Date.parse(ack.received_at);
    this.pendingTimers.set(key, {
      id: `${ack.request_id}:${key}`, output, direction, observed, due: observed + ack[key] * 1000,
    });
  }
  observeTimers(payload, now) {
    for (const [key, timer] of this.pendingTimers) {
      const remaining = payload[key];
      if (!Number.isInteger(remaining) || remaining < 0) continue;
      if (now - timer.observed > 20000 || now > timer.due + 20000) {
        this.pendingTimers.delete(key);
        continue;
      }
      if (remaining > 0) {
        if (now > timer.due + 2000 || now + remaining * 1000 > timer.due + 2000) {
          this.pendingTimers.delete(key);
        } else {
          timer.observed = now;
        }
        continue;
      }
      // Firmware can publish zero just before the timer loop updates the output.
      // Wait for a matching state, unless the countdown ended early.
      if (now < timer.due - 1500) {
        this.pendingTimers.delete(key);
      } else if (payload[timer.output] === timer.direction.toUpperCase()) {
        this.pendingTimers.delete(key);
        const output = timer.output === 'light' ? 'đèn phòng' : 'quạt';
        const state = timer.direction === 'on' ? 'bật' : 'tắt';
        this.completedTimers.push({
          id: timer.id, at: now, text: `Đã đến giờ hẹn. ESP32 báo ${output} đã ${state}.`,
        });
        if (this.completedTimers.length > 100) this.completedTimers.shift();
      }
    }
  }
  accept(topic, bytes, packet={}) {
    if (!telemetryTopics.includes(topic)||packet.retain||bytes.length>16000) return false;
    let payload;try{payload=JSON.parse(bytes.toString());}catch{return false;}
    if (!payload||Array.isArray(payload)||payload.device!==this.device) return false;
    const received=this.now().toISOString();this.state.last_received_at=received;
    if (topic === 'esp32/device/state') {
      this.observeTimers(payload, Date.parse(received));
      this.manualControlsAt = payload.manual_controls_version === 1 ? Date.parse(received) : null;
      this.doorControlsAt = payload.door_controls_version === 1 && payload.door_ready === true ? Date.parse(received) : null;
      this.timerControlsAt = {
        light: payload.light_timer_version === 1 ? Date.parse(received) : null,
        fan: payload.fan_timer_version === 1 && payload.fan_ready !== false ? Date.parse(received) : null,
      };
    }
    if(topic==='esp32/device/state' && typeof payload.request_id==='string' && payload.request_id.length>0 && payload.request_id.length<=160){
      this.commandAcks.set(payload.request_id,{device:this.device,request_id:payload.request_id,received_at:received,light:payload.light,fan:payload.fan,fan_speed:payload.fan_speed,porch_light:payload.porch_light,door_open:payload.door_open,door_ready:payload.door_ready,door_error:payload.door_error,
        light_on_remaining_s:payload.light_on_remaining_s,light_off_remaining_s:payload.light_off_remaining_s,
        fan_on_remaining_s:payload.fan_on_remaining_s,fan_off_remaining_s:payload.fan_off_remaining_s});
      while(this.commandAcks.size>100)this.commandAcks.delete(this.commandAcks.keys().next().value);
    }
    for(const key of snapshotFields){
      if(payload[key]!==undefined){this.readings[key]={value:payload[key],at:Date.parse(received)};
        if(payload[key]!==null&&payload.status!=='FAIL')this.lastGood[key]={value:payload[key],at:Date.parse(received)};}
    }
    if(topic==='esp32/dht22/data')this.sensorStatus.dht={status:payload.status==='FAIL'?'FAIL':'OK',at:Date.parse(received)};
    if(topic==='esp32/bh1750/data')this.sensorStatus.bh1750={status:payload.status==='FAIL'?'FAIL':'OK',at:Date.parse(received)};
    if(topic==='esp32/dht22/data'&&payload.status==='FAIL'){delete this.readings.temp_c;delete this.readings.hum_pct;}
    if(topic==='esp32/bh1750/data'&&payload.status==='FAIL') delete this.readings.lux;
    if (['esp32/mqsensor/data','esp32/flamesensor/data','esp32/device/state'].includes(topic)) {
      for (const sensor of ['gas','fire']) {
        if (!['NORMAL','DETECTED'].includes(payload[sensor])) continue;
        const current=this.alarms[sensor];
        if (payload[sensor]==='NORMAL') {
          if (current?.active) {current.active=false;atomicJson(join(this.directory,'alarms.json'),this.alarms);}
        } else if (!current?.active) {
          this.alarms[sensor]={active:true,delivered:false,id:randomUUID(),at:received,next:0};
          atomicJson(join(this.directory,'alarms.json'),this.alarms);
        }
      }
    }
    if (this.queue.length>=50000) {this.state.dropped++;this.state.database_error='Hàng đợi đã đầy; kiểm tra kết nối Supabase ngay.';return false;}
    const record={ingest_id:randomUUID(),topic,payload,received_at:received};
    atomicJson(join(this.queueDirectory,record.ingest_id+'.json'),record);
    this.queue.push(record);return true;
  }
  async flush() {
    if(this.flushing||!this.queue.length||!this.url||!this.key)return;
    this.flushing=true;
    try {
      // Only remove durable files after the atomic, idempotent database RPC succeeds.
      const batch=this.queue.slice(0,50);
      const response=await this.fetcher(`${this.url}/rest/v1/rpc/home_store_mqtt_batch`,{
        method:'POST',signal:AbortSignal.timeout(15000),
        headers:{apikey:this.key,Authorization:`Bearer ${this.key}`,'Content-Type':'application/json'},
        body:JSON.stringify({p_records:batch}),
      });
      if(!response.ok){
        let data;try{data=await response.json();}catch{}
        this.state.database_error=data?.code==='PGRST202'
          ? 'Cần chạy lại SUPABASE_ALL_IN_ONE.sql để thêm API ghi dữ liệu nền.'
          : `Chưa lưu được Supabase (HTTP ${response.status}). Dữ liệu đang giữ trên đĩa.`;
        return;
      }
      for(const record of batch) {
        const file=join(this.queueDirectory,record.ingest_id+'.json');
        if(existsSync(file))unlinkSync(file);
      }
      this.queue.splice(0,batch.length);this.state.last_saved_at=this.now().toISOString();this.state.database_error=null;
    }catch{this.state.database_error='Mất kết nối Supabase. Dữ liệu đang giữ trên đĩa để thử lại.';}
    finally{this.flushing=false;}
  }
  async sendAlerts() {
    if(!this.settings.telegram_enabled||!this.botToken||!this.chatId)return;
    await Promise.all(['gas','fire'].map(async sensor=>{
      const alarm=this.alarms[sensor];
      if(!alarm?.active||alarm.delivered||this.sending.has(sensor)||alarm.next>this.now().getTime())return;
      this.sending.add(sensor);alarm.next=this.now().getTime()+20000;
      try{
        const time=new Date(alarm.at).toLocaleString('vi-VN',{timeZone:'Asia/Ho_Chi_Minh'});
        const response=await this.fetcher(`https://api.telegram.org/bot${this.botToken}/sendMessage`,{
          method:'POST',signal:AbortSignal.timeout(10000),headers:{'Content-Type':'application/json'},
          body:JSON.stringify({chat_id:this.chatId,text:`🚨 Smart Home\n${sensor==='gas'?'Tín hiệu khí gas đạt ngưỡng cảnh báo.':'Cảm biến lửa đang báo động.'}\nKiểm tra khu vực cảm biến ngay.\nThời gian: ${time}\nCảnh báo từ bộ thu nền.`}),
        });
        const result=await response.json();
        if(!response.ok||result.ok!==true)throw new Error('telegram_failed');
        if(this.alarms[sensor]?.id===alarm.id)alarm.delivered=true;
        this.state.last_telegram_at=this.now().toISOString();this.state.telegram_error=null;
      }catch{this.state.telegram_error='Chưa gửi được Telegram. Bộ thu sẽ thử lại khi cảnh báo còn hiệu lực.';}
      finally{atomicJson(join(this.directory,'alarms.json'),this.alarms);this.sending.delete(sensor);}
    }));
  }
}
