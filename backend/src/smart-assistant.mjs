// Smart read-only assistant: understands the question, queries the exact data and answers concisely.
// Control commands are delegated to the existing confirmed-command pipeline (xiaozhi-home.mjs).
import {
  alertSubjects, analyzeClause, climateSubjects, correctText, deviceSubjects, foldVietnamese,
  looksLikeControl, previousRange, splitClauses,
} from './vi-nlu.mjs';
import { DAY_MS, ago, clock, duration, localParts, todayStart, when } from './vi-time.mjs';
import { sourceLabels } from './command-log.mjs';
import { wantsUsage } from './usage-history.mjs';

const CONTEXT_TTL = 30 * 60000;
const nf = new Intl.NumberFormat('vi-VN', { maximumFractionDigits: 1 });
const n1 = value => nf.format(Math.round(value * 10) / 10);
const units = { temp: '°C', hum: '%', lux: ' lux' };
const fmt = (value, metric) => `${n1(value)}${units[metric]}`;
const names = { temp: 'nhiệt độ', hum: 'độ ẩm', lux: 'ánh sáng', gas: 'khí gas', fire: 'lửa', door_alarm: 'báo động cửa',
  door: 'cửa', light: 'đèn phòng', fan: 'quạt', porch_light: 'đèn sân' };
const alertNames = { gas: 'cảnh báo rò rỉ khí gas', fire: 'cảnh báo cháy', door_alarm: 'báo động cửa' };
const snapKey = { temp: 'temp_c', hum: 'hum_pct', lux: 'lux' };
const fanLevel = { 215: 'nhẹ', 235: 'trung bình', 255: 'mạnh' };
const methods = { light: 'setLight', fan: 'setFan', porch_light: 'setPorchLight' };
const cap = text => text ? text[0].toUpperCase() + text.slice(1) : text;
const historyAggs = ['avg', 'max', 'min', 'count', 'duration', 'last', 'first', 'change', 'compare'];

class Reply {
  constructor() { this.lines = []; }
  add(line) { if (line) this.lines.push(line.trim()); }
  toString() { return this.lines.join('\n'); }
}

function dataError(error) {
  if (error?.code === 'not_configured') return 'Backend chưa cấu hình kết nối Supabase nên chưa tra được lịch sử.';
  return 'Chưa truy vấn được Supabase (mất mạng hoặc máy chủ đang lỗi), nên mình chưa thể kết luận số liệu này. Bạn thử lại sau ít phút.';
}

// ------------------------------------------------------------------ live state
async function lastSeen(diag, data) {
  if (diag?.last_received_at) return diag.last_received_at;
  try { return await data?.lastSeen(); } catch { return null; }
}

async function offlineReason(diag, data, now) {
  if (!diag) return 'Bộ thu nền MQTT chưa chạy nên không có dữ liệu trực tiếp.';
  if (!diag.mqtt_connected) return 'Bộ thu nền đang mất kết nối tới MQTT broker nên không nhận được dữ liệu trực tiếp từ ESP32.';
  const last = await lastSeen(diag, data);
  if (last && !diag.last_received_at && now - last < 30000) {
    return 'Bộ thu nền vừa khởi động lại và đang chờ bản tin mới từ ESP32 (ESP32 vẫn gửi dữ liệu cách đây vài giây). Bạn hỏi lại sau khoảng 5 giây.';
  }
  return last ? `ESP32 đang mất kết nối: bản tin cuối lúc ${when(last, now)} (${ago(last, now)}).`
    : 'Chưa nhận được bản tin nào từ ESP32 kể từ khi bộ thu khởi động.';
}

async function lastKnown(metric, diag, data) {
  const memory = diag?.last?.[snapKey[metric] ?? metric];
  if (memory && memory.value !== null && memory.value !== undefined) return memory;
  if (!climateSubjects.includes(metric) || !data) return null;
  try { return await data.latestSensor(metric); } catch { return null; }
}

function comfortWord(temp) {
  if (!Number.isFinite(temp)) return '';
  return temp <= 20 ? 'khá lạnh' : temp <= 24 ? 'khá mát' : temp <= 29 ? 'mức dễ chịu' : temp <= 32 ? 'khá nóng' : 'nóng';
}

function stateWord(subject, value, speed) {
  if (subject === 'door') return value === true ? 'đang mở' : value === false ? 'đang đóng' : null;
  if (value === 'ON') return `đang bật${subject === 'fan' && fanLevel[speed] ? `, mức ${fanLevel[speed]}` : ''}`;
  if (value === 'OFF') return 'đang tắt';
  return null;
}

async function liveClimate(metrics, diag, data, now, comfort = false) {
  const values = diag?.values ?? {};
  if (diag?.online) {
    const present = metrics.filter(m => Number.isFinite(values[snapKey[m]]));
    const missing = metrics.filter(m => !present.includes(m));
    const parts = [];
    if (present.length === 1 && !missing.length) {
      const m = present[0];
      const feel = comfort && m === 'temp' ? comfortWord(values.temp_c) : '';
      parts.push(`${cap(names[m])} trong nhà hiện là ${fmt(values[snapKey[m]], m)}${feel ? `, ${feel}` : ''}.`);
    } else if (present.length) {
      parts.push('Trong nhà hiện: ' + present.map(m => `${names[m]} ${fmt(values[snapKey[m]], m)}`).join(', ') + '.');
    }
    if (missing.length) {
      const failed = missing.some(m => m !== 'lux' && diag.sensors?.dht?.status === 'FAIL') ||
        missing.some(m => m === 'lux' && diag.sensors?.bh1750?.status === 'FAIL');
      let line = `ESP32 vẫn kết nối nhưng chưa gửi giá trị ${missing.map(m => names[m]).join(', ')} hợp lệ trong 20 giây qua` +
        (failed ? ' (cảm biến báo lỗi đọc).' : '.');
      const known = (await Promise.all(missing.map(async m => [m, await lastKnown(m, diag, data)]))).filter(([, k]) => k);
      if (known.length) line += ' Giá trị cuối: ' + known.map(([m, k]) => `${fmt(k.value, m)} lúc ${when(k.at, now)}`).join(', ') + '.';
      parts.push(line);
    }
    return parts.join(' ');
  }
  const reason = await offlineReason(diag, data, now);
  const known = (await Promise.all(metrics.map(async m => [m, await lastKnown(m, diag, data)]))).filter(([, k]) => k);
  if (!known.length) return `${reason} Chưa có giá trị ${metrics.map(m => names[m]).join(', ')} nào được lưu.`;
  const sameTime = known.every(([, k]) => Math.abs(k.at - known[0][1].at) < 60000);
  const values2 = known.map(([m, k]) => `${names[m]} ${fmt(k.value, m)}${sameTime ? '' : ` (${when(k.at, now)})`}`).join(', ');
  return `${reason} Giá trị ghi nhận cuối cùng: ${values2}${sameTime ? ` lúc ${when(known[0][1].at, now)}` : ''}. Đây không phải số liệu hiện tại.`;
}

