// Vietnamese understanding for read-only home questions.
// Produces a structured request (subjects, aggregations, time ranges); never actuates devices.
import { DAY_MS, dayStart, localParts, shortDate, todayStart } from './vi-time.mjs';

/** Lower-case, fold accents, keep digit separators (19/12, 8:30). Resolves accent-only collisions first. */
export function foldVietnamese(message) {
  let text = String(message ?? '').normalize('NFC').toLowerCase();
  text = text
    .replace(/(^|[^\p{L}])của(?=[^\p{L}]|$)/gu, '$1 ')            // possessive “của” ≠ door “cửa”
    .replace(/(^|[^\p{L}])lựa(?=[^\p{L}]|$)/gu, '$1 luachon ')     // “lựa” (choose) ≠ fire “lửa”
    .replace(/(^|[^\p{L}])cháy(?=[^\p{L}]|$)/gu, '$1 hoachay ')    // fire “cháy” ≠ running “chạy”
    .replace(/(^|[^\p{L}])tối(?=[^\p{L}]|$)/gu, '$1 buoitoi ')     // evening “tối” ≠ “tôi”
    .replace(/(^|[^\p{L}])đến(?=[^\p{L}]|$)/gu, '$1 toi ')         // “đến” (until) ≠ lamp “đèn”
    .replace(/(^|[^\p{L}])nhé(?=[^\p{L}]|$)/gu, '$1 ')             // polite “nhé” ≠ fan speed “nhẹ”
    .replace(/(^|[^\p{L}])gà(?=[^\p{L}]|$)/gu, '$1 conga ')        // “gà” ≠ gas “ga”
    .replace(/(^|[^\p{L}])ơi(?=[^\p{L}]|$)/gu, '$1 oi ')
    .replace(/(^|[^\p{L}])mấy(?=[^\p{L}]|$)/gu, '$1 may ');
  text = text.normalize('NFD').replace(/\p{M}/gu, '').replace(/đ/g, 'd');
  text = text.replace(/\bkhi ghe\b/g, 'khi gas');
  text = text.replace(/(\d)\s*[/.-]\s*(?=\d)/g, '$1/').replace(/(\d)\s*:\s*(?=\d)/g, '$1:')
    .replace(/(\d)\s*h\b/g, '$1 gio ').replace(/(\d)\s*h(\d{1,2})\b/g, '$1:$2');
  return text.replace(/[^a-z0-9/:]+/g, ' ').replace(/(^|\s)[/:]+|[/:]+(?=\s|$)/g, ' ').replace(/\s+/g, ' ').trim();
}

const abbreviations = new Map(Object.entries({
  ko: 'khong', k: 'khong', kh: 'khong', khg: 'khong', hok: 'khong', hong: 'khong', khum: 'khong', kg: 'khong', hem: 'khong',
  bn: 'bao nhieu', bnh: 'bao nhieu', bnhieu: 'bao nhieu', baonhieu: 'bao nhieu',
  nd: 'nhiet do', ndo: 'nhiet do', nhietdo: 'nhiet do', doam: 'do am', da: 'da',
  hnay: 'hom nay', hn: 'hom nay', homnay: 'hom nay', hqua: 'hom qua', hq: 'hom qua', homqua: 'hom qua', hkia: 'hom kia', hum: 'hom',
  tb: 'trung binh', ss: 'so sanh', ntn: 'nhu the nao', j: 'gi', dc: 'duoc', r: 'roi', vs: 'voi',
  max: 'cao nhat', min: 'thap nhat', avg: 'trung binh', temp: 'nhiet do', tg: 'thoi gian', thg: 'thang',
  esp: 'esp32', lan: 'lan', bgio: 'bay gio', bh: 'bay gio', hientai: 'hien tai', cb: 'canh bao',
  quac: 'quat', quas: 'quat', qat: 'quat', dent: 'den', gaz: 'gas', gat: 'gas',
}));
// Words used to repair Telex leftovers (“quatj”), doubled letters (“nhieet”) and swaps (“qaut”).
const vocabulary = new Set(('nhiet do am anh sang lux gas ga khi ro ri lua hoachay khoi cua den quat san hien phong ' +
  'bat tat mo dong chay hoat dong canh bao trung binh cao thap nhat lon nho bao nhieu lan lau gio phut giay ' +
  'hom nay qua kia tuan thang nam ngay sang trua chieu dem hien tai bay luc khong chua dang roi so sanh voi ' +
  'tang giam thoi gian tong cong ket noi mat an toan nguy hiem trong nha cuoi gan dau tien nong lanh esp32 ' +
  'thiet bi lich su dot luot truoc ngoai vua dien may xem cho biet kiem tra muc toc').split(' '));

