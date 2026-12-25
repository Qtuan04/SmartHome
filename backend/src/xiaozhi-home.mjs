import { queryPeriod, renderHistory } from './ai-history.mjs';
import { classifyHomeIntent, correctHomeTypos, normalizeVietnamese } from './home-intents.mjs';
import { wantsUsage } from './usage-history.mjs';
import { smartAnswer } from './smart-assistant.mjs';

const devicePatterns = [
  ['porch_light', /\bden (?:san|hien|ngoai san|ngoai troi|phia truoc)\b/, 'đèn sân', 'setPorchLight'],
  ['light', /\bden(?: trong (?:nha|phong(?: khach)?)| nha| chinh| phong(?: khach)?)?\b/, 'đèn phòng', 'setLight'],
  ['fan', /\bquat(?: gio| dien| may| phong khach)?\b/, 'quạt', 'setFan'],
];
const readSubjects = [
  [/\b(nhiet do|bao nhieu do|nong|lanh)\b/, 'nhiet do'],
  [/\bdo am\b/, 'do am'],
  [/\b(anh sang|lux|du sang)\b/, 'anh sang'],
  [/\b(gas|khi ga)\b/, 'gas'],
  [/\b(lua|bao chay|chay|khoi)\b/, 'lua'],
  [/\b(cua|ra vao|rfid|quet the|ca the)\b/, 'cua'],
];
const shortPeriod = /^(?:con |the )?(?:hom nay|hom qua|hom kia|sang nay|tuan (?:nay|truoc|vua roi)|nam (?:nay|truoc|ngoai|\d{4})|thang (?:nay|truoc|\d{1,2})(?: (?:nam )?\d{4})?|ngay \d{1,2} thang \d{1,2}(?: nam \d{4})?)(?: thi sao| (?:thi )?the nao)?$/;
const topicFollowUp = /^(?:con|the) (.+?)(?: thi sao| (?:thi )?the nao)?$/;
const homeOverview = /\b(?:tong quan|(?:tinh trang|trang thai) (?:hien tai )?(?:ngoi |can )?nha|moi truong|tat ca|nha.*(?:the nao|nhu nao|nhu the nao|ra sao|sao roi))\b/;
const fanLevels = { nhe: 215, yeu: 215, vua: 235, 'trung binh': 235, manh: 255 };
const fanLabels = { 215: 'nhẹ', 235: 'trung bình', 255: 'mạnh' };
const lowerFan = /^(?:(?:ban|hay|lam on|cho|chinh) )*(?:(quat)(?: may| gio| dien)? )?(?:chay |quay )?(?:nhe|yeu) (?:lai|hon)(?: (?:nua|ti|chut|di|giup minh|nha))*$/;
const fanSetting = /^(?:(?:ban|hay|lam on|giup minh) )*(?:(?:bat|mo|cho|chinh|giam|tang|doi|chuyen) )?(?:(quat)(?: may| gio| dien)? )?(?:(?:mo|chay|quay|ve|sang|xuong|len|toc do|muc|so) )*(nhe|yeu|vua|trung binh|manh)(?: (?:lai|hon|len|di|giup minh|nha))*$/;
const homeSafety = /\b(?:an toan|an ninh|nha (?:toi |minh )?co canh bao gi)\b/;
const shortLive = /^(?:con )?(?:(?:bay gio|hien gio|hien tai|luc nay|gio)(?: thi sao| the nao| sao roi)?|no (?:thi sao|the nao|sao roi)|(?:no )?dang (?:bat|tat|mo|dong)(?: chua| khong)?)$/;
const doorCommand = /^(?:(?:ban|hay|lam on|phien ban|nho ban|cho toi|giup toi|giup minh) )*(mo|dong)(?: (?:ra|lai))? cua(?: chinh| ra vao)?(?: (?:ra|lai|di|nhe|ngay|cho toi|cho minh|giup toi|giup minh|gium toi|gium minh))*$/;
const shortDoorCommand = /^(?:(?:hay|ban|giup toi|giup minh) )*(mo|dong)(?: (?:no|ra|lai|di|nhe|ngay|cho toi|cho minh|giup toi|giup minh))*$/;
const timerCommand = /^(?:(?:ban|hay|lam on|nho ban|giup toi|giup minh) )*(?:hen(?: gio)? )?(bat|mo|tat) (.+?)(?: (?:di|nhe|nha|luon|giup toi|giup minh))*$/;
const leadingTimer = /^(?:(?:hen(?: gio)?|hay|lam on) )*(?:sau )?((?:\d+|khong|mot|hai|ba|bon|tu|nam|lam|sau|bay|tam|chin|muoi)(?: [\w]+)*? (?:gio|phut|giay))(?: nua)? (?:thi )?((?:bat|mo|tat) .+)$/;
const arrival = /^(?:(?:toi|minh|em|anh|chi|con) )?(?:da |vua )?(?:ve (?:(?:den |toi )?nha )?|(?:vo|vao) nha )roi /;
const directOutput = /^(?:(?:ban|hay|lam on|phien ban|nho ban|tuan nho|cho toi|giup toi|giup minh|toi muon|minh muon|em muon|toi can) )*(bat|mo|tat) (?:ngay )?(.+)$/;
// “Bạn có thể bật quạt cho tôi được không?” is a polite request: confirm before acting.
const politeRequest = /^(?:(?:ban|em|xiaozhi|oi|toi hoi) )*(?:co the |lam on |giup (?:toi|minh) )?(bat|mo|tat) (.+?)(?: (?:cho (?:toi|minh)|giup (?:toi|minh)|ho (?:toi|minh)|gium (?:toi|minh)|duoc khong|duoc chu|khong|nhe|nha|di|a|voi|ngay))*$/;
const confirmYes = /^(?:u|uh|um|vang|da|dong y|co|duoc|ok|oke|okay|lam di|bat di|tat di|mo di|dung roi)(?: (?:nhe|di|luon|ban|em))*$/;
const durationPattern = /^(?:(?<hours>[\w ]+?) gio)? *(?:(?<minutes>[\w ]+?) phut)? *(?:(?<seconds>[\w ]+?) giay)?(?: nua)?$/;
const spokenDigits = new Map(Object.entries({ khong: 0, mot: 1, hai: 2, ba: 3, bon: 4,
  tu: 4, nam: 5, lam: 5, sau: 6, bay: 7, tam: 8, chin: 9 }));

