import { normalizeVietnamese } from './home-intents.mjs';

const deviceNames = new Map([
  ['den phong', 'light'], ['den trong nha', 'light'], ['den trong phong', 'light'],
  ['quat', 'fan'], ['quat may', 'fan'], ['quat dien', 'fan'],
]);
const devicePattern = [...deviceNames.keys()].join('|');
const amount = '(\\d+|mot|hai|ba|bon|nam|sau|bay|tam|chin|muoi|muoi [a-z]+|[a-z]+ muoi(?: [a-z]+)?) (giay|phut|gio)';
const immediate = new RegExp(`^(bat|mo|tat) (${devicePattern})(?: ngay| di| nhe)?$`);
const delayed = new RegExp(`^(?:hen (?:gio )?)?(bat|mo|tat) (${devicePattern}) sau ${amount}(?: nua| di| nhe)?$`);
const leadingDelay = new RegExp(`^(?:sau )?${amount}(?: nua)? (?:thi )?((?:bat|mo|tat) .+)$`);
const fanLevels = {nhe: [215, 'nhẹ'], vua: [235, 'vừa'], manh: [255, 'mạnh'],
  '1': [215, 'nhẹ'], '2': [235, 'vừa'], '3': [255, 'mạnh']};
const keepRunning = new RegExp(`^giu (${devicePattern}) (?:chay|bat) them ${amount} (?:roi|sau do) tat(?: di| nhe)?$`);
const digits = new Map('khong mot hai ba bon nam sau bay tam chin'.split(' ').map((word, index) => [word, index]));
const separator = /^(?:va|roi|sau do|tiep den|ke tiep|dong thoi|con) /;
const unsupported = /[?？]|(?:^| )(?:(?:dung|khong) (?:bat|mo|tat|giu|hen)|neu|tru khi|thay vi|huy|cua chinh|den san|den hien)(?: |$)/u;

function secondsOf(number, unit) {
  let value = /^\d+$/.test(number) ? Number(number) : digits.get(number);
  const tens = /^(?:([a-z]+) )?muoi(?: ([a-z]+))?$/.exec(number);
  if (tens) value = (tens[1] ? digits.get(tens[1]) : 1) * 10 +
    (tens[2] ? digits.get(tens[2]) : 0);
  return value * {giay: 1, phut: 60, gio: 3600}[unit];
}

function stepFromPhrase(phrase) {
  let text = normalizeVietnamese(phrase).replace(separator, '')
    .replace(/^(?:(?:hay|lam on|giup toi|giup minh) )+/, '');
  const leading = leadingDelay.exec(text);
  if (leading) text = leading[3];
  const setting = / (?:o )?(?:muc(?: do)?|toc do) (nhe|vua|manh|[123])(?: di| nha)?$/.exec(text);
  const speed = setting && fanLevels[setting[1]];
  if (setting) text = text.slice(0, setting.index);
  const keep = keepRunning.exec(text);
  if (keep) return {device: deviceNames.get(keep[1]), state: 'off', delay: secondsOf(keep[2], keep[3]), scheduled: true};
  const match = immediate.exec(text) ?? (!leading && delayed.exec(text));
  if (!match) return null;
  const device = deviceNames.get(match[2]);
  const state = match[1] === 'tat' ? 'off' : 'on';
  if (speed && (device !== 'fan' || state !== 'on')) return null;
  const timing = leading ? leading.slice(1, 3) : match.slice(3, 5);
  return {
    device, state, speed,
    delay: timing[0] ? secondsOf(...timing) : 0, scheduled: Boolean(timing[0]),
  };
}

function explainMissingStep(phrase) {
  if (!new RegExp(`\\b(?:${devicePattern})\\b`).test(phrase)) {
    return 'Bạn muốn điều khiển đèn phòng hay quạt ở đoạn đó?';
  }
  if (!/\b(?:bat|mo|tat)\b/.test(phrase) || (/\bgiu\b/.test(phrase) && !/\btat\b/.test(phrase))) {
    return 'Sau khi chờ, bạn muốn bật hay tắt thiết bị đó?';
  }
  if (/\b(?:hen|sau|them)\b/.test(phrase) && !new RegExp(`\\b${amount}\\b`).test(phrase)) {
    return 'Bạn muốn hẹn sau bao lâu? Hãy nói cả số và đơn vị giây, phút hoặc giờ.';
  }
  return 'Mình chưa rõ thứ tự thao tác. Bạn hãy nói thiết bị nào cần chạy ngay và thiết bị nào cần hẹn.';
}