function repairToken(token) {
  if (vocabulary.has(token) || /\d/.test(token)) return token;
  const squeezed = token.replace(/([a-z])\1+/g, '$1');
  if (vocabulary.has(squeezed)) return squeezed;
  const telex = token.replace(/[sfrxj]$/, '');
  if (telex !== token && vocabulary.has(telex)) return telex;
  if (token.length >= 4) {
    for (let i = 0; i < token.length - 1; i++) {
      const swapped = token.slice(0, i) + token[i + 1] + token[i] + token.slice(i + 2);
      if (vocabulary.has(swapped)) return swapped;
    }
  }
  return token;
}

export function correctText(folded) {
  return folded.split(' ').filter(Boolean)
    .map(token => abbreviations.get(token) ?? repairToken(token)).join(' ')
    .replace(/\bnhiet (?!do)/g, 'nhiet do ').replace(/\bnhiet$/, 'nhiet do')
    .replace(/\bden (?:xang|xanh|ngoai xanh)\b(?! (?:la|duong|lam))/g, 'den san')
    .replace(/\bdiem (?:xang|xanh|san)\b/g, 'den san')   // speech recognition: “điểm xăng” ≈ “đèn sân”
    .replace(/\s+/g, ' ').trim();
}

// ---------------------------------------------------------------- numbers
const digits = { khong: 0, mot: 1, hai: 2, ba: 3, bon: 4, tu: 4, nam: 5, lam: 5, sau: 6, bay: 7, tam: 8, chin: 9 };
const NUM = '(\\d{1,3}|(?:(?:hai|ba|bon|nam|sau|bay|tam|chin) )?muoi(?: (?:mot|hai|ba|bon|tu|lam|nam|sau|bay|tam|chin))?|mot|hai|ba|bon|nam|sau|bay|tam|chin|vai|may)';
export function parseNumber(value) {
  if (value == null) return NaN;
  if (/^\d+$/.test(value)) return Number(value);
  if (value === 'vai' || value === 'may') return 3;
  if (Object.hasOwn(digits, value)) return digits[value];
  const tens = /^(?:([a-z]+) )?muoi(?: ([a-z]+))?$/.exec(value);
  if (!tens) return NaN;
  return (tens[1] ? digits[tens[1]] : 1) * 10 + (tens[2] ? digits[tens[2]] : 0);
}

// ---------------------------------------------------------------- time ranges
const partHours = { sang: [5, 11, 'sáng'], trua: [11, 13, 'trưa'], chieu: [13, 18, 'chiều'], buoitoi: [18, 24, 'tối'], toi: [18, 24, 'tối'], dem: [22, 30, 'đêm'] };
const weekdays = { 'chu nhat': 0, 'thu hai': 1, 'thu 2': 1, 'thu ba': 2, 'thu 3': 2, 'thu tu': 3, 'thu 4': 3,
  'thu nam': 4, 'thu 5': 4, 'thu sau': 5, 'thu 6': 5, 'thu bay': 6, 'thu 7': 6 };
const unitMs = { phut: 60000, gio: 3600000, tieng: 3600000, ngay: DAY_MS, tuan: 7 * DAY_MS, thang: 30 * DAY_MS, nam: 365 * DAY_MS };
const unitLabel = { phut: 'phút', gio: 'giờ', tieng: 'giờ', ngay: 'ngày', tuan: 'tuần', thang: 'tháng', nam: 'năm' };

