import { queryPeriod, renderHistory } from './ai-history.mjs';
import { classifyHomeIntent, correctHomeTypos, normalizeVietnamese } from './home-intents.mjs';

const devicePatterns = [
  ['porch_light', /\bden (?:san|hien|ngoai san|ngoai troi|phia truoc)\b/, 'đèn sân', 'setPorchLight'],
  ['light', /\bden(?: trong nha| chinh| phong(?: khach)?)?\b/, 'đèn phòng', 'setLight'],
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
const shortPeriod = /^(?:con |the )?(?:hom nay|hom qua|hom kia|sang nay|tuan (?:nay|truoc)|thang (?:nay|truoc|\d{1,2})(?: nam \d{4})?|ngay \d{1,2} thang \d{1,2}(?: nam \d{4})?)(?: thi sao| (?:thi )?the nao)?$/;
const topicFollowUp = /^(?:con|the) (.+?)(?: thi sao| (?:thi )?the nao)?$/;
const homeOverview = /\b(?:tong quan|(?:tinh trang|trang thai) (?:ngoi |can )?nha|moi truong|tat ca|nha.*the nao)\b/;
const homeSafety = /\b(?:an toan|an ninh|nha (?:toi |minh )?co canh bao gi)\b/;
const shortLive = /^(?:con )?(?:(?:bay gio|hien gio|hien tai|luc nay|gio)(?: thi sao| the nao| sao roi)?|no (?:thi sao|the nao|sao roi)|(?:no )?dang (?:bat|tat|mo|dong)(?: chua| khong)?)$/;
const doorCommand = /^(?:(?:ban|hay|lam on|phien ban|nho ban|cho toi|giup toi|giup minh) )*(mo|dong)(?: (?:ra|lai))? cua(?: chinh| ra vao)?(?: (?:ra|lai|di|nhe|ngay|cho toi|cho minh|giup toi|giup minh|gium toi|gium minh))*$/;
const shortDoorCommand = /^(?:(?:hay|ban|giup toi|giup minh) )*(mo|dong)(?: (?:no|ra|lai|di|nhe|ngay|cho toi|cho minh|giup toi|giup minh))*$/;
const timerCommand = /^(?:(?:ban|hay|lam on|nho ban|giup toi|giup minh) )*(?:hen(?: gio)? )?(bat|mo|tat) (.+?)(?: (?:di|nhe|giup toi|giup minh))*$/;
const leadingTimer = /^(?:(?:hen(?: gio)?|hay|lam on) )*(?:sau )?((?:\d+|khong|mot|hai|ba|bon|tu|nam|lam|sau|bay|tam|chin|muoi)(?: [\w]+)*? (?:gio|phut|giay))(?: nua)? (?:thi )?((?:bat|mo|tat) .+)$/;
const arrival = /^(?:(?:toi|minh|em|anh|chi|con) )?(?:da |vua )?(?:ve (?:(?:den |toi )?nha )?|(?:vo|vao) nha )roi /;
const directOutput = /^(?:(?:ban|hay|lam on|phien ban|nho ban|tuan nho|cho toi|giup toi|giup minh) )*(bat|mo|tat) (?:ngay )?(.+)$/;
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

async function scheduleTimer(text, bridge) {
  const leading = leadingTimer.exec(text);
  const match = timerCommand.exec(leading ? leading[2] : text);
  if (!match) return null;
  const [, action, targetsAndTime] = match;
  const { found, rest } = identifyDevices(targetsAndTime);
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
  if (!bridge?.setTimer) return 'Bộ thu MQTT chưa sẵn sàng đặt hẹn giờ.';
  const direction = action === 'tat' ? 'off' : 'on';
  const verb = direction === 'on' ? 'bật' : 'tắt';
  const hours = Math.floor(duration / 3600);
  const minutes = Math.floor(duration / 60) % 60;
  const seconds = duration % 60;
  const wait = [hours && `${hours} giờ`, minutes && `${minutes} phút`,
    seconds && `${seconds} giây`].filter(Boolean).join(' ');
  const results = [];
  for (const [key, , label] of found) {
    try {
      await bridge.setTimer(key, direction, duration);
      results.push(`ESP32 xác nhận hẹn ${verb} ${label} sau ${wait}.`);
    } catch (error) {
      results.push(`Hẹn ${verb} ${label}: ${error.message}`);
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
    lines.push('Cửa: ' + (snapshot.door_open === true ? 'đang mở' : snapshot.door_open === false ? 'đang đóng' : 'chưa có trạng thái mới'));
  }
  if (safety) {
    const doorAlarm = snapshot.door_alarm;
    lines.push('Cảnh báo cửa: ' + (doorAlarm === true ? 'đang báo động' : doorAlarm === false ? 'không có báo động' : 'chưa có dữ liệu mới'));
  }
  for (const [key, , label] of summary ? devicePatterns : found) lines.push(`${label[0].toUpperCase() + label.slice(1)}: ${state(snapshot[key])}`);
  if (summary || safety || /\b(online|offline|ket noi)\b/.test(text)) lines.push('ESP32: ' + (snapshot.online ? 'đang gửi dữ liệu' : 'chưa nhận được bản tin mới'));
  return lines.length ? lines.join('\n') : null;
}

function historyQuery(original, text, now) {
  const local = new Date(now.getTime() + 7 * 3600000);
  const byMonth = /\bthang (nay|truoc|\d{1,2})(?: nam (\d{4}))?\b/.exec(text);
  const byDay = /\b(\d{1,2})[/-](\d{1,2})(?:[/-](\d{4}))?\b/.exec(original) ??
    /\bngay (\d{1,2}) thang (\d{1,2})(?: nam (\d{4}))?\b/.exec(text);
  let date = local.toISOString().slice(0, 10);
  let period = 'day';
  if (byDay) {
    date = `${byDay[3] ?? local.getUTCFullYear()}-${byDay[2].padStart(2, '0')}-${byDay[1].padStart(2, '0')}`;
  } else if (byMonth) {
    period = 'month';
    if (byMonth[1] === 'truoc') {
      date = new Date(Date.UTC(local.getUTCFullYear(), local.getUTCMonth() - 1, 1)).toISOString().slice(0, 10);
    } else if (byMonth[1] !== 'nay') {
      date = `${byMonth[2] ?? local.getUTCFullYear()}-${byMonth[1].padStart(2, '0')}-01`;
    }
  } else if (/\bhom (qua|kia)\b/.test(text)) {
    const daysBack = /\bhom kia\b/.test(text) ? 2 : 1;
    date = new Date(local.getTime() - daysBack * 86400000).toISOString().slice(0, 10);
  } else if (/\b(tuan|nam nay|nam truoc|cac ngay)\b/.test(text)) {
    return null;
  }
  const { found } = identifyDevices(text);
  let group = 'all', entity = 'all';
  if (found.length) { group = 'devices'; entity = found.length === 1 ? found[0][0] : 'all'; }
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

async function control(text, bridge, context) {
  const parts = text.split(/\s+(?:va|roi|voi)\s+(?=(?:bat|mo|tat) )/);
  const commands = [];
  for (const part of parts) {
    const match = directOutput.exec(part);
    if (!match) return null;
    const [, action, targets] = match;
    const all = /^(?:het|tat ca) (?:cac )?thiet bi(?: di| nhe)?$/.test(targets);
    const { found, rest } = all ? { found: devicePatterns, rest: '' } : identifyDevices(targets);
    const extra = rest.replace(/\b(va|voi|het|tat ca|cho toi|giup toi|giup minh|gium minh|gium toi|ho|minh|len|di|nhe|nha)\b/g, '').trim();
    if (!found.length || extra) {
      if (parts.length === 1 && /^(?:(?:cai|thiet bi)(?: nay| do)?|nhe|di)$/.test(targets) && context) {
        context.pending = action;
      }
      return 'Bạn muốn bật hoặc tắt thiết bị nào? IotHome có quạt, đèn phòng và đèn sân.';
    }
    for (const [, , label, method] of found) commands.push({ label, method, state: action === 'tat' ? 'off' : 'on' });
  }
  const results = [];
  if (context) delete context.device;
  if (!bridge) return 'Bộ thu MQTT của IotHome chưa hoạt động.';
  const confirmed = new Set();
  for (const command of commands) {
    const { label, method, state } = command;
    try {
      await bridge[method](state);
      confirmed.add(method);
      results.push(`ESP32 xác nhận đã ${state === 'on' ? 'bật' : 'tắt'} ${label}.`);
    } catch (error) {
      results.push(`Lệnh ${label}: ${error.message}`);
      break;
    }
  }
  if (context && confirmed.size === 1) context.device = [...confirmed][0];
  if (context && confirmed.size > 1) context.devices = [...confirmed];
  return results.join('\n');
}

export async function handleHomeMessage(message, bridge, { historyReader, now = new Date(), allowControl = true, context } = {}) {
  let text = normalizeVietnamese(message.replace(/(^|\s)của(?=\s|$)/giu, '$1')
    .replace(/\bmúa\b/giu, 'muas')
    .replace(/(^|\s)sáu(?=\s+(?:giờ|phút|giây)(?:\s|$|[.!?]))/giu, (_, space) => space + '6'))
    .replace(/ (?:a|ah)$/, '');
  const correction = correctHomeTypos(text);
  text = correction.text;
  text = text.replace(/^(?:ban )?cho (quat(?: may| gio| dien)?) chay( di| nhe)?$/, 'bat $1')
    .replace(/^ngung (quat\b)/, 'tat $1')
    .replace(/^bat lai /, 'bat ')
    .replace(/\b(den(?: phong| chinh)?|quat(?: may| gio| dien)?) (?:muas|cung luc voi) (?=(?:den|quat)\b)/g, '$1 voi ');
  const previousSubject = context?.subject;
  const previousPeriod = context?.period;
  const previousDevice = context?.device;
  const previousDevices = context?.devices;
  const canAct = allowControl && !/[?？]/u.test(message);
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
  const changedSubject = previousPeriod && shortSubject(text);
  const liveTopic = !previousPeriod && shortSubject(text);
  const datedFollowUp = shortPeriod.test(text) ||
    /^(?:còn\s+)?(?:ngày\s+)?\d{1,2}[/-]\d{1,2}(?:[/-]\d{4})?(?:\s+thì sao)?[?!.]*$/iu.test(message.trim());
  if (context && (datedFollowUp || changedSubject || shortLive.test(text))) {
    delete context.pending;
    if (!previousSubject && !changedSubject) return 'Bạn muốn xem thông tin về thiết bị hoặc cảm biến nào?';
    if (datedFollowUp || changedSubject) {
      text = `lich su ${changedSubject ?? previousSubject} ${text}`;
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
        return 'Bạn muốn bật hoặc tắt thiết bị nào? IotHome có quạt, đèn phòng và đèn sân.';
      }
      text = short[1] + ' ' + normalizeVietnamese(target[2]);
    } else if (canAct && pending) {
      const { found, rest } = identifyDevices(text);
      if (found.length === 1 && !rest.trim()) text = pending + ' ' + text;
    }
  }
  const intent = classifyHomeIntent(message);
  const { found } = identifyDevices(text);
  const hasHomeSubject = found.length || homeSafety.test(text) || /\b(nha|phong|nhiet do|bao nhieu do|do am|anh sang|lux|gas|khi ga|lua|bao chay|cua|rfid|ra vao|quet the|ca the|tong quan|moi truong|esp32|thiet bi)\b/.test(text);
  if (!hasHomeSubject) return null;
  if (allowControl && !correction.correctedControlVerb && !/[?？]/u.test(message)) {
    const scheduled = await scheduleTimer(text, bridge);
    if (scheduled) return scheduled;
    if (leadingTimer.test(text) && !/\b(dung|khong|neu|chua|da|dang)\b/.test(text)) {
      return 'Chưa đặt được hẹn. Hãy nói rõ thiết bị và thời lượng, ví dụ “5 giây nữa bật đèn và quạt”.';
    }
  }
  const historical = /\b(lich su|nhat ky|thong ke|bao lau|bao nhieu lan|may lan|so lan|may phut|trung binh|cao nhat|thap nhat|hom qua|hom kia|sang nay|tuan nay|tuan truoc|nam nay|nam truoc|thang nay|thang truoc|thang \d{1,2}|ngay \d)\b/.test(text) ||
    /\d{1,2}[/-]\d{1,2}/.test(message) || (intent === 'history' && /\b(hom nay|du lieu)\b/.test(text) && !/\b(dang|chua|luc nay)\b/.test(text));
  if (historical) {
    const subject = readSubject(text);
    if (context) context.subject = subject;
    if (subject === 'anh sang') return 'IotHome hiện chỉ có chỉ số ánh sáng trực tiếp. Bạn muốn xem ánh sáng lúc này không?';
    const query = historyQuery(message, text, now);
    if (!query) return 'Bạn hãy chọn một ngày hoặc một tháng cụ thể để mình tra lịch sử.';
    const morning = changedSubject ? previousPeriod.morning : /\bsang nay\b/.test(text);
    if (changedSubject) {
      query.period = previousPeriod.period;
      query.date = previousPeriod.date;
    }
    try {
      queryPeriod(query, now);
    } catch {
      return 'Ngày hoặc tháng cần tra không hợp lệ hoặc chưa tới. Bạn muốn xem kỳ nào?';
    }
    if (!historyReader) return 'Chưa kết nối được lịch sử Supabase.';
    try {
      if (/\b(so sanh|doi chieu)\b/.test(text) && /\bhom nay\b/.test(text) && /\bhom qua\b/.test(text)) {
        const today = new Date(now.getTime() + 7 * 3600000).toISOString().slice(0, 10);
        const queries = [query, { ...query, period: 'day', date: today }];
        return renderHistory(await Promise.all(queries.map(item => historyReader.read(item))));
      }
      if (context?.subject) context.period = { period: query.period, date: query.date, morning };
      return renderHistory([await historyReader.read(query, { morning })]);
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
  if (/\bco the (?:bat|mo|tat)\b/.test(text)) return 'Bạn hãy nói rõ lệnh, ví dụ “bật quạt” hoặc “tắt đèn sân”.';
  if (canAct && /\b(bat|mo|tat)\b/.test(actionText) && !/\b(dung|khong|neu|chua|da|dang)\b/.test(actionText)) {
    if (correction.correctedControlVerb) return 'Bạn muốn bật hay tắt thiết bị? Hãy viết lại lệnh, ví dụ “bật quạt”.';
    const reply = await control(actionText, bridge, context);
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