async function liveDevices(subjects, diag, data, now) {
  const values = diag?.values ?? {};
  if (diag?.online) {
    const parts = subjects.map(s => {
      const word = stateWord(s, values[s], values.fan_speed);
      return word ? `${names[s]} ${word}` : `${names[s]} chưa báo trạng thái mới`;
    });
    return cap(parts.join(', ')) + '.';
  }
  const reason = await offlineReason(diag, data, now);
  const known = subjects.map(s => [s, diag?.last?.[s]]).filter(([, k]) => k);
  if (!known.length) return `${reason} Không xác định được trạng thái hiện tại của ${subjects.map(s => names[s]).join(', ')}.`;
  return `${reason} Trạng thái cuối cùng ghi nhận: ` + known.map(([s, k]) =>
    `${names[s]} ${(stateWord(s, k.value, diag.last?.fan_speed?.value) ?? 'không rõ').replace('đang ', '')}`).join(', ') +
    ` (lúc ${when(known[0][1].at, now)}); trạng thái thực tế hiện tại chưa xác định.`;
}

async function liveDoor(diag, data, now) {
  const values = diag?.values ?? {};
  if (!diag?.online) {
    const reason = await offlineReason(diag, data, now);
    const known = diag?.last?.door_open;
    return `${reason}${known ? ` Trạng thái cuối: cửa ${known.value ? 'mở' : 'đóng'} lúc ${when(known.at, now)}.` : ''} Không xác định được cửa hiện đang mở hay đóng.`;
  }
  const door = values.door_open === true ? 'Cửa đang mở' : values.door_open === false ? 'Cửa đang đóng' : 'ESP32 chưa báo trạng thái cửa mới';
  const alarm = values.door_alarm === true ? ' và đang có báo động cửa!' : values.door_alarm === false ? ', không có báo động.' : '.';
  return door + alarm;
}

async function liveAlert(subject, diag, data, now, onlyLast = false) {
  const values = diag?.values ?? {};
  let current;
  if (onlyLast && data) current = '';
  else if (!diag?.online) current = `${await offlineReason(diag, data, now)} Không xác định được trạng thái ${names[subject]} hiện tại — không thể coi là an toàn.`;
  else if (subject === 'door_alarm') current = values.door_alarm === true ? 'Đang có báo động cửa!' : values.door_alarm === false ? 'Hiện không có báo động cửa.' : 'ESP32 chưa gửi trạng thái báo động cửa mới.';
  else if (values[subject] === 'DETECTED') current = `CẢNH BÁO: cảm biến đang phát hiện ${names[subject]}!`;
  else if (values[subject] === 'NORMAL') current = `Hiện không phát hiện ${names[subject]}.`;
  else current = `ESP32 đang kết nối nhưng chưa gửi dữ liệu cảm biến ${names[subject]} mới trong 20 giây qua, nên chưa thể kết luận.`;
  if (!data) return current;
  try {
    const last = subject === 'door_alarm' ? await data.lastDoorAlarm(now) : await data.lastSafetyEpisode(subject, now);
    if (!last) return `${current} Chưa từng ghi nhận ${alertNames[subject]} trong dữ liệu đã lưu.`.trim();
    return onlyLast ? `${cap(alertNames[subject])} gần nhất: ${episodeText(last, now)}.`
      : `${current} Lần ${alertNames[subject]} gần nhất: ${episodeText(last, now)}.`;
  } catch { return current; }
}

function episodeText(e, now, { withDay = true } = {}) {
  const at = ms => withDay ? when(ms, now, true) : clock(ms, true);
  const start = `bắt đầu ${at(e.start)}`;
  if (e.endKind === 'ongoing') return `${start}, vẫn đang diễn ra`;
  if (e.endKind === 'cleared' || e.endKind === 'approx') return `${start}, kết thúc ${clock(e.end, true)} (kéo dài ${duration((e.end - e.start) / 1000 || 5)})`;
  if (e.endKind === 'gap') return `${start}, ghi nhận đến ${clock(e.lastSeen, true)} rồi mất dữ liệu nên không rõ thời điểm kết thúc`;
  return `${start}, ghi nhận đến ${clock(e.lastSeen, true)}; sau đó ESP32 không gửi thêm dữ liệu nên không rõ thời điểm kết thúc`;
}