function makeRange(start, end, label, period, now) {
  return { start, end: Math.min(end, now), fullEnd: end, label, period, future: start > now };
}
function dayRange(y, m, d, now, label) {
  const start = dayStart(y, m, d);
  const days = Math.round((todayStart(now) - start) / DAY_MS);
  const name = label ?? (days === 0 ? 'hôm nay' : days === 1 ? 'hôm qua' : days === 2 ? 'hôm kia'
    : 'ngày ' + shortDate(start, localParts(start).y !== localParts(now).y));
  return makeRange(start, start + DAY_MS, name, 'day', now);
}
function weekRange(offsetWeeks, now) {
  const p = localParts(now);
  const monday = dayStart(p.y, p.m, p.d - (p.dow + 6) % 7 - 7 * offsetWeeks);
  const label = offsetWeeks === 0 ? 'tuần này' : offsetWeeks === 1 ? 'tuần trước'
    : `tuần ${shortDate(monday)}–${shortDate(monday + 6 * DAY_MS)}`;
  return makeRange(monday, monday + 7 * DAY_MS, label, 'week', now);
}
function monthRange(y, m, now) {
  const p = localParts(now);
  const start = dayStart(y, m, 1), end = dayStart(y, m + 1, 1);
  const index = (p.y - y) * 12 + (p.m - m);
  const label = index === 0 ? 'tháng này' : index === 1 ? 'tháng trước'
    : `tháng ${localParts(start).m}/${localParts(start).y}`;
  return makeRange(start, end, label, 'month', now);
}
function yearRange(y, now) {
  const current = localParts(now).y;
  return makeRange(dayStart(y, 1, 1), dayStart(y + 1, 1, 1),
    y === current ? 'năm nay' : y === current - 1 ? 'năm ngoái' : `năm ${y}`, 'year', now);
}
function relativeDay(word, now) {
  const p = localParts(now);
  const back = { nay: 0, 'hom nay': 0, qua: 1, 'hom qua': 1, kia: 2, 'hom kia': 2 }[word];
  return back === undefined ? null : dayRange(p.y, p.m, p.d - back, now);
}