function durationNumber(value) {
  if (value === undefined) return 0;
  if (/^\d+$/.test(value)) return Number(value);
  if (spokenDigits.has(value)) return spokenDigits.get(value);
  const tens = /^(?:([a-z]+) )?muoi(?: ([a-z]+))?$/.exec(value);
  if (!tens) return NaN;
  return (tens[1] ? spokenDigits.get(tens[1]) : 1) * 10 +
    (tens[2] ? spokenDigits.get(tens[2]) : 0);
}

function parseTimer(text) {
  text = text.replace(/\bden (?:cho|giup) (?:toi|minh)(?: nha| nhe)? den trong phong$/, 'den phong')
    .replace(/ (?:cho|giup) (?:toi|minh)(?: nha| nhe)?$/, '');
  const leading = leadingTimer.exec(text);
  const match = timerCommand.exec(leading ? leading[2] : text);
  if (!match) return null;
  const [, action, targetsAndTime] = match;
  // “Bật đèn và bật quạt” shares the first action and the same delay.
  const targets = targetsAndTime.replace(/\b(va|voi) (bat|mo|tat) (?=(?:den|quat)\b)/g,
    (phrase, conjunction, repeated) => (action === 'tat') === (repeated === 'tat') ? conjunction + ' ' : phrase);
  const { found, rest } = identifyDevices(targets);
  const phrase = rest.trim().replace(/^(?:va|voi)(?: +|$)/, '');
  const durationText = leading ? (phrase ? '' : leading[1]) : phrase.replace(/^sau /, '');
  if (!found.length || !durationText) return null;
  const exactTime = durationPattern.exec(durationText)?.groups;
  if (!exactTime) return null;
  if (found.some(([key]) => key === 'porch_light')) return 'Hẹn giờ hiện hỗ trợ đèn phòng và quạt.';
  const duration = durationNumber(exactTime.hours) * 3600 +
    durationNumber(exactTime.minutes) * 60 + durationNumber(exactTime.seconds);
  if (!Number.isInteger(duration) || duration < 1 || duration > 86400) {
    return 'Bạn hãy chọn thời gian từ 1 giây đến 24 giờ.';
  }
  const direction = action === 'tat' ? 'off' : 'on';
  const verb = direction === 'on' ? 'bật' : 'tắt';
  const hours = Math.floor(duration / 3600);
  const minutes = Math.floor(duration / 60) % 60;
  const seconds = duration % 60;
  const wait = [hours && `${hours} giờ`, minutes && `${minutes} phút`,
    seconds && `${seconds} giây`].filter(Boolean).join(' ');
  return { found, direction, verb, duration, wait };
}

async function scheduleTimer(text, bridge) {
  const mixed = / (?:va|voi) giam (?:toc do )?quat(?: lai)?(?: (?:cho|giup) (?:toi|minh))?(?: (?:di|nhe|nha))?$/.exec(text);
  if (mixed) {
    const lightText = text.slice(0, mixed.index);
    const plan = parseTimer(lightText);
    if (plan?.found?.length === 1 && plan.found[0][0] === 'light' && plan.direction === 'off') {
      const result = await scheduleTimer(lightText, bridge);
      return result + '\nChưa hỗ trợ hẹn giờ giảm tốc độ quạt.';
    }
  }
  const clauses = text.split(/(?<=\b(?:den|quat|phong|nha|toi|minh|di|nhe)) (?:va |roi )?(?=(?:sau )?(?:\d+|muoi|hai|ba|bon|nam) (?:giay|phut|gio)(?: nua)? (?:thi )?(?:bat|mo|tat) )/);
  const plans = clauses.map(parseTimer);
  if (plans.includes(null)) return null;
  const error = plans.find(plan => typeof plan === 'string');
  if (error) return error;
  if (!bridge?.setTimer) return 'Bộ thu MQTT chưa sẵn sàng đặt hẹn giờ.';
  const results = [];
  for (const { found, direction, verb, duration, wait } of plans) {
  for (const [key, , label] of found) {
    const state = bridge.snapshot?.();
    if (direction === 'off' && state?.online && state[key] === 'OFF' &&
        state[key + '_on_remaining_s'] === 0) {
      results.push(label[0].toUpperCase() + label.slice(1) + ' đang tắt sẵn nên mình bỏ qua lịch tắt.');
      continue;
    }
    try {
      await bridge.setTimer(key, direction, duration);
      results.push(`ESP32 xác nhận hẹn ${verb} ${label} sau ${wait}.`);
    } catch (error) {
      results.push(`Hẹn ${verb} ${label}: ${error.message}`);
    }
  }
  }
  return results.join('\n');
}