export function isCompoundOutput(message) {
  if (typeof message !== 'string' || message.length > 1200) return false;
  const text = normalizeVietnamese(message);
  if (!/^(?:(?:hay|lam on|giup toi|giup minh|dung|khong) )*(?:bat|mo|tat|giu|hen)\b.*\b(?:den|quat)\b/.test(text)) return false;
  const hasTiming = /\b(?:sau|them|hen)\b/.test(text) || new RegExp(`\\b${amount} nua\\b`).test(text);
  const hasBoundary = /[,;]/.test(message) || /\b(?:va|roi|sau do|tiep den|ke tiep|dong thoi|con)\b/.test(text);
  return hasTiming && hasBoundary && (text.match(/\b(?:bat|mo|tat|giu)\b/g)?.length ?? 0) >= 2;
}

export function validateCompound(message, phrases) {
  const text = normalizeVietnamese(message);
  if (/[?？]/u.test(message) || unsupported.test(text)) {
    return {error: 'Bạn muốn thực hiện lệnh nào? Hãy nêu rõ từng thiết bị, thao tác và thời gian, nếu có.'};
  }
  const normalized = Array.isArray(phrases) && phrases.length >= 1 && phrases.length <= 4 &&
    phrases.every(phrase => typeof phrase === 'string') && phrases.map(normalizeVietnamese);
  if (!normalized || normalized.join(' ') !== text) {
    return {error: 'Mình chưa tách được câu lệnh. Bạn hãy nói rõ từng thao tác và thiết bị.'};
  }
  const command = {};
  const details = [];
  for (const phrase of normalized) {
    const step = stepFromPhrase(phrase);
    if (!step) {
      return {error: explainMissingStep(phrase)};
    }
    const {device, state, delay, scheduled, speed} = step;
    if (!Number.isInteger(delay) || delay < (scheduled ? 1 : 0) || delay > 86400) {
      return {error: 'Bạn muốn hẹn sau bao lâu? Thời lượng hỗ trợ từ 1 giây đến 24 giờ.'};
    }
    const key = delay ? `${device}_${state}_timer_s` : device;
    if (Object.hasOwn(command, key)) return {error: 'Có hai thao tác trùng hoặc mâu thuẫn. Bạn muốn thiết bị thực hiện thao tác nào?'};
    command[key] = delay || state;
    if (speed) command[delay ? 'fan_on_timer_speed' : 'fan_speed'] = speed[0];
    const name = device === 'light' ? 'đèn phòng' : 'quạt';
    const action = state === 'on' ? 'bật' : 'tắt';
    const wait = delay % 60 === 0 ? `${delay / 60} phút` : `${delay} giây`;
    const operation = `${action} ${name}${speed ? ' mức ' + speed[1] : ''}`;
    details.push(delay ? `hẹn ${operation} sau ${wait}` : operation);
  }
  for (const device of ['light', 'fan']) {
    if (command[`${device}_on_timer_s`] > 0 && command[`${device}_off_timer_s`] > 0 &&
        command[`${device}_off_timer_s`] <= command[`${device}_on_timer_s`]) {
      return {error: 'Thời điểm hẹn tắt phải sau thời điểm hẹn bật. Bạn muốn hẹn lại thế nào?'};
    }
  }
  return {command, details};
}

export function localCompound(message) {
  if (!isCompoundOutput(message)) return null;
  const text = normalizeVietnamese(message);
  if (/[?？]/u.test(message) || unsupported.test(text)) return validateCompound(message, []);
  const clauses = text.split(/\s+(?=(?:va|roi|sau do|con)\s+(?:(?:bat|mo|tat|giu|hen)\s+(?:den|quat)|(?:sau\s+)?(?:\d+|[a-z]+(?:\s+muoi)?)(?:\s+[a-z]+)?\s+(?:giay|phut|gio)(?:\s+nua)?\s+(?:thi\s+)?(?:bat|mo|tat)\s+))/u);
  if (clauses.length === 1) clauses.splice(0, 1, ...message.split(/[,;]/u)
    .map(part => part.trim()).filter(Boolean);
  );
  const plan = validateCompound(message, clauses);
  return plan.command ? plan : null;
}

export async function applyCompound(plan, bridge) {
  if (plan.error) return plan.error;
  if (!bridge?.applyCompound) return 'Bộ thu MQTT chưa sẵn sàng gửi lệnh.';
  try {
    await bridge.applyCompound(plan.command);
    return `ESP32 đã xác nhận: ${plan.details.join(' và ')}.`;
  } catch (error) {
    return `Chưa xác nhận được lệnh. ${error.message}`;
  }
}