const singlePatterns = [
  // 19/12, 19/12/2026, ngày 19/12
  [/\b(?:ngay )?(\d{1,2})\/(\d{1,2})(?:\/(\d{2,4}))?\b/g, (m, now) => {
    const p = localParts(now);
    const year = m[3] ? Number(m[3].length === 2 ? '20' + m[3] : m[3]) : p.y;
    const [d, mo] = [Number(m[1]), Number(m[2])];
    const start = dayStart(year, mo, d);
    if (mo < 1 || mo > 12 || d < 1 || localParts(start).d !== d) return { invalid: true };
    return dayRange(year, mo, d, now);
  }],
  [/\bngay (\d{1,2}) thang (\d{1,2})(?: nam (\d{4}))?\b/g, (m, now) => {
    const year = m[3] ? Number(m[3]) : localParts(now).y;
    const [d, mo] = [Number(m[1]), Number(m[2])];
    if (mo < 1 || mo > 12 || d < 1 || localParts(dayStart(year, mo, d)).d !== d) return { invalid: true };
    return dayRange(year, mo, d, now);
  }],
  // Part of day: sáng nay, chiều hôm qua, tối qua, đêm qua
  [/\b(?:buoi )?(sang|trua|chieu|buoitoi|toi|dem) (nay|qua|kia|hom nay|hom qua|hom kia)\b/g, (m, now) => {
    const base = relativeDay(m[2], now);
    const [from, to, name] = partHours[m[1]];
    let start = base.start + from * 3600000, end = base.start + to * 3600000;
    if (m[1] === 'dem' && /qua/.test(m[2])) { start = base.start + 22 * 3600000; end = start + 8 * 3600000; }
    const suffix = { nay: 'nay', 'hom nay': 'nay', qua: 'qua', 'hom qua': 'hôm qua', kia: 'hôm kia', 'hom kia': 'hôm kia' }[m[2]];
    return makeRange(start, end, `${name} ${suffix}`, 'part', now);
  }],
  [/\b(?:ngay )?(hom nay|hom qua|hom kia)\b/g, (m, now) => relativeDay(m[1], now)],
  [/\b(ngay mai|tuan sau|thang sau|nam sau|tuan toi|thang toi|nam toi)\b/g, () => ({ futureWord: true })],
  [/\btuan (?:thu |so )?(\d{1,2})(?: (?:nam )?(\d{4}))?\b/g, (m, now) => {
    const week = Number(m[1]), year = Number(m[2] ?? localParts(now).y);
    const jan4 = Date.UTC(year, 0, 4);
    const monday = jan4 + ((week - 1) * 7 - (new Date(jan4).getUTCDay() + 6) % 7) * DAY_MS - 7 * 3600000;
    if (week < 1 || week > 53) return { invalid: true };
    return makeRange(monday, monday + 7 * DAY_MS, `tuần ${week}/${year}`, 'week', now);
  }],
  [/\btuan (nay|truoc|qua|vua roi|vua qua|roi)\b/g, (m, now) => weekRange(m[1] === 'nay' ? 0 : 1, now)],
  [/\bthang (nay|truoc|qua|vua roi|vua qua|roi)\b/g, (m, now) => {
    const p = localParts(now);
    return monthRange(p.y, p.m - (m[1] === 'nay' ? 0 : 1), now);
  }],
  [/\bthang (\d{1,2}|mot|hai|ba|bon|tu|nam|sau|bay|tam|chin|muoi|muoi mot|muoi hai|gieng|chap)(?:\/| nam | )?(\d{4})?\b/g, (m, now) => {
    const month = m[1] === 'gieng' ? 1 : m[1] === 'chap' ? 12 : parseNumber(m[1]);
    if (!(month >= 1 && month <= 12)) return { invalid: true };
    const p = localParts(now);
    const year = m[2] ? Number(m[2]) : (month > p.m ? p.y - 1 : p.y);
    return monthRange(year, month, now);
  }],
  [/\bnam (nay|ngoai|truoc|qua|roi)\b/g, (m, now) => yearRange(localParts(now).y - (m[1] === 'nay' ? 0 : 1), now)],
  [/\bnam (\d{4})\b/g, (m, now) => yearRange(Number(m[1]), now)],
  [new RegExp(`\\b(?:trong )?${NUM} (phut|gio|tieng|ngay|tuan|thang|nam) (?:qua|gan day|gan nhat|vua qua|vua roi|truoc|tro lai day|lai day|nay)\\b`, 'g'), (m, now) => {
    const n = parseNumber(m[1]);
    if (!(n >= 1 && n <= 400)) return { invalid: true };
    if (['ngay', 'tuan', 'thang', 'nam'].includes(m[2]) && !['phut', 'gio', 'tieng'].includes(m[2])) {
      // Calendar-aligned: “3 ngày qua” = today and the 2 previous days.
      const p = localParts(now);
      const days = m[2] === 'ngay' ? n : m[2] === 'tuan' ? 7 * n : 0;
      const start = days ? dayStart(p.y, p.m, p.d - days + 1)
        : m[2] === 'thang' ? dayStart(p.y, p.m - n, p.d + 1) : dayStart(p.y - n, p.m, p.d + 1);
      return makeRange(start, now, `${n} ${unitLabel[m[2]]} qua`, 'rolling', now);
    }
    return makeRange(now - n * unitMs[m[2]], now, `${n} ${unitLabel[m[2]]} qua`, 'rolling', now);
  }],
  [new RegExp(`\\btrong ${NUM} (phut|gio|tieng|ngay|tuan) (?!nua|toi|sau)`, 'g'), (m, now) => {
    const n = parseNumber(m[1]);
    if (!(n >= 1 && n <= 400)) return { invalid: true };
    return makeRange(now - n * unitMs[m[2]], now, `${n} ${unitLabel[m[2]]} qua`, 'rolling', now);
  }],
  [/\b(chu nhat|thu (?:hai|ba|tu|nam|sau|bay|[2-7]))(?: tuan (nay|truoc|qua|roi))?\b/g, (m, now) => {
    const target = weekdays[m[1]];
    const week = weekRange(m[2] && m[2] !== 'nay' ? 1 : 0, now);
    const start = week.start + ((target + 6) % 7) * DAY_MS;
    if (!m[2] && start > now) return dayRangeFromStart(start - 7 * DAY_MS, now);
    return dayRangeFromStart(start, now);
  }],
  [/\b(gan day|dao nay|may hom nay|may ngay nay)\b/g, (m, now) => {
    const p = localParts(now);
    return makeRange(dayStart(p.y, p.m, p.d - 6), now, '7 ngày qua', 'rolling', now);
  }],
  [/\b(?:tu )?dau (tuan|thang|nam)(?: nay)?(?: (?:den|toi) (?:nay|gio|bay gio|hien tai))?\b/g, (m, now) => {
    const p = localParts(now);
    if (m[1] === 'tuan') return weekRange(0, now);
    if (m[1] === 'thang') return monthRange(p.y, p.m, now);
    return yearRange(p.y, now);
  }],
  [/\btu (sang|trua|chieu) (?:den|toi) (?:gio|nay|bay gio)\b/g, (m, now) => {
    const start = todayStart(now) + partHours[m[1]][0] * 3600000;
    return makeRange(start, now, `từ ${partHours[m[1]][2]} đến giờ`, 'part', now);
  }],
];
function dayRangeFromStart(start, now) {
  const p = localParts(start);
  return dayRange(p.y, p.m, p.d, now);
}