function readSubject(text) {
  const { found } = identifyDevices(text);
  // "Chạy" refers to operation when a device is named.
  const subjects = found.map(([, , label]) => normalizeVietnamese(label));
  for (const [pattern, subject] of readSubjects) {
    if (subject === 'lua' && found.length && !/\b(lua|bao chay|khoi)\b/.test(text)) continue;
    if (pattern.test(text)) subjects.push(subject);
  }
  return subjects.length === 1 ? subjects[0] : undefined;
}

function shortSubject(text) {
  const topic = topicFollowUp.exec(text)?.[1];
  return topic && (readSubjects.some(([, subject]) => subject === topic) ||
    identifyDevices(topic).rest.trim() === '') ? readSubject(topic) : undefined;
}
const number = new Intl.NumberFormat('vi-VN', { maximumFractionDigits: 1 });
const metric = (value, unit) => Number.isFinite(value) ? `${number.format(value)} ${unit}` : 'chưa có dữ liệu mới';
const state = value => ({ ON: 'đang bật', OFF: 'đang tắt' })[value] ?? 'chưa có trạng thái mới';
const alarm = (value, label) => ({ NORMAL: `không phát hiện ${label}`, DETECTED: `đang phát hiện ${label}` })[value] ?? 'chưa có dữ liệu mới';

function identifyDevices(text) {
  const found = [];
  let rest = text;
  for (const device of devicePatterns) {
    if (!device[1].test(rest)) continue;
    found.push(device);
    rest = rest.replace(device[1], ' ');
  }
  return { found, rest };
}

export function groupedOutputRequest(message) {
  if (/[?？]/u.test(message)) return false;
  const match = directOutput.exec(normalizeVietnamese(message));
  if (!match) return false;
  const { found, rest } = identifyDevices(match[2]);
  return found.length > 1 &&
    /^(?:(?:va|voi|cho toi|cho minh|giup toi|giup minh|di|nhe|nha|ngay|luon)\s*)*$/.test(rest.trim());
}

function readLive(snapshot, text) {
  const { found } = identifyDevices(text);
  const lines = [];
  const safety = homeSafety.test(text);
  const summary = homeOverview.test(text) && !safety;
  if (summary || /\b(nhiet do|bao nhieu do|nong|lanh)\b/.test(text)) lines.push('Nhiệt độ: ' + metric(snapshot.temp_c, '°C'));
  if (summary || /\bdo am\b/.test(text)) lines.push('Độ ẩm: ' + metric(snapshot.hum_pct, '%'));
  if (summary || /\b(anh sang|lux|du sang|toi qua)\b/.test(text)) lines.push('Ánh sáng: ' + metric(snapshot.lux, 'lux'));
  if (summary || safety || /\b(gas|khi ga)\b/.test(text)) lines.push('Khí gas: ' + alarm(snapshot.gas, 'khí gas'));
  if (summary || safety || /\b(lua|chay|khoi)\b/.test(text) && !found.length) lines.push('Cảm biến lửa: ' + alarm(snapshot.fire, 'lửa'));
  if (summary || safety || /\bcua\b/.test(text)) {
    lines.push('Lệnh servo cửa: ' + (snapshot.door_open === true ? 'mở' : snapshot.door_open === false ? 'đóng' : 'chưa có trạng thái mới'));
  }
  if (safety) {
    const doorAlarm = snapshot.door_alarm;
    lines.push('Cảnh báo cửa: ' + (doorAlarm === true ? 'đang báo động' : doorAlarm === false ? 'không có báo động' : 'chưa có dữ liệu mới'));
  }
  for (const [key, , label] of summary ? devicePatterns : found) {
    const level = key === 'fan' && snapshot.fan === 'ON' && fanLabels[snapshot.fan_speed];
    lines.push(`${label[0].toUpperCase() + label.slice(1)}: ${state(snapshot[key])}${level ? ' mức ' + level : ''}`);
  }
  if (summary || safety || /\b(online|offline|ket noi)\b/.test(text)) lines.push('ESP32: ' + (snapshot.online ? 'đang gửi dữ liệu' : 'chưa nhận được bản tin mới'));
  return lines.length ? lines.join('\n') : null;
}

