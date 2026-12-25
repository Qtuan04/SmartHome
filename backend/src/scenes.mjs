import {readFileSync,writeFileSync,mkdirSync,renameSync} from 'node:fs';
import {dirname} from 'node:path';
import {normalizeVietnamese} from './home-intents.mjs';

const scenes = new Map([
  ['ve nha', 'Về nhà'], ['roi nha', 'Rời nhà'], ['di ngu', 'Đi ngủ'],
]);
const sceneDevices = ['light', 'fan'];
const directions = ['on', 'off'];
const clockKeys = sceneDevices.flatMap(device =>
  directions.map(direction => `${device}_${direction}_at_minute`));
const timerKeys = sceneDevices.flatMap(device =>
  directions.map(direction => `${device}_${direction}_timer_s`));
const sceneClock = new Intl.DateTimeFormat('en-GB', {
  timeZone: 'Asia/Ho_Chi_Minh', hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23',
});

export function sceneFromSpeech(message) {
  if (typeof message !== 'string' || /[?？]|\brồi\s+nha\b/iu.test(message)) return null;
  const text = normalizeVietnamese(message);
  const match = /^(?:(?:xiaozhi oi|tro ly oi|hay|lam on|cho toi|giup toi|giup minh) )*(?:(?:bat|chay|kich hoat|mo|dung) (?:(?:ngu canh|che do) )?|(?:ngu canh|che do) |(?:toi|minh|em) (?:da |chuan bi |sap |muon )?)?(ve nha|roi nha|di ngu)(?: roi| di| nhe| nha| a| cho toi| giup toi| giup minh)*$/.exec(text);
  return scenes.get(match?.[1]) ?? null;
}

function validateScene(value) {
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw Error('invalid_scene');
  if (value.fan_speed !== undefined && value.fan !== 'on') throw Error('invalid_scene');
  for (const [key, setting] of Object.entries(value)) {
    if (sceneDevices.includes(key)) {
      if (!directions.includes(setting)) throw Error('invalid_scene');
    } else if (key === 'fan_speed') {
      if (![215, 235, 255].includes(setting)) throw Error('invalid_scene');
    } else if (clockKeys.includes(key) || timerKeys.includes(key)) {
      if (!Number.isInteger(setting) || setting < 0 ||
          setting > (clockKeys.includes(key) ? 1439 : 86400)) throw Error('invalid_scene');
    } else {
      throw Error('invalid_scene');
    }
  }
  for (const [index, key] of clockKeys.entries()) {
    if (Object.hasOwn(value, key) && Object.hasOwn(value, timerKeys[index])) throw Error('invalid_scene');
  }
}

export function sceneCommand(scene, now = new Date()) {
  validateScene(scene);
  const command = {...scene};
  const [hour, minute, second] = sceneClock.format(now).split(':').map(Number);
  const currentSeconds = hour * 3600 + minute * 60 + second + now.getMilliseconds() / 1000;
  for (const device of sceneDevices) {
    for (const direction of directions) {
      const clock = `${device}_${direction}_at_minute`;
      if (!Object.hasOwn(command, clock)) continue;
      let delay = command[clock] * 60 - currentSeconds;
      if (delay <= 0) delay += 86400;
      command[`${device}_${direction}_timer_s`] = Math.ceil(delay);
      delete command[clock];
    }
    const on = `${device}_on_timer_s`;
    const off = `${device}_off_timer_s`;
    if (command[on] > 0 && command[off] > 0 && command[off] <= command[on]) {
      throw Error(`${device === 'light' ? 'Đèn phòng' : 'Quạt'}: hẹn tắt phải sau hẹn bật.`);
    }
    if (command[on] > 0 || command[off] > 0) {
      command[on] ??= 0;
      command[off] ??= 0;
    }
    if (command[on] > 0) {
      command[device] = 'off';
      if (device === 'fan') delete command.fan_speed;
    }
  }
  return command;
}

export async function runSavedScene(name, store, bridge) {
  if (!store || !Object.hasOwn(store.values, name)) return 'Chưa tìm thấy ngữ cảnh này.';
  let command;
  try {
    command = sceneCommand(store.values[name]);
  } catch (error) {
    const detail = error.message === 'invalid_scene' ? 'Cấu hình đã lưu không hợp lệ.' : error.message;
    return `Chưa chạy ngữ cảnh “${name}”. ${detail}`;
  }
  if (!Object.keys(command).length) return `Ngữ cảnh “${name}” chưa có hành động. Hãy chỉnh trong mục Tự động.`;
  if (!bridge?.applyScene) return 'Bộ thu MQTT chưa sẵn sàng chạy ngữ cảnh.';
  try {
    await bridge.applyScene(name, command);
    return `ESP32 đã xác nhận ngữ cảnh “${name}”.`;
  } catch (error) {
    return `Chưa xác nhận ngữ cảnh “${name}”. ${error.message}`;
  }
}

export class SceneStore {
 constructor(path){this.path=path;this.values={'Về nhà':{light:'on',fan:'on',fan_speed:235},'Rời nhà':{light:'off',fan:'off'},'Đi ngủ':{light:'off',fan:'on',fan_speed:215}};try{this.values={...this.values,...JSON.parse(readFileSync(path,'utf8'))};}catch(e){if(e.code!=='ENOENT')throw e;}}
 save(name,value){
 if (![...scenes.values()].includes(name)) throw Error('invalid_scene');
 validateScene(value);
 const next={...this.values,[name]:value};mkdirSync(dirname(this.path),{recursive:true});writeFileSync(this.path+'.tmp',JSON.stringify(next));renameSync(this.path+'.tmp',this.path);this.values=next;return next;
 }
}