const livePattern = /\b(bay gio|hien tai|hien gio|luc nay|gio nay|ngay luc nay|hien thoi|dang|chua)\b|(?<=\S )con (?:bat|tat|mo|chay)\b/;

/** Parses “từ X đến Y” (dates, relative days, hours). */
function parseFromTo(text, now) {
  const hours = /\btu (\d{1,2})(?::(\d{2}))? gio(?: (\d{1,2}))?(?: phut)? (?:den|toi) (\d{1,2})(?::(\d{2}))? gio(?: (\d{1,2}))?(?: phut)?/.exec(text);
  if (hours) {
    const rest = text.replace(hours[0], ' ');
    const base = collectRanges(rest, now).find(r => r.period === 'day') ?? relativeDay('nay', now);
    const at = (h, mi) => base.start + Number(h) * 3600000 + Number(mi ?? 0) * 60000;
    const start = at(hours[1], hours[2] ?? hours[3]), end = at(hours[4], hours[5] ?? hours[6]);
    if (!(end > start) || Number(hours[4]) > 24) return { invalid: true, match: hours[0] };
    return { range: makeRange(start, end, `${hours[1]}h–${hours[4]}h ${base.label}`, 'custom', now), match: hours[0], consumed: [base.label] };
  }
  const span = /\btu (.+?) (?:den|toi|cho den) (nay|bay gio|hien tai|gio|.+?)(?=$| (?:thi|co|la|bao|nhu|va|voi|so|nhiet|do am|quat|den|gas|lua|cua)\b)/.exec(text);
  if (!span) return null;
  const left = collectRanges(span[1], now)[0];
  const right = /^(nay|bay gio|hien tai|gio)$/.test(span[2]) ? { start: now, end: now, fullEnd: now, label: 'nay' } : collectRanges(span[2], now)[0];
  if (!left || !right || left.invalid || right.invalid) return null;
  const end = right.label === 'nay' ? now : right.fullEnd;
  if (!(end > left.start)) return { invalid: true, match: span[0] };
  const label = right.label === 'nay' ? `từ ${left.label} đến nay` : `từ ${left.label} đến ${right.label}`;
  return { range: makeRange(left.start, end, label, 'custom', now), match: span[0] };
}