async function safetyVerdict(diag, data, now) {
  const values = diag?.values ?? {};
  const lines = [];
  if (!diag?.online) {
    lines.push(`Chưa thể xác nhận nhà an toàn. ${await offlineReason(diag, data, now)}`);
    const last = diag?.last ?? {};
    const known = ['gas', 'fire'].filter(s => last[s]).map(s => `${names[s]} ${last[s].value === 'DETECTED' ? 'ĐANG BÁO' : 'bình thường'}`);
    if (last.door_alarm) known.push(`báo động cửa ${last.door_alarm.value ? 'BẬT' : 'tắt'}`);
    if (known.length) lines.push(`Trạng thái cuối trước khi mất kết nối: ${known.join(', ')}. Mất kết nối không đồng nghĩa với an toàn.`);
  } else {
    const danger = [], unknown = [];
    for (const s of ['gas', 'fire']) {
      if (values[s] === 'DETECTED') danger.push(`đang phát hiện ${names[s]}`);
      else if (values[s] !== 'NORMAL') unknown.push(`cảm biến ${names[s]}`);
    }
    if (values.door_alarm === true) danger.push('đang có báo động cửa');
    if (danger.length) lines.push(`CẢNH BÁO: ${danger.join(', ')}! Hãy kiểm tra nhà ngay.`);
    else if (unknown.length) lines.push(`Chưa đủ dữ liệu để kết luận an toàn: thiếu dữ liệu mới từ ${unknown.join(', ')} dù ESP32 vẫn kết nối.`);
    else {
      const door = values.door_open === true ? ' Cửa đang mở.' : values.door_open === false ? ' Cửa đang đóng.' : '';
      lines.push(`Hiện nhà an toàn: không phát hiện khí gas hay lửa${values.door_alarm === false ? ', không có báo động cửa' : ''} (dữ liệu cập nhật ${ago(diag.last_received_at, now)}).${door}`);
    }
  }
  if (data) {
    try {
      const today = { start: todayStart(now), end: now };
      const parts = [];
      const [gas, fire, door] = await Promise.all([data.safetyEpisodes('gas', today, now),
        data.safetyEpisodes('fire', today, now), data.doorAlarmEpisodes(today, now)]);
      for (const [s, { episodes }] of [['gas', gas], ['fire', fire]]) {
        if (episodes.length) parts.push(`${episodes.length} đợt ${alertNames[s]} (gần nhất ${clock(episodes.at(-1).start)})`);
      }
      if (door.episodes.length) parts.push(`${door.episodes.length} lần báo động cửa`);
      lines.push(parts.length ? `Hôm nay đã ghi nhận ${parts.join(', ')}.` : 'Hôm nay chưa ghi nhận đợt cảnh báo nào.');
    } catch { /* history is supplementary here */ }
  }
  return lines.join(' ');
}

async function connection(diag, data, now) {
  if (diag?.online) return `ESP32 đang kết nối bình thường, bản tin gần nhất ${ago(diag.last_received_at, now)}.`;
  return offlineReason(diag, data, now);
}

async function overview(diag, data, now) {
  if (!diag?.online) {
    return [await liveClimate(['temp', 'hum'], diag, data, now), 'Không xác định được trạng thái thiết bị và cảm biến an toàn hiện tại.'].join(' ');
  }
  const v = diag.values;
  const climate = ['temp', 'hum', 'lux'].filter(m => Number.isFinite(v[snapKey[m]]))
    .map(m => `${names[m]} ${fmt(v[snapKey[m]], m)}`);
  const lines = [];
  lines.push(climate.length ? cap(`trong nhà ${climate.join(', ')}.`) : 'Chưa có số liệu nhiệt độ, độ ẩm mới.');
  lines.push(cap(deviceSubjects.map(s => `${names[s]} ${stateWord(s, v[s], v.fan_speed) ?? 'chưa rõ trạng thái'}`).join('; ')) + '.');
  const detected = ['gas', 'fire'].filter(s => v[s] === 'DETECTED'), unknown = ['gas', 'fire'].filter(s => !['DETECTED', 'NORMAL'].includes(v[s]));
  const safety = detected.length ? `ĐANG PHÁT HIỆN ${detected.map(s => names[s].toUpperCase()).join(' VÀ ')}`
    : unknown.length ? `Chưa có dữ liệu mới về ${unknown.map(s => names[s]).join(', ')}` : 'Không phát hiện khí gas hay lửa';
  lines.push(safety + (v.door_open === true ? '; cửa đang mở' : v.door_open === false ? '; cửa đang đóng' : '') +
    (v.door_alarm === true ? ', CÓ BÁO ĐỘNG CỬA' : '') + '.');
  return lines.join('\n');
}

// ------------------------------------------------------------------ history
function coverageNote(stats, range, now) {
  if (!stats.samples) return '';
  const notes = [];
  const lateStart = stats.firstAt - range.start > 3600000;
  const earlyEnd = range.end - stats.lastAt > 3600000;
  const day = range.end - range.start <= DAY_MS + 1000;
  const at = ms => day ? clock(ms) : when(ms, now);
  if (lateStart || earlyEnd) notes.push(`dữ liệu chỉ có từ ${at(stats.firstAt)} đến ${at(stats.lastAt)}`);
  const span = (stats.lastAt - stats.firstAt) / 1000;
  if (span > 0 && stats.gapSeconds > span * 0.2) notes.push(`có khoảng mất dữ liệu tổng ${duration(stats.gapSeconds)}`);
  if (stats.partial) notes.push('quá nhiều bản ghi nên chỉ tính trên phần đã tải');
  return notes.length ? ` (Lưu ý: ${notes.join('; ')}.)` : '';
}

function extremeTime(ms, range, now) {
  return range.end - range.start <= DAY_MS + 1000 && range.period !== 'rolling' ? clock(ms) : when(ms, now);
}

