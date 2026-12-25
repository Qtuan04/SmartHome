import { normalizeVietnamese } from './home-intents.mjs';

export function wantsUsage(message) {
  const text = normalizeVietnamese(message).replace(/\bbinh thuong\b/g,'');
  return /\b(dung|bat|chay|mo|hoat dong|canh bao|phat hien|quat|den|thiet bi)\b/.test(text) &&
    /\b(ngay nao|nhieu nhat|it nhat|thuong|khung gio|gio nao|luc nao|thoi gian nao|khong (?:co )?(?:dung|su dung)|thoi quen)\b/.test(text);
}

const dayMs = 86400000;
const offset = 7 * 3600000;
const localDate = ms => new Date(ms + offset).toISOString().slice(0,10);
const shortDate = ms => localDate(ms).slice(5).split('-').reverse().join('/');
const hourLabel = h => String(h).padStart(2,'0')+'h';

function dateList(days) {
  const spans = [];
  for (const {start} of days) {
    const last = spans.at(-1);
    if (last && start === last.end+dayMs) last.end = start;
    else spans.push({start,end:start});
  }
  return spans.map(({start,end}) => start===end ? shortDate(start) : shortDate(start)+'–'+shortDate(end)).join(', ');
}

export function usageLines(range, rows, entity, group, name, formatDuration, usage) {
  const start = Date.parse(range.start), end = Date.parse(range.end);
  const days = new Map(), hours = new Map();
  for (let ms=start; ms<end; ms+=dayMs) days.set(localDate(ms),{start:ms,value:0,count:0,coverage:0,observed:false});
  const isDuration = group==='devices';
  for (const row of rows) {
    if (row.entity!==entity) continue;
    const time = Date.parse(row.at);
    const day = days.get(localDate(time));
    if (!day) continue;
    const value = Number(row[isDuration?'on_seconds':group==='access'?'opened':'alerts']) || 0;
    day.value += value;
    day.count += Number(row.on_count) || 0;
    day.coverage += Number(row.coverage_seconds) || 0;
    day.observed ||= Boolean(row.observed);
    if (value<=0) continue;
    const hour = new Date(time+offset).getUTCHours();
    const item = hours.get(hour) ?? {hour,dates:new Set(),value:0};
    item.dates.add(day.start);
    item.value += value;
    hours.set(hour,item);
  }
  const all = [...days.values()], active = all.filter(d=>d.value>0);
  if (!all.some(d=>d.observed)) return [name+' — chưa có dữ liệu trong kỳ.'];
  if (usage === 'mostUsedDay' || usage === 'leastUsedDay') {
    if (!active.length) return [`Chưa ghi nhận hoạt động của ${name.toLowerCase()} trong kỳ.`];
    const select = usage === 'leastUsedDay' ? Math.min : Math.max;
    const peak = select(...active.map(d => d.value));
    return active.filter(d => d.value === peak).map(day => {
      const [, month, date] = localDate(day.start).split('-');
      const prefix = `Ngày ${Number(date)} tháng ${Number(month)}`;
      if (group === 'access') return `${prefix}, cửa mở ${day.value} lần.`;
      if (!isDuration) return `${prefix}, ghi nhận ${day.value} đợt cảnh báo ${name.toLowerCase()}.`;
      return `${prefix}, ${name.toLowerCase()} bật ${day.count} lần, tổng thời gian ${formatDuration(day.value)}.`;
    });
  }
  const metric = isDuration ? formatDuration : v=>v+(group==='access'?' lần mở':' đợt phát hiện');
  const lines = [name+' — '+(isDuration?'thời gian bật ghi nhận':group==='access'?'số lần mở ghi nhận':'số đợt phát hiện ghi nhận')];
  if (active.length) {
    const rankings = active.length === 1 ? [['Chỉ ghi nhận hoạt động một ngày',Math.max]]
      : [['Nhiều nhất',Math.max],['Ít nhất trong các ngày có hoạt động',Math.min]];
    for (const [label,fn] of rankings) {
      const best = fn(...active.map(d=>d.value));
      lines.push(label+': '+dateList(active.filter(d=>d.value===best))+' ('+metric(best)+').');
    }
    const ranked = [...hours.values()].sort((a,b)=>b.dates.size-a.dates.size || b.value-a.value || a.hour-b.hour);
    const best = ranked[0];
    const ties = ranked.filter(h=>h.dates.size===best.dates.size && h.value===best.value);
    const slots = ties.map(h=>hourLabel(h.hour)+'–'+hourLabel(h.hour+1)).join(', ');
    lines.push((best.dates.size>1?'Giờ lặp lại nhiều nhất: ':'Giờ nổi bật, mới ghi nhận một ngày: ')+slots+
      ' ('+best.dates.size+'/'+active.length+' ngày có hoạt động, '+metric(best.value)+').');
  }
  const zero = all.filter(d=>d.observed && d.value===0);
  const full = d=>d.start+dayMs<=end && d.coverage>=86400-0.00001;
  for (const [label,list] of [
    [isDuration?'Không bật cả ngày':'Không ghi nhận sự kiện cả ngày',zero.filter(full)],
    ['Chưa ghi nhận hoạt động trong phần ngày có dữ liệu',zero.filter(d=>!full(d))],
    ['Thiếu toàn bộ dữ liệu',all.filter(d=>!d.observed)],
  ]) if (list.length) lines.push(label+': '+dateList(list)+'.');
  return lines;
}