function collectRanges(text, now) {
  const found = [];
  for (const [pattern, build] of singlePatterns) {
    pattern.lastIndex = 0;
    for (const match of text.matchAll(pattern)) {
      const range = build(match, now);
      if (range) found.push({ index: match.index, length: match[0].length, range });
    }
  }
  found.sort((a, b) => a.index - b.index || b.length - a.length);
  const kept = [];
  for (const item of found) {
    const last = kept.at(-1);
    if (last && item.index < last.index + last.length) continue;
    kept.push(item);
  }
  return kept.map(item => item.range);
}

export function parseTime(text, now) {
  const result = { ranges: [], live: livePattern.test(text), invalid: false, future: false };
  let rest = text;
  const fromTo = parseFromTo(text, now);
  if (fromTo?.invalid) result.invalid = true;
  if (fromTo?.range) { result.ranges.push(fromTo.range); rest = rest.replace(fromTo.match, ' '); }
  for (const range of collectRanges(rest, now)) {
    if (range.invalid) { result.invalid = true; continue; }
    if (range.futureWord || range.future) { result.future = true; continue; }
    if (fromTo?.consumed?.includes(range.label)) continue;
    result.ranges.push(range);
  }
  return result;
}

/** The equivalent preceding period, used for “so với kỳ trước”. */
export function previousRange(range, now) {
  const p = localParts(range.start);
  if (range.period === 'day') return dayRange(p.y, p.m, p.d - 1, now);
  if (range.period === 'week') return makeRange(range.start - 7 * DAY_MS, range.start, range.label === 'tuần này' ? 'tuần trước' : 'tuần liền trước', 'week', now);
  if (range.period === 'month') return monthRange(p.y, p.m - 1, now);
  if (range.period === 'year') return yearRange(p.y - 1, now);
  const span = range.end - range.start;
  return makeRange(range.start - span, range.start, `${range.label} liền trước`, 'custom', now);
}

// ---------------------------------------------------------------- subjects and aggregations
const subjectPatterns = [
  ['temp', /\b(nhiet do|bao nhieu do|may do|nong|lanh|oi buc|oi a|ngot ngat|mat me|am ap|ret|do c)\b/],
  ['hum', /\b(do am|am uot|am thap|kho hanh|hanh kho|nom|am khong|am qua|am lam|am nhat|kho nhat)\b/],
  ['lux', /\b(anh sang|lux|do sang|du sang|sang nhat|toi nhat|bh1750)\b/],
  ['gas', /\b(gas|khi ga|ro ri|ro khi|ro ga|bep ga|binh ga|khi doc|mq2|mq 2)\b/],
  ['fire', /\b(lua|hoachay|bao chay|dam chay|chay no|hoa hoan|co khoi|phat hien khoi|co chay|canh bao chay)\b/],
  ['door_alarm', /\b(canh bao cua|bao dong cua|dot nhap|trom|xam nhap|canh bao an ninh|bao dong an ninh)\b/],
  ['door', /\b(cua|ra vao|rfid|quet the|the tu|ca the)\b/],
  ['porch_light', /\bden (?:ngoai san|ngoai troi|san|hien|ngoai|phia truoc|cong)\b/],
  ['light', /\bden(?! (?:ngoai san|ngoai troi|san|hien|ngoai|phia truoc|cong|nay|gio|bay gio|hien tai|luc|khi|ngay|thang|nam|tuan|hom|\d)\b)\b/],
  ['fan', /\bquat\b/],
  ['connection', /\b(ket noi|online|offline|mat mang|mat ket noi|wifi|esp32 (?:con )?(?:hoat dong|song|chay)|con song|tin hieu)\b/],
  ['safety', /\b(an toan|an ninh|nguy hiem|co sao khong|co van de gi|bat thuong|canh bao gi|co gi la|binh yen|co chuyen gi)\b/],
  ['commands', /\b(lenh|lich su dieu khien|nhat ky dieu khien|ai (?:da )?(?:bat|tat) (?:quat|den)|nguon dieu khien|dieu khien gan nhat|dieu khien luc nao)\b/],
  ['devices', /\b(cac thiet bi|tat ca thiet bi|nhung thiet bi|thiet bi nao|thiet bi)\b/],
  ['overview', /\b(tong quan|tinh trang (?:ngoi |can )?nha|trang thai (?:ngoi |can )?nha|tinh hinh nha|moi truong|nha (?:minh |toi |em )?(?:the nao|ra sao|sao roi|nhu nao|nhu the nao)|trong nha (?:the nao|ra sao|sao roi|nhu nao))\b/],
];
export const climateSubjects = ['temp', 'hum', 'lux'];
export const deviceSubjects = ['light', 'fan', 'porch_light'];
export const alertSubjects = ['gas', 'fire', 'door_alarm'];