async function climateHistory(metrics, ranges, aggs, now, data, detail) {
  const wanted = ['avg', 'min', 'max'].filter(a => aggs.has(a));
  const lines = [];
  const statsFor = async (range, metric) => data.sensorStats(range, metric);
  if (ranges.length >= 2) {
    const agg = wanted[0] ?? 'avg';
    const aggName = { avg: 'trung bình', min: 'thấp nhất', max: 'cao nhất' }[agg];
    for (const metric of metrics) {
      const all = await Promise.all(ranges.map(r => statsFor(r, metric)));
      const parts = ranges.map((r, i) => all[i].samples
        ? `${r.label} ${fmt(all[i][agg], metric)}${agg !== 'avg' ? ` (lúc ${extremeTime(all[i][agg + 'At'], r, now)})` : ''}`
        : `${r.label} không có dữ liệu`);
      let line = `${cap(names[metric])} ${aggName}: ${parts.join('; ')}.`;
      if (all[0].samples && all[1].samples) {
        const diff = all[0][agg] - all[1][agg];
        const pct = all[1][agg] ? diff / Math.abs(all[1][agg]) * 100 : null;
        line += Math.abs(diff) < 0.05 ? ` Hai kỳ gần như bằng nhau.`
          : ` ${cap(ranges[0].label)} ${diff > 0 ? 'cao' : 'thấp'} hơn ${ranges[1].label} ${fmt(Math.abs(diff), metric).trim()}${pct !== null && Number.isFinite(pct) ? ` (${diff > 0 ? '+' : '−'}${n1(Math.abs(pct))}%)` : ''}.`;
      }
      const notes = ranges.map((r, i) => coverageNote(all[i], r, now).replace(/^ \(Lưu ý: (.*)\.\)$/, `${r.label}: $1`)).filter(Boolean);
      if (notes.length) line += ` (Lưu ý: ${notes.join('; ')}.)`;
      lines.push(line);
    }
    return lines.join('\n');
  }
  const range = ranges[0];
  const notes = [];
  for (const metric of metrics) {
    const s = await statsFor(range, metric);
    if (!s.samples) {
      lines.push(`Không có dữ liệu ${names[metric]} ${range.label}: ESP32 không gửi bản ghi nào trong khoảng thời gian này.`);
      notes.push('');
      continue;
    }
    let line;
    if (aggs.has('change') && !wanted.length) {
      const diff = s.last - s.first;
      line = Math.abs(diff) < 0.05
        ? `${cap(range.label)}, ${names[metric]} gần như không đổi (${fmt(s.first, metric)} lúc ${extremeTime(s.firstAt, range, now)} và ${fmt(s.last, metric)} lúc ${extremeTime(s.lastAt, range, now)}).`
        : `${cap(range.label)}, ${names[metric]} ${diff > 0 ? 'tăng' : 'giảm'} ${fmt(Math.abs(diff), metric).trim()}: từ ${fmt(s.first, metric)} lúc ${extremeTime(s.firstAt, range, now)} ${diff > 0 ? 'lên' : 'xuống'} ${fmt(s.last, metric)} lúc ${extremeTime(s.lastAt, range, now)}.`;
    } else if (wanted.length === 1) {
      const agg = wanted[0];
      line = agg === 'avg' ? `${cap(names[metric])} trung bình ${range.label} là ${fmt(s.avg, metric)}.`
        : `${cap(names[metric])} ${agg === 'max' ? 'cao nhất' : 'thấp nhất'} ${range.label} là ${fmt(s[agg], metric)}, ghi nhận lúc ${extremeTime(s[agg + 'At'], range, now)}.`;
    } else {
      const parts = [];
      if (!wanted.length || wanted.includes('avg')) parts.push(`trung bình ${fmt(s.avg, metric)}`);
      if (!wanted.length || wanted.includes('min')) parts.push(`thấp nhất ${fmt(s.min, metric)} lúc ${extremeTime(s.minAt, range, now)}`);
      if (!wanted.length || wanted.includes('max')) parts.push(`cao nhất ${fmt(s.max, metric)} lúc ${extremeTime(s.maxAt, range, now)}`);
      line = `${cap(range.label)}, ${names[metric]} ${parts.join('; ')}.`;
    }
    if (detail) line += ` Dựa trên ${s.samples} mẫu đo từ ${when(s.firstAt, now)} đến ${when(s.lastAt, now)}.`;
    lines.push(line);
    notes.push(coverageNote(s, range, now));
  }
  // Identical data-coverage notes (same period, same sensor) are shown once at the end.
  const unique = [...new Set(notes.filter(Boolean))];
  if (unique.length === 1) lines[lines.length - 1] += unique[0];
  else notes.forEach((note, i) => { if (note) lines[i] += note; });
  return lines.join('\n');
}

function deviceCoverage(row, range) {
  const span = (range.end - range.start) / 1000;
  const pct = span > 0 ? Math.min(100, row.coverage_seconds / span * 100) : 100;
  return pct < 90 ? ` (dữ liệu trạng thái phủ khoảng ${Math.round(pct)}% thời gian; lúc mất kết nối không được tính)` : '';
}