function historyQuery(original, text, now) {
  const local = new Date(now.getTime() + 7 * 3600000);
  const byYear = /\bnam (nay|truoc|ngoai|\d{4})\b/.exec(text);
  const byWeek = /\btuan (nay|truoc|vua roi)\b/.exec(text);
  const byMonth = /\bthang (nay|truoc|\d{1,2})(?: (?:nam )?(\d{4}))?\b/.exec(text);
  const byDay = /\b(\d{1,2})[/-](\d{1,2})(?:[/-](\d{4}))?\b/.exec(original) ??
    /\bngay (\d{1,2}) thang (\d{1,2})(?: nam (\d{4}))?\b/.exec(text);
  let date = local.toISOString().slice(0, 10);
  let period = 'day';
  const numberedWeek = /\btuan (?:thu |so )?(\d{1,2})(?: (?:nam )?(\d{4}))?\b/.exec(text);
  if (numberedWeek && !byDay) {
    const week = Number(numberedWeek[1]);
    const year = Number(numberedWeek[2] ?? local.getUTCFullYear());
    const januaryFourth = new Date(Date.UTC(year,0,4));
    const monday = new Date(januaryFourth.getTime() + ((week-1)*7 - (januaryFourth.getUTCDay()+6)%7)*86400000);
    if (week < 1 || new Date(monday.getTime()+3*86400000).getUTCFullYear() !== year) return null;
    date = monday.toISOString().slice(0,10);
    period = 'week';
  } else if (byDay) {
    date = `${byDay[3] ?? local.getUTCFullYear()}-${byDay[2].padStart(2, '0')}-${byDay[1].padStart(2, '0')}`;
    if (/\btuan\b/.test(text)) period = 'week';
  } else if (byMonth) {
    period = 'month';
    if (byMonth[1] === 'truoc') {
      date = new Date(Date.UTC(local.getUTCFullYear(), local.getUTCMonth() - 1, 1)).toISOString().slice(0, 10);
    } else if (byMonth[1] !== 'nay') {
      date = `${byMonth[2] ?? local.getUTCFullYear()}-${byMonth[1].padStart(2, '0')}-01`;
    }
  } else if (byWeek) {
    period = 'week';
    const daysBack = (local.getUTCDay() + 6) % 7 + (byWeek[1] === 'nay' ? 0 : 7);
    date = new Date(local.getTime() - daysBack * 86400000).toISOString().slice(0, 10);
  } else if (byYear) {
    period = 'year';
    const year = byYear[1] === 'nay' ? local.getUTCFullYear()
      : /^\d{4}$/.test(byYear[1]) ? Number(byYear[1]) : local.getUTCFullYear() - 1;
    date = year + '-01-01';
  } else if (/\bhom (qua|kia)\b/.test(text)) {
    const daysBack = /\bhom kia\b/.test(text) ? 2 : 1;
    date = new Date(local.getTime() - daysBack * 86400000).toISOString().slice(0, 10);
  } else if (/\b(tuan|nam nay|nam truoc|cac ngay)\b/.test(text)) {
    return null;
  }
  const { found } = identifyDevices(text);
  let group = 'all', entity = 'all';
  if (/\b(anh sang|lux)\b/.test(text)) { group = 'telemetry'; entity = 'lux'; }
  else if (/\b(toc do quat|muc quat|quat.*(?:toc do|muc may))\b/.test(text)) { group = 'telemetry'; entity = 'fan_speed'; }
  else if (found.length || (/\bthiet bi\b/.test(text) && !/\b(du lieu|cam bien|ca nha|toan bo nha)\b/.test(text))) { group = 'devices'; entity = found.length === 1 ? found[0][0] : 'all'; }
  else if (/\b(cua|ra vao|rfid|quet the|ca the)\b/.test(text)) { group = 'access'; entity = 'door'; }
  else if (/\b(gas|khi ga|lua|chay)\b/.test(text)) {
    group = 'safety';
    const gas = /\b(gas|khi ga)\b/.test(text);
    const fire = /\b(lua|chay)\b/.test(text);
    entity = gas && fire ? 'all' : gas ? 'gas' : 'fire';
  }
  else if (/\b(nhiet do|do am|cam bien|nong nhat|lanh nhat)\b/.test(text)) group = 'climate';
  return { group, entity, period, date };
}

async function control(text, bridge, context, fanSpeed = 255, fanText = text) {
  text = text.replace(/^(bat|mo|tat) den (?:voi |va )?quat (?:cho|giup) (?:toi|minh) den (trong nha|trong phong|phong|ngoai san|san)(?: (?:a|nha|nhe|di))?$/,
    (_, action, location) => `${action} den ${/san$/.test(location) ? 'san' : 'phong'} va quat`);
  // A trailing clarification can name the location of an earlier bare “đèn”.
  const clarification = / (?:y (?:toi|minh) la )?(?:(bat|mo|tat) )?den la den (trong nha|trong phong|phong|ngoai san|san)(?: (?:a|nhe|nha))?$/.exec(text);
  if (clarification) {
    const command = text.slice(0, clarification.index);
    const lamps = [...command.matchAll(/\bden\b/g)];
    const lamp = lamps[0];
    if (lamps.length === 1 && !/^ (?:trong|ngoai|phong|san|hien|chinh)\b/.test(command.slice(lamp.index + 3))) {
      const action = command.slice(0, lamp.index).match(/\b(bat|tat|mo)\b/g)?.at(-1);
      if (!clarification[1] || clarification[1] === action) {
        text = command.replace(/\bden\b/, /san$/.test(clarification[2]) ? 'den san' : 'den phong');
      }
    }
  }
  const parts = text.split(/(?: (?:va|roi|voi|sau do) |(?<=\b(?:quat|den|san|hien|phong|cua|nha)) )(?=(?:bat|mo|tat|dong|chinh quat) )/);
  const commands = [];
  for (const part of parts) {
    const setting = parts.length > 1 && fanSetting.exec(part);
    if (setting && setting[1] && /^(?:bat|mo|chinh) quat /.test(part) && fanText.includes(part)) {
      commands.push({ label: 'quạt', method: 'setFan', state: 'on', speed: fanLevels[setting[2]] });
      continue;
    }
    const door = doorCommand.exec(part);
    if (door && parts.length > 1) {
      commands.push({ label: 'cửa', method: 'setDoor', state: door[1] === 'mo' ? 'open' : 'close' });
      continue;
    }
    const match = directOutput.exec(part);
    if (!match) return null;
    const [, action] = match;
    let targets = match[2];
    if (action === 'tat' && /^den(?: (?:di|luon|nhe|nha|cho toi|giup toi))*$/.test(targets)) {
      const values = bridge?.snapshot?.() ?? {};
      if (values.light === 'ON' && values.porch_light === 'ON') {
        return 'Đèn phòng và đèn sân đều đang bật. Bạn muốn tắt đèn nào?';
      }
      if (values.light === 'OFF' && values.porch_light === 'ON') targets = 'den san';
    }
    const all = /^(?:het|tat ca) (?:cac )?thiet bi(?: di| nhe)?$/.test(targets);
    const { found, rest } = all ? { found: devicePatterns, rest: '' } : identifyDevices(targets);
    const extra = rest.replace(/\b(va|voi|het|tat ca|cho toi|giup toi|giup minh|gium minh|gium toi|ho|minh|len|di|nhe|nha|luon|trong nha|trong phong|o nha|ngay|cai|chiec|cac)\b/g, '').trim();
    if (!found.length || extra) {
      if (parts.length === 1 && /^(?:(?:cai|thiet bi)(?: nay| do)?|nhe|di)$/.test(targets) && context) {
        context.pending = action;
      }
      return 'Bạn muốn bật hoặc tắt thiết bị nào? Smart Home có quạt, đèn phòng và đèn sân.';
    }
    for (const [, , label, method] of found) commands.push({ label, method, state: action === 'tat' ? 'off' : 'on' });
  }
  if (commands.some(c => c.method === 'setDoor') && !context) return 'Hãy gửi riêng lệnh cửa.';
  if (new Set(commands.map(c => c.method)).size !== commands.length) return 'Bạn muốn mỗi thiết bị ở trạng thái nào? Hãy nêu mỗi thiết bị một lần.';
  const results = [];
  if (context) delete context.device;
  if (!bridge) return 'Bộ thu MQTT của Smart Home chưa hoạt động.';
  const confirmed = new Set();
  for (const command of commands) {
    const { label, method, state, speed = fanSpeed } = command;
    try {
      const setsSpeed = method === 'setFan' && state === 'on';
      if (setsSpeed) await bridge.setFan(state, speed);
      else await bridge[method](state);
      if (method === 'setDoor') {
        results.push('ESP32 xác nhận đã gửi tín hiệu ' + (state === 'open' ? 'mở' : 'đóng') + ' cửa.');
        continue;
      }
      confirmed.add(method);
      results.push(`ESP32 xác nhận đã ${state === 'on' ? 'bật' : 'tắt'} ${label}${setsSpeed ? ' mức ' + fanLabels[speed] : ''}.`);
    } catch (error) {
      results.push(`Lệnh ${label}: ${error.message}`);
      break;
    }
  }
  if (context && confirmed.size === 1) context.device = [...confirmed][0];
  if (context && confirmed.size > 1) context.devices = [...confirmed];
  return results.join('\n');
}