export function detectSubjects(text) {
  const found = [];
  for (const [key, pattern] of subjectPatterns) {
    const match = pattern.exec(text);
    if (match) found.push([key, match.index]);
  }
  // Keep the order in which the user mentioned things (“đèn phòng với đèn sân”).
  const subjects = found.sort((a, b) => a[1] - b[1]).map(([key]) => key);
  const hasDevice = subjects.some(s => deviceSubjects.includes(s));
  // “Quạt chạy” means operation; “cháy” was mapped to “hoachay” before folding.
  if (subjects.includes('temp') && /\bnong (?:mat|tinh)\b/.test(text)) subjects.splice(subjects.indexOf('temp'), 1);
  if (subjects.includes('gas') && /\bga (?:tau|xe)\b/.test(text)) subjects.splice(subjects.indexOf('gas'), 1);
  if (subjects.includes('door') && subjects.includes('door_alarm') && !/\bcua (?:dang )?(?:mo|dong)\b/.test(text)) subjects.splice(subjects.indexOf('door'), 1);
  if (hasDevice && subjects.includes('devices')) subjects.splice(subjects.indexOf('devices'), 1);
  // “Nóng” describing the fan (“quạt nóng”) is rare; keep temp only when it is not just an adjective of a device command.
  return subjects;
}

const aggregationPatterns = [
  ['avg', /\b(trung binh|binh quan)\b/],
  ['max', /\b(cao nhat|lon nhat|nong nhat|am nhat|sang nhat|dinh diem|cuc dai|nhieu nhat|manh nhat)\b/],
  ['min', /\b(thap nhat|nho nhat|lanh nhat|kho nhat|toi nhat|cuc tieu|it nhat|yeu nhat)\b/],
  ['count', /\b(bao nhieu lan|may lan|so lan|bao nhieu dot|may dot|so dot|may luot|bao nhieu luot|so luot|tong so lan)\b/],
  ['duration', /\b(bao lau|tong thoi gian|thoi gian (?:bat|chay|hoat dong|mo|canh bao|keo dai)|may tieng|bao nhieu tieng|bao nhieu phut|may phut|bao nhieu gio|keo dai)\b/],
  ['last', /\b(lan cuoi|gan nhat|gan day nhat|moi nhat|luc nao|khi nao|bao gio|may gio|thoi diem nao|hoi nao|vao luc)\b|(?<!\b(?:bao nhieu|may|so|tong so) )\blan (?:bat|tat|mo|dong)\b/],
  ['first', /\b(lan dau|dau tien|som nhat)\b/],
  ['change', /\b(tang|giam|thay doi|xu huong|bien dong|chenh lech)\b/],
  ['compare', /\b(so sanh|doi chieu|so voi|khac nhau|khac gi|hon hay|nhieu hon hay|it hon hay)\b/],
  ['detail', /\b(chi tiet|day du|cu the|liet ke|tung lan|tung dot)\b/],
];
export function detectAggregations(text) {
  const result = new Set();
  for (const [key, pattern] of aggregationPatterns) if (pattern.test(text)) result.add(key);
  return result;
}

const outdoor = /\b(thoi tiet|du bao|ngoai troi|ben ngoai|ngoai duong|ngoai kia|mua|nang nong|nang|ap thap|nhiet do ngoai|o (?:ha noi|sai gon|da nang|hue|tp hcm|thanh pho|ho chi minh|can tho|hai phong|binh duong|thu duc|nha trang|da lat|vung tau))\b/;
const indoor = /\b(trong nha|trong phong|nha minh|nha toi|nha em|phong khach|phong ngu|cam bien|esp32|iothome|dht|trong nha minh)\b/;
export const isOutdoorWeather = text => outdoor.test(text) && !indoor.test(text);