async function deviceHistory(subjects, ranges, aggs, action, now, data) {
  const lines = [];
  if ((aggs.has('last') || aggs.has('first')) && !aggs.has('count') && !aggs.has('duration')) {
    for (const s of subjects) {
      const wantedAction = action ?? 'on';
      const verb = wantedAction === 'on' ? 'bật' : 'tắt';
      const event = await data.lastDeviceEvent(s, wantedAction, now, ranges[0]);
      if (!event) {
        lines.push(`Không tìm thấy lần ${verb} ${names[s]} nào ${ranges[0] ? ranges[0].label : 'trong 90 ngày dữ liệu gần nhất'}.`);
        continue;
      }
      lines.push(`Lần gần nhất ${names[s]} được ${verb} là ${when(event.at, now)}.`);
    }
    return lines.join('\n');
  }
  const counted = aggs.has('count'), timed = aggs.has('duration');
  const both = !counted && !timed;
  const results = await Promise.all(ranges.map(r => data.activity(r, 'devices', r.end - r.start <= DAY_MS + 1000 ? 'hour' : 'day')));
  if (aggs.has('deviceCompare') && ranges.length === 1 && subjects.length === 2) {
    const [a, b] = subjects.map(s => results[0].summary[s]);
    const label = cap(ranges[0].label);
    if (!a?.observed || !b?.observed) {
      const missing = subjects.filter(s => !results[0].summary[s]?.observed);
      return `${label} không có dữ liệu về ${missing.map(s => names[s]).join(' và ')} để so sánh.`;
    }
    const diff = a.on_count - b.on_count;
    const totals = `${names[subjects[0]]} bật ${a.on_count} lần, ${names[subjects[1]]} bật ${b.on_count} lần`;
    if (diff === 0) return `${label}, ${totals}. Hai thiết bị bật bằng nhau.`;
    const winner = names[subjects[diff > 0 ? 0 : 1]];
    return `${label}, ${totals}. ${cap(winner)} bật nhiều hơn ${Math.abs(diff)} lần.`;
  }
  for (const s of subjects) {
    const rows = results.map(r => r.summary[s] ?? { observed: false });
    if (ranges.length >= 2) {
      const parts = ranges.map((r, i) => rows[i].observed
        ? `${r.label} ${counted && !timed ? `${rows[i].on_count} lần` : `${duration(rows[i].on_seconds)}${counted || both ? ` (${rows[i].on_count} lần bật)` : ''}`}`
        : `${r.label} không có dữ liệu`);
      let line = `${cap(names[s])}: ${parts.join('; ')}.`;
      if (rows[0].observed && rows[1].observed) {
        const diff = counted && !timed ? rows[0].on_count - rows[1].on_count : rows[0].on_seconds - rows[1].on_seconds;
        line += diff === 0 ? ' Hai kỳ bằng nhau.' : ` ${cap(ranges[0].label)} ${diff > 0 ? 'nhiều' : 'ít'} hơn ${ranges[1].label} ${counted && !timed ? `${Math.abs(diff)} lần` : duration(Math.abs(diff))}.`;
      }
      lines.push(line);
      continue;
    }
    const range = ranges[0], row = rows[0];
    if (!row.observed) {
      lines.push(`Không có dữ liệu về ${names[s]} ${range.label}.`);
      continue;
    }
    const parts = [];
    if (counted || both) parts.push(row.on_count ? `được bật ${row.on_count} lần` : 'không có lần bật mới nào');
    if (timed || both) parts.push(`tổng thời gian bật ${duration(row.on_seconds)}`);
    let line = `${cap(range.label)}, ${names[s]} ${parts.join(', ')}${deviceCoverage(row, range)}.`;
    if (row.on_count === 0 && row.on_seconds > 0) line += ` (${cap(names[s])} đã bật từ trước khoảng thời gian này.)`;
    lines.push(line);
  }
  return lines.join('\n');
}

function episodesTotal(episodes) {
  return episodes.reduce((sum, e) => sum + (e.end ? (e.end - e.start) / 1000 : (e.lastSeen - e.start) / 1000), 0);
}

async function alertHistory(subjects, ranges, aggs, now, data, detail) {
  const lines = [];
  const loaded = await Promise.all(subjects.map(s => Promise.all(ranges.map(r =>
    s === 'door_alarm' ? data.doorAlarmEpisodes(r, now) : data.safetyEpisodes(s, r, now)))));
  for (const [index, s] of subjects.entries()) {
    const results = loaded[index];
    if (ranges.length >= 2) {
      const parts = ranges.map((r, i) => results[i].records === 0 ? `${r.label} không có dữ liệu` : `${r.label} ${results[i].episodes.length} đợt`);
      let line = `${cap(alertNames[s])}: ${parts.join('; ')}.`;
      if (results[0].records !== 0 && results[1].records !== 0) {
        const diff = results[0].episodes.length - results[1].episodes.length;
        line += diff === 0 ? ' Hai kỳ bằng nhau.' : ` ${cap(ranges[0].label)} ${diff > 0 ? 'nhiều' : 'ít'} hơn ${Math.abs(diff)} đợt.`;
      }
      lines.push(line);
      continue;
    }
    const range = ranges[0], { episodes, records } = results[0];
    if (records === 0) {
      lines.push(`Không có dữ liệu cảm biến ${names[s]} ${range.label}.`);
      continue;
    }
    if (!episodes.length) {
      const span = (range.end - range.start) / 1000;
      const pct = records && span ? Math.min(100, records * 5 / span * 100) : 100;
      lines.push(`Không có đợt ${alertNames[s]} nào ${range.label}${pct < 50 ? ` (dữ liệu chỉ phủ khoảng ${Math.round(pct)}% thời gian)` : ''}.`);
      continue;
    }
    const last = episodes.at(-1);
    if (aggs.has('last') && !aggs.has('count') && !detail) {
      lines.push(`${cap(alertNames[s])} gần nhất ${range.label}: ${episodeText(last, now)}.`);
      continue;
    }
    let line = `${cap(range.label)} có ${episodes.length} đợt ${alertNames[s]}, tổng thời gian khoảng ${duration(episodesTotal(episodes))}. Gần nhất: ${episodeText(last, now)}.`;
    if (detail || (episodes.length > 1 && episodes.length <= 3)) {
      line += '\n' + episodes.slice(-10).map(e => `• ${episodeText(e, now)}`).join('\n');
      if (episodes.length > 10) line += `\n(Chỉ liệt kê 10 đợt gần nhất trên tổng ${episodes.length} đợt.)`;
    }
    lines.push(line);
  }
  return lines.join('\n');
}

async function doorHistory(ranges, aggs, now, data, doorAction = 'opened') {
  if (!ranges.length) {
    const verb = doorAction === 'closed' ? 'đóng' : 'mở';
    const last = await data.lastDoorChange(doorAction === 'closed' ? 'closed' : 'opened');
    if (!last) return `Chưa ghi nhận lần ${verb} cửa nào trong dữ liệu đã lưu.`;
    const via = last.details?.source === 'rfid' ? ` bằng thẻ RFID${last.details.name ? ` (${last.details.name})` : ''}`
      : last.details?.source === 'app' ? ' qua ứng dụng' : last.details?.source === 'state' ? ' (theo trạng thái servo cửa)' : '';
    return `Lần ${verb} cửa gần nhất là ${when(last.at, now)}${via}.`;
  }
  const lines = [];
  for (const range of ranges) {
    const { summary, events } = await data.activity(range, 'access', 'day');
    const row = summary.door;
    if (!row?.observed) { lines.push(`Không có sự kiện cửa nào được ghi nhận ${range.label}.`); continue; }
    let line = `${cap(range.label)}, cửa được mở ${row.opened} lần (RFID ${row.rfid_opened}, ứng dụng ${row.app_opened})` +
      `${row.denied ? `, ${row.denied} lần thẻ bị từ chối` : ''}${row.security_alarms ? `, ${row.security_alarms} lần báo động` : ''}.`;
    const lastOpen = events.find(e => e.action === 'opened');
    if (lastOpen) line += ` Lần mở gần nhất ${when(lastOpen.at, now)}.`;
    lines.push(line);
  }
  return lines.join('\n');
}