export async function handleHomeMessage(message, bridge, { historyReader, now = new Date(), allowControl = true, context, skipSmart = false } = {}) {
  const original = message;
  const suggestion = context?.suggestedFan;
  if (context) delete context.suggestedFan;
  message = message.replace(/(quạt\s+mức\s+)(một|hai|ba)(?=\s|[.!?,]|$)/giu,
    (_, prefix, number) => prefix + ({ một: 1, hai: 2, ba: 3 })[number.toLowerCase()]);
  let text = normalizeVietnamese(message.replace(/(^|\s)của(?=\s|$)/giu, '$1')
    .replace(/\bmúa\b/giu, 'muas')
    .replace(/(^|\s)sáu(?=\s+(?:giờ|phút|giây)(?:\s|$|[.!?]))/giu, (_, space) => space + '6'))
    .replace(/ (?:a|ah)$/, '');
  text = text.replace(/^(?:ban oi|xiaozhi oi|tro ly oi) /, '')
    .replace(/\bmay do\b/g, 'bao nhieu do')
    .replace(/^nha (?:minh|toi) (?:sao roi|the nao roi|co gi moi khong)(?: ban oi)?$/, 'tong quan nha');
  // A short description of conditions can precede an explicit command.
  // Keep open-ended, conditional and quoted sentences on the normal path.
  const prefacedCommand = /^(?:(?:duoc roi|ok|thoi duoc) )?(?:(?:troi|ngoai troi|phong|trong nha|nha minh) )?(?:nong|lanh|toi|sang|oi buc|ngot ngat) qua(?: troi)? (?:nen |thi )?((?:(?:hay|lam on|giup toi|giup minh) )*(?:bat|mo|tat|chinh) (?:den|quat)\b.*|(?:hen|sau |\d+ (?:giay|phut|gio)\b).*)$/.exec(text);
  const commandFromPreface = !/[?？]/u.test(original) ? prefacedCommand?.[1] : undefined;
  let aliased = Boolean(commandFromPreface);
  if (commandFromPreface) text = commandFromPreface;
  // A “có/ừ” right after a polite-request confirmation runs exactly the command that was proposed.
  const pendingCommand = context?.pendingCommand;
  if (context) delete context.pendingCommand;
  if (pendingCommand && confirmYes.test(text)) {
    if (!allowControl || /[?？]/.test(message) || Date.now() > pendingCommand.until) return 'Yêu cầu đã hết hạn. Bạn hãy nói lại lệnh.';
    message = text = pendingCommand.text;
    skipSmart = true;
  }
  if (bridge?.coach) {
    const reply = await bridge.coach.answer(text, bridge, context, allowControl, message);
    if (reply != null) return reply;
    const resolved = bridge.coach.resolveAlias(text, context?.profile);
    aliased ||= resolved !== text;
    text = resolved;
  }
  // Read-only questions (live values, statistics, comparisons, device history, alerts, safety) are answered
  // by the smart engine from fresh ESP32 data and Supabase. Control stays on the confirmed pipeline below.
  if (!skipSmart && !leadingTimer.test(text) && !(suggestion && /^(?:u|vang|dong y|co|duoc)(?: bat di)?$/.test(text)) &&
      !/^(?:troi |phong |trong nha )?nong qua(?: troi)?$/.test(text)) {
    const smart = await smartAnswer({ message: aliased ? text : original, bridge, historyReader, now, context,
      runControl: clause => handleHomeMessage(clause, bridge, { historyReader, now, allowControl, context, skipSmart: true }) });
    if (smart != null) return smart;
    if (context) delete context.smart;
  }
  if (/\b(?:du lieu|thong tin|tinh hinh|tinh trang|trang thai|bao cao|tong quan)(?: hien tai)? (?:trong |ve |ngoi |can )*nha\b/.test(text) &&
      !/\b(?:bat|tat|mo|dong|nhiet do|do am|den|quat|gas|lua|anh sang|cua)\b/.test(text)) {
    text = 'tong quan ' + text;
  }
  if (context && /^(?:troi |phong |trong nha )?nong qua(?: troi)?$/.test(text)) {
    const s = bridge?.snapshot() ?? {};
    if (!allowControl || !Number.isFinite(s.temp_c) || s.fan !== 'OFF' || s.gas !== 'NORMAL' || s.fire !== 'NORMAL')
      return readLive(s, 'nhiet do quat an toan');
    const level = bridge?.coach?.data.levels?.[context.profile] || 2;
    context.suggestedFan = { level, until: Date.now() + 60000 };
    return 'Nhiệt độ trong nhà là ' + s.temp_c + '°C. Bạn muốn bật quạt mức ' + level + ' không?';
  }
  if (suggestion && /^(?:u|vang|dong y|co|duoc)(?: bat di)?$/.test(text)) {
    if (!allowControl || /[?？]/.test(message) || Date.now() > suggestion.until) return 'Hãy nói lại lệnh bật quạt.';
    const s = bridge?.snapshot() ?? {};
    if (s.fire !== 'NORMAL' || s.gas !== 'NORMAL' || s.fan !== 'OFF') return 'Trạng thái đã thay đổi. Hãy kiểm tra lại quạt và cảm biến.';
    message = text = 'bat quat muc ' + suggestion.level;
  }
  text = text.replace(/^(?:toi |minh )?(?:di choi|ra ngoai|roi nha)(?: day)? (?=(?:bat|tat|mo) )/, '');
  const correction = correctHomeTypos(text);
  text = correction.text.replace(/\b(tuan|thang) (?:vua )?(?:qua|roi)\b/g,'$1 truoc');
  text = text.replace(/^(bat|tat) (quat|den phong|den san) qua (?=(?:quat|den(?: phong| san)?)\b)/, '$1 $2 va ');
  text = text.replace(/^(?:ban )?cho (quat(?: may| gio| dien)?) chay( di| nhe)?$/, 'bat $1')
    .replace(/^ngung (quat\b)/, 'tat $1')
    .replace(/^bat lai /, 'bat ')
    .replace(/\b(den(?: phong| chinh)?|quat(?: may| gio| dien)?) (?:muas|cung luc voi) (?=(?:den|quat)\b)/g, '$1 voi ');
  const previousSubject = context?.subject;
  const previousPeriod = context?.period;
  const previousDevice = context?.device;
  const previousDevices = context?.devices;
  const usageFollowUp = previousPeriod && /^(?:con )?(?:ngay nao|thuong|khung gio|gio nao|luc nao|nhieu nhat|it nhat)\b/.test(text)
    && !readSubject(text) && !identifyDevices(text).found.length;
  if (usageFollowUp && previousSubject) text = previousSubject+' '+text;
  const canAct = allowControl && !/[?？]/u.test(message);
  // “Nhé” is a polite ending, while “nhẹ” requests low speed.
  const fanText = commandFromPreface ?? normalizeVietnamese(message.replace(/(?:^|\s)nhé(?=[.!?\s]|$)/giu, ' '));
  const setting = fanSetting.exec(fanText);
  let fanSpeed = setting && (setting[1] || (!previousPeriod && previousSubject === 'quat'))
    ? fanLevels[setting[2]] : undefined;
  const numericLevel = fanText.match(/^bat quat muc ([123])$/)?.[1];
  const preferred = fanText === 'bat quat' && bridge?.coach?.data.levels?.[context?.profile];
  if (numericLevel || preferred) fanSpeed = [null, 215, 235, 255][numericLevel || preferred];
  if (fanSpeed && !/[?？]/u.test(message)) text = 'bat quat';
  if (canAct && previousSubject === 'cua') {
    const followUp = shortDoorCommand.exec(text);
    if (followUp) text = `${followUp[1]} cua`;
  }
  if (context) {
    delete context.subject;
    delete context.period;
    delete context.device;
    delete context.devices;
  }
  const lower = lowerFan.exec(fanText);
  if (lower && !/[?？]/u.test(message)) {
    if (context) delete context.pending;
    if (!lower[1] && (previousPeriod || previousSubject !== 'quat')) return 'Bạn muốn giảm tốc độ quạt phải không? Hãy nói “quạt nhẹ lại”.';
    if (!allowControl) return 'Điều khiển thiết bị chưa được bật cho phiên này.';
    const snapshot = bridge?.snapshot() ?? {};
    if (context) context.subject = 'quat';
    if (snapshot.fan === 'OFF') return 'Quạt đang tắt.';
    const speed = snapshot.fan_speed;
    if (snapshot.fan !== 'ON' || !Number.isInteger(speed) || speed < 215 || speed > 255) {
      return 'Chưa có dữ liệu mới về tốc độ quạt để giảm một mức.';
    }
    if (speed === 215) return 'Quạt đang ở mức nhẹ nhất rồi.';
    fanSpeed = speed > 235 ? 235 : 215;
    text = 'bat quat';
  }
  const changedSubject = previousPeriod && shortSubject(text);
  const liveTopic = !previousPeriod && shortSubject(text);
  const datedFollowUp = shortPeriod.test(text) ||
    /^(?:còn\s+)?(?:ngày\s+)?\d{1,2}[/-]\d{1,2}(?:[/-]\d{4})?(?:\s+thì sao)?[?!.]*$/iu.test(message.trim());
  if (context && (datedFollowUp || changedSubject || shortLive.test(text))) {
    delete context.pending;
    if (!previousSubject && !changedSubject && !(datedFollowUp && !previousPeriod && /^(?:tuan|nam|thang) /.test(text))) return 'Bạn muốn xem thông tin về thiết bị hoặc cảm biến nào?';
    if (datedFollowUp || changedSubject) {
      text = `lich su ${changedSubject ?? previousSubject ?? 'tong quan nha'} ${text}`;
    } else {
      context.subject = previousSubject;
      return readLive(bridge?.snapshot() ?? {}, previousSubject) ??
        'Bạn muốn xem trạng thái hiện tại của thiết bị hoặc cảm biến nào?';
    }
  }
  if (context && liveTopic && !datedFollowUp) {
    const reply = readLive(bridge?.snapshot() ?? {}, liveTopic);
    if (reply) {
      delete context.pending;
      context.subject = liveTopic;
      return reply;
    }
  }
  if (context) {
    const pending = context.pending;
    delete context.pending;
    const group = /^(bat|mo|tat) (?:ca hai|ca hai cai)(?: di| nhe)?$/.exec(text);
    const short = /^(bat|mo|tat)(?: (?:no|di|len|lai|nhe))*$/.exec(text);
    if (canAct && group && previousDevices?.length === 2) {
      const labels = devicePatterns.filter(device => previousDevices.includes(device[3]))
        .map(device => normalizeVietnamese(device[2]));
      text = group[1] + ' ' + labels.join(' va ');
    } else if (canAct && short) {
      if (correction.correctedControlVerb) return 'Bạn muốn bật hay tắt thiết bị? Hãy viết lại lệnh, ví dụ “bật quạt”.';
      const target = devicePatterns.find(device => device[3] === previousDevice ||
        normalizeVietnamese(device[2]) === previousSubject);
      if (!target) {
        context.pending = short[1];
        return 'Bạn muốn bật hoặc tắt thiết bị nào? Smart Home có quạt, đèn phòng và đèn sân.';
      }
      text = short[1] + ' ' + normalizeVietnamese(target[2]);
    } else if (canAct && pending) {
      const { found, rest } = identifyDevices(text);
      if (found.length === 1 && !rest.trim()) text = pending + ' ' + text;
    }
  }
  const intent = classifyHomeIntent(message);
  const { found } = identifyDevices(text);
  const genericReport = /^(?:cho (?:toi|minh) |xem )?(?:lich su|bao cao|thong ke|du lieu) (?:cua )?(?:tuan|thang|nam)\b/.test(text);
  const hasHomeSubject = found.length || genericReport || homeSafety.test(text) || /\b(nha|phong|nhiet do|bao nhieu do|do am|anh sang|lux|gas|khi ga|lua|bao chay|cua|rfid|ra vao|quet the|ca the|tong quan|moi truong|esp32|thiet bi)\b/.test(text);
  if (!hasHomeSubject && !(wantsUsage(text) && /\b(tuan|thang) (?:nay|truoc)\b/.test(text))) return null;
  if (allowControl && !correction.correctedControlVerb && !/[?？]/u.test(message)) {
    const scheduled = await scheduleTimer(text, bridge);
    if (scheduled) return scheduled;
    if (leadingTimer.test(text) && !/\b(dung|khong|neu|chua|da|dang)\b/.test(text)) {
      return 'Chưa đặt được hẹn. Hãy nói rõ thiết bị và thời lượng, ví dụ “5 giây nữa bật đèn và quạt”.';
    }
  }
  const dayRanking = /\b(nhieu|it) nhat\b/.exec(text);
  const rankedDay = dayRanking && /\bngay(?: [a-z]+){0,3} nao\b/.test(text)
    ? (dayRanking[1] === 'it' ? 'leastUsedDay' : 'mostUsedDay') : false;
  const usage = wantsUsage(text) ? (rankedDay || true)
    : previousPeriod?.usage && (datedFollowUp || changedSubject || usageFollowUp);
  const historical = usage || /\b(lich su|nhat ky|thong ke|bao lau|bao nhieu lan|may lan|so lan|may phut|trung binh|cao nhat|thap nhat|hom qua|hom kia|sang nay|tuan nay|tuan truoc|nam nay|nam truoc|thang nay|thang truoc|thang \d{1,2}|ngay \d)\b/.test(text) ||
    /\b(?:nam (?:ngoai|\d{4})|tuan vua roi)\b/.test(text) || /\d{1,2}[/-]\d{1,2}/.test(message) || (intent === 'history' && /\b(hom nay|du lieu)\b/.test(text) && !/\b(dang|chua|luc nay)\b/.test(text));
  if (historical || genericReport || /\btuan (?:thu |so )?\d{1,2}\b/.test(text)) {
    const subject = readSubject(text);
    const query = historyQuery(message, text, now);
    if (!query) return 'Bạn muốn tra ngày, tuần, tháng hay năm nào?';
    const explicitPeriod = /\b(?:ngay|hom|sang|tuan|thang|nam) (?:nay|qua|kia|truoc|ngoai|\d+)\b/.test(text) || /\d[/-]\d/.test(message);
    if (usage && !explicitPeriod && !changedSubject) {
      query.period = previousPeriod?.period ?? 'week';
      if (previousPeriod) query.date = previousPeriod.date;
    }
    const allDevices = /\b(?:cac|moi|tat ca|nhung) thiet bi\b|\bthiet bi (?:khac|kia)\b/.test(text);
    if (usage && allDevices && found.length) query.entity = 'all';
    const entities = usage && !allDevices && query.group === 'devices' && found.length
      ? found.map(([key])=>key) : undefined;
    if (context) context.subject = query.entity === 'fan_speed' ? 'toc do quat' : subject ??
      (query.group === 'all' ? 'tong quan nha' : query.group === 'devices' && (!found.length || usage) ? 'thiet bi' : undefined);
    if (context && usage && query.group === 'devices') context.subject = entities?.length
      ? found.map(([, ,label])=>normalizeVietnamese(label)).join(' va ') : 'thiet bi';
    const morning = changedSubject ? previousPeriod.morning : /\bsang nay\b/.test(text);
    if (changedSubject) {
      query.period = previousPeriod.period;
      query.date = previousPeriod.date;
    }
    try {
      queryPeriod(query, now);
    } catch {
      return 'Khoảng thời gian cần tra không hợp lệ hoặc chưa tới. Bạn muốn xem kỳ nào?';
    }
    if (!historyReader) return 'Chưa kết nối được lịch sử Supabase.';
    try {
      if (/\b(so sanh|doi chieu)\b/.test(text) && /\bhom nay\b/.test(text) && /\bhom qua\b/.test(text)) {
        const today = new Date(now.getTime() + 7 * 3600000).toISOString().slice(0, 10);
        const queries = [query, { ...query, period: 'day', date: today }];
        return renderHistory(await Promise.all(queries.map(item => historyReader.read(item))));
      }
      if (context?.subject) context.period = { period: query.period, date: query.date, morning, usage };
      return renderHistory([await historyReader.read(query, { morning, usage, entities })]);
    }
    catch { return 'Chưa đọc được lịch sử. Kiểm tra ngày cần tra và kết nối Supabase.'; }
  }
  const actionText = text.replace(arrival, '');
  if (/^(?:ban )?(?:dung|khong) (?:bat|mo|tat|dong)\b/.test(actionText)) return 'Đã hiểu. Mình không gửi lệnh điều khiển.';
  const doorText = /^hội\s+đóng\s+cửa\s+đi[.!\s]*$/iu.test(message.trim()) ? 'dong cua di' : actionText;
  const doorAction = canAct && doorCommand.exec(doorText)?.[1];
  if (doorAction) {
    if (!bridge?.setDoor) return 'Bộ thu MQTT chưa sẵn sàng điều khiển cửa.';
    try {
      await bridge.setDoor(doorAction === 'mo' ? 'open' : 'close');
      if (context) context.subject = 'cua';
      return `ESP32 xác nhận đã gửi tín hiệu ${doorAction === 'mo' ? 'mở' : 'đóng'} cửa.`;
    } catch (error) {
      return `Lệnh cửa: ${error.message}`;
    }
  }
  if (/\bco the (?:bat|mo|tat)\b|\b(?:bat|mo|tat)\b.*\bduoc (?:khong|chu)\b/.test(text)) {
    const request = politeRequest.exec(text);
    const targets = request && identifyDevices(request[2]);
    const leftover = targets?.rest.replace(/\b(va|voi|het|tat ca|trong nha|trong phong|trong|o nha|luon|cai|chiec|cac)\b/g, '').trim();
    if (context && allowControl && targets?.found.length && !leftover) {
      const verb = request[1] === 'tat' ? 'tắt' : 'bật';
      context.pendingCommand = { text: `${request[1]} ${targets.found.map(([, , label]) => normalizeVietnamese(label)).join(' va ')}`,
        until: Date.now() + 60000 };
      return `Bạn muốn mình ${verb} ${targets.found.map(([, , label]) => label).join(' và ')} ngay bây giờ? Trả lời “có” để thực hiện.`;
    }
    return 'Bạn hãy nói rõ lệnh, ví dụ “bật quạt” hoặc “tắt đèn sân”.';
  }
  if (canAct && /\b(bat|mo|tat)\b/.test(actionText) && !/\b(dung|khong|neu|chua|da|dang)\b/.test(actionText)) {
    if (correction.correctedControlVerb) return 'Bạn muốn bật hay tắt thiết bị? Hãy viết lại lệnh, ví dụ “bật quạt”.';
    const reply = await control(actionText, bridge, context, fanSpeed, fanText);
    if (reply) {
      const confirmed = devicePatterns.find(device => device[3] === context?.device);
      if (confirmed) context.subject = normalizeVietnamese(confirmed[2]);
      return reply;
    }
  }
  if (!/[?？]/u.test(message) && !/\b(dang|da|chua|khong|neu)\b/.test(actionText) &&
      (directOutput.test(actionText) || /^(?:mo|dong) cua\b/.test(actionText) || leadingTimer.test(text))) {
    return allowControl ? 'Chưa gửi được lệnh. Hãy nói rõ thiết bị và thao tác cần thực hiện.'
      : 'Điều khiển thiết bị chưa được bật cho phiên này.';
  }
  if (intent !== 'other' || found.length || homeSafety.test(text) || homeOverview.test(text) || /\b(bao nhieu|the nao|hien gio|hien tai|tong quan|luc nay|nong|lanh|du sang)\b/.test(text)) {
    const reply = readLive(bridge?.snapshot() ?? {}, text);
    if (reply && context) context.subject = homeSafety.test(text) ? 'an toan'
      : homeOverview.test(text) ? 'tong quan' : readSubject(text);
    return reply;
  }
  return null;
}