const controlStart = /^(?:(?:ban|hay|lam on|giup (?:toi|minh)|nho ban|cho (?:toi|minh)|xiaozhi oi|ban oi|tro ly oi|phien ban|tuan nho|toi muon|minh muon|em muon|toi can) )*(?:bat|tat|mo|dong|chinh|hen|giam|tang|ngung|dung lai|doi|chuyen|cho quat|cho den|quat (?:nhe|manh|vua)|xac nhan|toi thich|hay nho|ghi nho|xoa)\b/;
const questionTail = /(?:\?|\b(?:khong|chua|chu|nhi|a|ha|sao|gi|nao|bao nhieu|may|the nao|nhu nao|ra sao|hay khong|hay tat|hay bat))\s*$/;
export function looksLikeControl(text, original = '') {
  return controlStart.test(text) && !/[?？]/.test(original) && !questionTail.test(text) &&
    !/\b(lan cuoi|gan nhat|bao nhieu lan|may lan|luc nao|khi nao|bao lau|lich su|chua)\b/.test(text);
}

const followCue = /^(?:(?:vay|the|the thi|con|con ve|the con|vay con|thi|ok|ừ|u|uh|uhm|vang|oke) )+/;
const timeOnly = /^(?:(?:trong|vao|cua|ngay|luc|tu|den|toi|thi sao|the nao|thi the nao|nhu nao|ra sao|sao|a|nhe|nua|xem|cho|minh|toi|voi|di|hien|cung)\b ?)*$/;

/** Structured request for a single clause. */
export function analyzeClause(message, now, folded = correctText(foldVietnamese(message))) {
  const text = folded;
  const time = parseTime(text, now);
  const subjects = detectSubjects(text);
  const aggregations = detectAggregations(text);
  const followUp = followCue.test(text) || text.split(' ').length <= 5;
  let residue = text.replace(followCue, '');
  for (const [, pattern] of subjectPatterns) residue = residue.replace(new RegExp(pattern.source, 'g'), ' ');
  for (const [, pattern] of aggregationPatterns) residue = residue.replace(new RegExp(pattern.source, 'g'), ' ');
  for (const [pattern] of singlePatterns) residue = residue.replace(new RegExp(pattern.source, 'g'), ' ');
  residue = residue.replace(livePattern, ' ').replace(/\s+/g, ' ').trim();
  const action = /\b(bat|mo)\b/.test(text) && !/\btat\b/.test(text) ? 'on'
    : /\btat\b/.test(text) && !/\b(bat|mo)\b/.test(text) ? 'off' : null;
  return { text, message, time, subjects, aggregations, followUp, cue: followCue.test(text),
    doorAction: /\bdong\b/.test(text) && !/\bmo\b/.test(text) ? 'closed' : /\bmo\b/.test(text) && !/\bdong\b/.test(text) ? 'opened' : null,
    onlyTime: timeOnly.test(residue), action,
    outdoor: isOutdoorWeather(text), control: looksLikeControl(text, message),
    detail: aggregations.has('detail') || /\b(bao cao|thong ke)\b/.test(text) };
}

/** Splits “bật quạt và cho biết nhiệt độ” into control and question clauses. */
export function splitClauses(text) {
  const raw = text.split(/ (?:va|roi|sau do|dong thoi|them nua|cung nhu|voi lai) /).map(s => s.trim()).filter(Boolean);
  const merged = [];
  for (const clause of raw) {
    const prev = merged.at(-1);
    const deviceOnly = /^(?:(?:ca|cai|chiec|cac) )?(?:den(?: [a-z]+)?|quat(?: [a-z]+)?|cua(?: [a-z]+)?)(?: (?:nua|luon|di|nhe|giup (?:toi|minh)))*$/.test(clause);
    if (prev && deviceOnly) merged[merged.length - 1] = prev + ' va ' + clause;
    else merged.push(clause);
  }
  return merged;
}