function commandHistory(subjects, ranges, now, commandLog) {
  if (!commandLog) return 'Nhật ký lệnh điều khiển chưa được bật trên backend.';
  const target = subjects.find(s => [...deviceSubjects, 'door'].includes(s));
  const range = ranges[0];
  const entries = commandLog.recent({ target, since: range?.start, until: range?.end, limit: 5 });
  if (!entries.length) {
    return `Chưa có lệnh ${target ? names[target] + ' ' : ''}nào qua trợ lý được ghi nhận${range ? ' ' + range.label : ''}. Nhật ký lệnh chỉ gồm lệnh do backend gửi; thay đổi từ ứng dụng hoặc nút bấm xem ở lịch sử trạng thái thiết bị.`;
  }
  const verb = e => ({ on: 'bật', off: 'tắt', open: 'mở', close: 'đóng', timer_on: 'hẹn bật', timer_off: 'hẹn tắt' })[e.action] ?? e.action;
  const describe = e => {
    const sent = e.sent_at ? Date.parse(e.sent_at) : Date.parse(e.created_at);
    const head = `${verb(e)} ${names[e.target] ?? e.target} lúc ${when(sent, now, true)} qua ${sourceLabels[e.source] ?? e.source}`;
    if (e.status === 'confirmed') return `${head} — ESP32 xác nhận lúc ${clock(Date.parse(e.confirmed_at), true)}`;
    if (e.status === 'timeout') return `${head} — đã gửi nhưng ESP32 không xác nhận, kết quả chưa rõ`;
    if (e.status === 'failed') return `${head} — thất bại: ${e.error}`;
    if (e.status === 'rejected') return `${head} — không gửi được: ${e.error}`;
    return `${head} — đang chờ xác nhận`;
  };
  if (entries.length === 1) return `Lệnh gần nhất: ${describe(entries[0])}.`;
  return 'Các lệnh gần nhất:\n' + entries.map(e => `• ${describe(e)}`).join('\n');
}

// ------------------------------------------------------------------ orchestration
function freshContext(context, now) {
  const previous = context?.smart;
  return previous && now - previous.at < CONTEXT_TTL ? previous : null;
}

function resolveRequest(req, previous, now) {
  const subjects = [...req.subjects];
  let ranges = [...req.time.ranges];
  let aggs = new Set(req.aggregations);
  let live = req.time.live;
  let inherited = false;
  if (!subjects.length && previous && (ranges.length || aggs.size || live || req.cue)) {
    subjects.push(...previous.subjects);
    if (!live && (!aggs.size || (aggs.size === 1 && aggs.has('compare')))) for (const a of previous.aggs) aggs.add(a);
    if (!ranges.length && !live && previous.mode === 'history') ranges = previous.ranges;
    inherited = true;
  } else if (subjects.length && previous && !ranges.length && !live && !req.time.future && (req.cue || req.onlyTime) &&
      previous.mode === 'history' && !historyAggs.some(a => aggs.has(a)) &&
      subjects.every(s => [...climateSubjects, ...deviceSubjects, ...alertSubjects, 'door', 'devices'].includes(s))) {
    ranges = previous.ranges;
    const compatible = subjects.every(s => climateSubjects.includes(s)) ? ['avg', 'min', 'max', 'change'] : ['count', 'duration', 'last'];
    for (const a of previous.aggs) if (compatible.includes(a)) aggs.add(a);
    inherited = true;
  }
  if (subjects.includes('devices')) subjects.splice(subjects.indexOf('devices'), 1, ...deviceSubjects.filter(s => !subjects.includes(s)));
  const directionalComparison = /\b(?:cao|thap|nhieu|it) hon (?:so voi |muc )?trung binh\b/.test(req.text);
  if (directionalComparison) aggs.add('compare');
  const liveComparison = aggs.has('compare') && ranges.length === 1 &&
    subjects.length > 0 && subjects.every(s => climateSubjects.includes(s)) &&
    (/\b(?:hien tai|bay gio|luc nay|hien gio)\b.*\b(?:so voi|voi)\b/.test(req.text) ||
      (previous?.mode === 'live' && (/^so voi\b/.test(req.text) || directionalComparison) &&
        subjects.every(s => previous.subjects.includes(s))));
  if (!liveComparison && aggs.has('compare') && ranges.length === 1) {
    const anchor = inherited && previous.ranges?.[0];
    ranges = anchor && anchor.period === ranges[0].period && anchor.start !== ranges[0].start
      ? [anchor, ranges[0]] : [ranges[0], previousRange(ranges[0], now)];
  }
  if (aggs.has('compare') && !ranges.length) ranges = [todayRange(now), previousRange(todayRange(now), now)];
  const action = req.action ?? (inherited ? previous.action ?? null : null);
  const doorAction = req.doorAction ?? (inherited || req.cue ? previous?.doorAction ?? null : null);
  return { subjects: [...new Set(subjects)], ranges, aggs, live, liveComparison, inherited, action, doorAction };
}

function todayRange(now) {
  return { start: todayStart(now), end: now, fullEnd: todayStart(now) + DAY_MS, label: 'hôm nay', period: 'day' };
}

