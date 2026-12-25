// Calendar helpers fixed to Asia/Ho_Chi_Minh (UTC+7, no daylight saving).
export const TIME_ZONE = 'Asia/Ho_Chi_Minh';
export const OFFSET_MS = 7 * 3600000;
export const DAY_MS = 86400000;

export function localParts(ms) {
  const d = new Date(ms + OFFSET_MS);
  return { y: d.getUTCFullYear(), m: d.getUTCMonth() + 1, d: d.getUTCDate(), dow: d.getUTCDay(),
    h: d.getUTCHours(), mi: d.getUTCMinutes(), s: d.getUTCSeconds() };
}
/** UTC milliseconds of 00:00 local time on the given calendar day (month may overflow). */
export function dayStart(y, m, d) { return Date.UTC(y, m - 1, d) - OFFSET_MS; }
export function todayStart(now) { const p = localParts(now); return dayStart(p.y, p.m, p.d); }
export function localDateKey(ms) { return new Date(ms + OFFSET_MS).toISOString().slice(0, 10); }

const pad = value => String(value).padStart(2, '0');
export function clock(ms, seconds = false) {
  const p = localParts(ms);
  return `${pad(p.h)}:${pad(p.mi)}${seconds ? ':' + pad(p.s) : ''}`;
}
export function shortDate(ms, withYear = false) {
  const p = localParts(ms);
  return `${pad(p.d)}/${pad(p.m)}${withYear ? '/' + p.y : ''}`;
}
/** “14:35 hôm nay”, “14:35 hôm qua”, “14:35 ngày 12/12”. */
export function when(ms, now, seconds = false) {
  const days = Math.round((todayStart(now) - todayStart(ms)) / DAY_MS);
  const time = clock(ms, seconds);
  if (days === 0) return `${time} hôm nay`;
  if (days === 1) return `${time} hôm qua`;
  if (days === 2) return `${time} hôm kia`;
  return `${time} ngày ${shortDate(ms, localParts(ms).y !== localParts(now).y)}`;
}
export function duration(seconds) {
  const total = Math.max(0, Math.round(Number(seconds) || 0));
  if (total < 60) return `${total} giây`;
  if (total >= 2 * 86400) {
    const days = Math.floor(total / 86400), hours = Math.floor(total % 86400 / 3600);
    return `${days} ngày${hours ? ` ${hours} giờ` : ''}`;
  }
  const h = Math.floor(total / 3600), m = Math.floor(total % 3600 / 60), s = total % 60;
  return [h && `${h} giờ`, m && `${m} phút`, !h && s && `${s} giây`].filter(Boolean).join(' ');
}
export function ago(ms, now) {
  const seconds = Math.max(0, Math.round((now - ms) / 1000));
  if (seconds < 60) return `${seconds} giây trước`;
  if (seconds < 3600) return `${Math.floor(seconds / 60)} phút trước`;
  if (seconds < 2 * DAY_MS / 1000) return `${duration(Math.floor(seconds / 60) * 60)} trước`;
  return `${Math.floor(seconds / 86400)} ngày trước`;
}