async function answerClause(req, ctx) {
  const { now, diag, data, context } = ctx;
  const previous = freshContext(context, now);
  if (req.outdoor || req.control) return null;
  if (req.time.invalid && !req.time.ranges.length) return 'Ngày hoặc tháng bạn nêu không hợp lệ (ví dụ 31/11 không tồn tại). Bạn muốn xem khoảng thời gian nào?';
  const { subjects, ranges, aggs, liveComparison, action, doorAction } = resolveRequest(req, previous, now);
  if (subjects.length === 2 && subjects.every(s => deviceSubjects.includes(s)) &&
      /\b(?:hay|voi|va)\b.*\b(?:nhieu|it) hon\b/.test(req.text) && /\bbat\b/.test(req.text)) {
    aggs.delete('compare');
    aggs.add('deviceCompare');
    aggs.add('count');
  }
  const comfort = /\b(nong|lanh|oi buc|ngot ngat|mat me|ret)\b/.test(req.text);
  if (!subjects.length) return null;
  if (req.time.future && !ranges.length) {
    return 'Hệ thống chỉ có số liệu đo thực tế trong nhà đến thời điểm hiện tại, không có dự báo cho tương lai.';
  }
  const wantsHistory = ranges.length > 0 || historyAggs.some(a => aggs.has(a));
  const needsData = wantsHistory && subjects.some(s => s !== 'connection' && s !== 'commands');
  if (needsData && !data) return null;
  if (!wantsHistory && !diag && !subjects.includes('commands')) return null;
  // Whole-house reports over a period keep the existing detailed report.
  if (subjects.includes('overview') && ranges.length) return null;
  const climate = subjects.filter(s => climateSubjects.includes(s));
  const devices = subjects.filter(s => deviceSubjects.includes(s));
  const alerts = subjects.filter(s => alertSubjects.includes(s));
  const reply = new Reply();
  let mode = wantsHistory ? 'history' : 'live';
  try {
    if (subjects.includes('commands')) {
      reply.add(commandHistory(subjects, ranges, now, ctx.commandLog));
      mode = 'commands';
    } else {
      if (subjects.includes('safety')) {
        if (ranges.length) reply.add(await alertHistory(['gas', 'fire', 'door_alarm'], ranges, aggs, now, data, req.detail));
        else reply.add(await safetyVerdict(diag, data, now));
      }
      if (subjects.includes('overview') && !subjects.includes('safety')) reply.add(await overview(diag, data, now));
      if (climate.length) {
        const statsAgg = ['avg', 'max', 'min', 'change', 'compare'].some(a => aggs.has(a));
        const todayOnly = ranges.length === 1 && ranges[0].period === 'day' && ranges[0].fullEnd > now && ranges[0].start <= now;
        if (liveComparison) {
          const range = ranges[0];
          for (const metric of climate) {
            const current = diag?.online ? diag.values?.[snapKey[metric]] : null;
            if (!Number.isFinite(current)) {
              reply.add(await liveClimate([metric], diag, data, now));
              continue;
            }
            const stats = await data.sensorStats(range, metric);
            const name = cap(names[metric]);
            if (!stats.samples || !Number.isFinite(stats.avg)) {
              reply.add(name + ' hiện tại là ' + fmt(current, metric) +
                '. Chưa có số liệu trung bình ' + range.label + ' để so sánh.');
              continue;
            }
            const diff = current - stats.avg;
            const difference = metric === 'hum'
              ? n1(Math.abs(diff)) + ' điểm phần trăm' : fmt(Math.abs(diff), metric);
            const comparison = Math.abs(diff) < 0.05 ? 'gần bằng' :
              (diff > 0 ? 'cao hơn ' : 'thấp hơn ') + difference + ' so với';
            reply.add(name + ' hiện tại là ' + fmt(current, metric) + ', ' + comparison +
              ' mức trung bình ' + range.label + ' (' + fmt(stats.avg, metric) + ').' +
              coverageNote(stats, range, now));
          }
          mode = 'live';
        } else if (!ranges.length && !statsAgg) reply.add(await liveClimate(climate, diag, data, now, comfort));
        else if (todayOnly && !statsAgg && data) {
          // “Hôm nay nóng không?” → current value plus today's range, not a full report.
          if (diag) reply.add(await liveClimate(climate, diag, data, now, comfort));
          reply.add(await climateHistory(climate, ranges, new Set(['min', 'max']), now, data, req.detail));
        } else reply.add(await climateHistory(climate, ranges.length ? ranges : [todayRange(now)], aggs, now, data, req.detail));
      }
      if (devices.length) {
        const deviceAgg = ['count', 'duration', 'last', 'first', 'compare'].some(a => aggs.has(a));
        if (!ranges.length && !deviceAgg) reply.add(await liveDevices(devices, diag, data, now));
        else reply.add(await deviceHistory(devices, ranges.length || !['count', 'duration'].some(a => aggs.has(a)) ? ranges : [todayRange(now)],
          aggs, action, now, data));
      }
      if (alerts.length && !subjects.includes('safety')) {
        const threshold = /\bnguong\b/.test(req.text);
        if (alerts.length === 1 && alerts[0] === 'gas' && (threshold || aggs.has('max')) &&
            !aggs.has('count') && !aggs.has('duration') && data) {
          const row = await data.gasPeak(ranges[0], threshold);
          const value = threshold ? row?.details?.threshold : row?.value;
          if (!Number.isFinite(value)) return 'Chưa có số đo phù hợp trong khoảng bạn hỏi.';
          const period = ranges[0]?.label ?? 'trong dữ liệu đã lưu';
          const day = new Date(row.occurred_at).toLocaleDateString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' });
          reply.add(threshold ? `Ngưỡng cảnh báo gas cao nhất ghi nhận ${period} là ${value} ADC.` :
            `Mức gas cao nhất ghi nhận ${period} là ${value} ADC vào ngày ${day}.`);
        } else {
        const alertAgg = ['count', 'duration', 'last', 'first', 'compare'].some(a => aggs.has(a));
        if (!ranges.length && !(aggs.has('count') || aggs.has('duration'))) {
          for (const s of alerts) reply.add(await liveAlert(s, diag, data, now, aggs.has('last') || aggs.has('first')));
        } else reply.add(await alertHistory(alerts, ranges.length ? ranges : [todayRange(now)], aggs, now, data, req.detail));
          if (!alertAgg && !ranges.length) mode = 'live';
        }
      }
      if (subjects.includes('door') && !alerts.includes('door_alarm')) {
        if (!ranges.length && !aggs.has('last') && !aggs.has('count')) reply.add(await liveDoor(diag, data, now));
        else reply.add(await doorHistory(ranges.length ? ranges : (aggs.has('count') ? [todayRange(now)] : []), aggs, now, data, doorAction ?? undefined));
      }
      if (subjects.includes('connection')) reply.add(await connection(diag, data, now));
    }
  } catch (error) {
    return dataError(error);
  }
  const text = reply.toString();
  if (!text) return null;
  if (context) {
    context.smart = { subjects, aggs: [...aggs].filter(a => a !== 'compare' && a !== 'detail'), ranges, mode, action, doorAction, at: now };
    if (devices.length === 1 && subjects.length === 1) {
      context.subject = { light: 'den phong', fan: 'quat', porch_light: 'den san' }[devices[0]];
      context.device = methods[devices[0]];
    } else if (subjects.length === 1 && subjects[0] === 'door') context.subject = 'cua';
    else { delete context.subject; delete context.device; }
    delete context.period; delete context.pending;
  }
  return text;
}

/**
 * Returns a reply, or null when the question should go to the existing pipeline
 * (device control, usage rankings, whole-house reports, non-home topics).
 */
export async function smartAnswer({ message, bridge, historyReader, now = new Date(), context, runControl, previousMessage }) {
  if (typeof message !== 'string' || !message.trim()) return null;
  const term = correctText(foldVietnamese(message));
  if (/^(?:xin )?(?:chao|choa)(?: (?:ban|xiaozhi|tro ly|em|anh|chi))?(?: (?:nhe|a))?$/.test(term)) {
    return 'Chào bạn! Mình có thể giúp gì cho bạn?';
  }
  if (/^(?:giai thich )?(?:chi so |don vi )?adc(?: la gi| nghia la gi| co nghia la gi| la viet tat cua gi)?(?: trong cam bien (?:khi )?gas)?(?: vay| a)?$/.test(term)) {
    return 'ADC là bộ chuyển đổi tín hiệu tương tự sang số. Trong IoTHome, giá trị ADC biểu thị mức tín hiệu điện từ cảm biến gas. Muốn đổi sang nồng độ ppm cần hiệu chuẩn cảm biến.';
  }
  const nowMs = now.getTime();
  const diag = typeof bridge?.diagnostics === 'function' ? bridge.diagnostics() : null;
  const data = historyReader?.smart ?? null;
  if (!diag && !data) return null;
  const folded = correctText(foldVietnamese(message)).replace(/^(?:ban oi|xiaozhi oi|tro ly oi|em oi|oi) /, '');
  // Polite control requests (“bạn có thể bật quạt được không”) go to the command pipeline for confirmation.
  if (/\bco the (?:bat|mo|tat|dong)\b|\b(?:bat|mo|tat)\b.*\bduoc (?:khong|chu)\b/.test(folded)) return null;
  // Day/hour rankings (“ngày nào dùng quạt nhiều nhất”) stay on the existing usage analysis.
  if (wantsUsage(message) && /\b(ngay nao|thuong|khung gio|gio nao|thoi quen|thoi gian nao|khong (?:co )?(?:dung|su dung)|(?:dung|su dung|bat|chay|hoat dong)(?: [a-z]+){0,3} (?:nhieu|it) nhat)\b/.test(folded)) return null;
  if (!context && typeof previousMessage === 'string' && previousMessage.length <= 1200) {
    const prior = analyzeClause(previousMessage, nowMs);
    if (!prior.control && !prior.outdoor && !prior.time.invalid && !prior.time.future &&
        prior.subjects.length && prior.subjects.every(s => climateSubjects.includes(s))) {
      const { subjects, ranges, aggs } = resolveRequest(prior, null, nowMs);
      const mode = ranges.length || historyAggs.some(agg => aggs.has(agg)) ? 'history' : 'live';
      context = { smart: {
        subjects, ranges, mode, at: nowMs,
        aggs: [...aggs].filter(agg => agg !== 'compare' && agg !== 'detail'),
      } };
    }
  }
  const ctx = { now: nowMs, diag, data, context, commandLog: bridge?.commandLog ?? data?.commandLog };
  const clauses = splitClauses(folded);
  if (clauses.length > 1) {
    const kinds = clauses.map((c, i) => ({ text: c, control: looksLikeControl(c, i === clauses.length - 1 ? message : '') }));
    if (kinds.some(k => k.control) && kinds.some(k => !k.control && analyzeClause(k.text, nowMs, k.text).subjects.length)) {
      if (!runControl) return null;
      const replies = [];
      for (const kind of kinds) {
        if (kind.control) replies.push(await runControl(kind.text) ?? `Chưa hiểu lệnh “${kind.text}”.`);
        else replies.push(await answerClause(analyzeClause(kind.text, nowMs, kind.text), ctx) ?? 'Mình chưa hiểu phần câu hỏi này.');
      }
      return replies.join('\n');
    }
  }
  const req = analyzeClause(message, nowMs, folded);
  // “Nhiệt độ hôm nay và số lần bật quạt hôm qua”: independent questions, each with its own period.
  if (clauses.length > 1 && req.time.ranges.length >= 2) {
    const parsed = clauses.map(c => analyzeClause(c, nowMs, c));
    if (parsed.every(p => p.subjects.length && !p.control) && parsed.filter(p => p.time.ranges.length).length >= 2) {
      const replies = [];
      for (const p of parsed) replies.push(await answerClause(p, ctx));
      if (replies.every(Boolean)) return replies.join('\n');
    }
  }
  return answerClause(req, ctx);
}

export const _internals = { resolveRequest, episodeText, coverageNote };
