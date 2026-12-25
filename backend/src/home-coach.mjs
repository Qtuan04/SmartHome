import { existsSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';

const names = { fan: 'Quạt', light: 'Đèn', porch_light: 'Đèn hiên' };

function validAlias(name) {
  return /^den [a-z]{1,12}(?: [a-z]{1,12})?$/.test(name) &&
    !/\b(san|hien|phong|chinh|trong|ngoai|bat|tat|va|voi|mo|dong|cua|quat|khong|dung|sau|roi|dang|chua|hay|di|len|nhe|cho|giup|mau|xanh la|xanh duong)\b/.test(name);
}

export async function habits(reader) {
  const end = Date.now();
  const params = new URLSearchParams({
    device_id: 'eq.' + reader.device, kind: 'eq.state', entity: 'in.(fan,light,porch_light)',
    select: 'occurred_at,entity,state', order: 'occurred_at.asc,id.asc', limit: '1000',
    occurred_at: 'gte.' + new Date(end - 28 * 86400000).toISOString()
  });
  params.append('occurred_at', 'lt.' + new Date(end).toISOString());
  const previous = new Map();
  const days = new Map();
  for (let offset = 0; ; offset += 1000) {
    params.set('offset', offset);
    const rows = await (await reader.request('home_activity_records?' + params)).json();
    for (const row of rows) {
      const time = Date.parse(row.occurred_at);
      const last = previous.get(row.entity);
      previous.set(row.entity, { time, state: row.state });
      if (last?.state !== false || !row.state || time - last.time > 20000) continue;
      const local = new Date(time + 7 * 3600000).toISOString();
      const key = names[row.entity] + ' bật trong giờ ' + local.slice(11, 13) + 'h';
      if (!days.has(key)) days.set(key, new Set());
      days.get(key).add(local.slice(0, 10));
    }
    if (rows.length < 1000) break;
  }
  return [...days].filter(([, dates]) => dates.size >= 3)
    .sort((a,b) => b[1].size - a[1].size).slice(0,3)
    .map(([key, dates]) => key + ' vào ' + dates.size + ' ngày trong 28 ngày qua.').join(' ') ||
    'Chưa thấy thiết bị bật cùng khung giờ ở ít nhất 3 ngày trong 28 ngày qua.';
}

export class HomeCoach {
  constructor(file, reader) {
    this.file = file;
    this.reader = reader;
    const saved = existsSync(file) ? JSON.parse(readFileSync(file, 'utf8')) : {};
    this.data = saved.device === reader.device ? saved : { device: reader.device };
  }

  save(change) {
    const next = { ...this.data, ...change };
    writeFileSync(this.file + '.tmp', JSON.stringify(next), { mode: 0o600 });
    renameSync(this.file + '.tmp', this.file);
    this.data = next;
  }

  async tick(bridge) {
    const { limit, triggered } = this.data;
    if (!limit || this.busy) return;
    const s = bridge.snapshot();
    if (!s.online || !Number.isFinite(s.temp_c)) return;
    if (triggered && s.temp_c <= limit - 1) this.save({ triggered: false });
    if (triggered || s.temp_c <= limit || s.fan !== 'OFF' ||
        s.gas !== 'NORMAL' || s.fire !== 'NORMAL') return;
    this.save({ triggered: true });
    this.busy = true;
    let result;
    try {
      await bridge.setFan('on', 235);
      result = 'ESP32 xác nhận bật quạt mức 2';
    } catch {
      result = 'Chưa nhận xác nhận bật quạt';
    } finally {
      this.busy = false;
    }
    const at = new Date().toLocaleString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' });
    this.save({ reason: at + ' — ' + result + ' vì nhiệt độ ' + s.temp_c + '°C vượt ' + limit + '°C.' });
  }

  resolveAlias(text, profile) {
    const aliases = this.data.aliases?.[profile] ?? {};
    return text.replace(/\bden [a-z]+(?: [a-z]+)?\b/g, phrase => {
      if (aliases[phrase]) return aliases[phrase];
      const short = phrase.split(' ').slice(0, 2).join(' ');
      return aliases[short] ? aliases[short] + phrase.slice(short.length) : phrase;
    });
  }

  memory(profile) {
    return {
      level: this.data.levels?.[profile] ?? null,
      aliases: this.data.aliases?.[profile] ?? {},
    };
  }

  restoreMemory(profile, saved) {
    if (!profile || !saved || !saved.aliases || typeof saved.aliases !== 'object') return;
    if (saved.level !== null && !['1','2','3'].includes(saved.level)) return;
    const entries = Object.entries(saved.aliases);
    if (entries.length > 12 || entries.some(([key, value]) =>
      !validAlias(key) || !['den san','den phong'].includes(value))) return;
    const current = this.memory(profile);
    if (current.level === saved.level && JSON.stringify(current.aliases) === JSON.stringify(saved.aliases)) return;
    this.save({
      levels: { ...this.data.levels, [profile]: saved.level },
      aliases: { ...this.data.aliases, [profile]: saved.aliases },
    });
  }

  async answer(text, bridge, context, allow, message) {
    const profile = context?.profile;
    const level = this.data.levels?.[profile];
    const denied = 'Phiên này chưa có quyền điều khiển.';
    const teach = text.match(/^(?:(?:hay nho|ghi nho|lan sau nghe) )?(den [a-z]+(?: [a-z]+)?) (?:la|nghia la|thi hieu la) (den san|den phong)(?: nhe)?$/);
    if (teach || text === 'xoa cach goi den') {
      if (!allow || !profile || /[?？]/.test(message)) return 'Hãy dùng phiên trò chuyện cá nhân để lưu cách gọi.';
      const aliases = { ...this.data.aliases?.[profile] };
      if (teach) {
        if (!validAlias(teach[1])) {
          return 'Hãy chọn tên riêng khác, ví dụ “đèn vườn là đèn sân”.';
        }
        if (!aliases[teach[1]] && Object.keys(aliases).length >= 12) return 'Đã đủ 12 tên. Hãy xóa cách gọi đèn trước.';
        aliases[teach[1]] = teach[2];
      }
      this.save({ aliases: { ...this.data.aliases, [profile]: teach ? aliases : {} } });
      return teach ? 'Đã nhớ cách gọi này cho ' + (teach[2] === 'den san' ? 'đèn sân.' : 'đèn phòng.') : 'Đã xóa cách gọi đèn.';
    }
    const pending = context?.pendingFan;
    if (context) delete context.pendingFan;
    if (/xgboost/.test(text)) {
      const path = join(dirname(this.file), 'risk.json');
      const report = existsSync(path) && JSON.parse(readFileSync(path, 'utf8'));
      if (report?.device !== this.reader.device) return 'Chưa có báo cáo XGBoost cho nhà này.';
      return 'Thử nghiệm phân loại cảnh báo ESP32 trên dữ liệu lịch sử. ' +
        Object.entries(report.results).map(([sensor, r]) => sensor + (r.test ?
          ' kiểm thử ' + r.test + ' mẫu, có ' + r.alarms + ' mẫu cảnh báo, bỏ sót ' + r.missed +
          ', báo nhầm ' + r.false_positive + '.' : ' chưa đủ hai lớp huấn luyện.')).join(' ');
    }
    if (/thoi quen|thuong bat luc/.test(text)) {
      try {
        if (this.cached?.until > Date.now()) return this.cached.reply;
        this.analysis ??= habits(this.reader).then(reply => {
          this.cached = { reply, until: Date.now() + 300000 };
          return reply;
        }).finally(() => { this.analysis = null; });
        return await Promise.race([this.analysis, new Promise(resolve => {
          setTimeout(() => resolve('Đang tổng hợp lịch sử. Hãy hỏi lại thói quen sau một phút.'), 15000).unref();
        })]);
      } catch { return 'Chưa đọc được lịch sử Supabase.'; }
    }
    if (/^(vi sao|tai sao|giai thich).*quat/.test(text))
      return this.data.reason || 'Chưa ghi nhận lần chạy quy tắc quạt nào.';
    if (/^(chan doan|kiem tra loi)/.test(text)) {
      const s = bridge.snapshot();
      if (!s.online) return 'ESP32 thiếu bản tin mới trong 20 giây. Kiểm tra nguồn và MQTT.';
      const missing = ['temp_c','hum_pct','gas','fire','fan'].filter(k => s[k] == null);
      return missing.length ? 'ESP32 online, thiếu dữ liệu mới từ ' + missing.join(', ') : 'ESP32 online, có đủ dữ liệu nhiệt độ, độ ẩm, gas, lửa và quạt.';
    }
    if (/^(goi y|de xuat)/.test(text)) {
      const s = bridge.snapshot();
      if (!s.online || !Number.isFinite(s.temp_c)) return 'Hãy kiểm tra kết nối cảm biến nhiệt độ.';
      if (s.fire !== 'NORMAL' || s.gas !== 'NORMAL') return 'Hãy kiểm tra trạng thái cảnh báo lửa và gas trước.';
      if (s.temp_c > 30 && s.fan === 'OFF') return 'Phòng đang ' + s.temp_c + '°C, quạt tắt. Bạn có thể bật quạt mức ' + (level || 2) + '.';
      return 'Nhiệt độ ' + s.temp_c + '°C. Bạn có thể đặt quy tắc bật quạt khi vượt 32°C.';
    }
    if (text === 'xac nhan quy tac') {
      if (!allow || /[?？]/.test(message)) return denied;
      if (!pending || pending.until < Date.now()) return 'Không có quy tắc đang chờ.';
      this.save({ limit: pending.limit, triggered: false });
      return 'Đã lưu quy tắc bật quạt khi vượt ' + pending.limit + '°C.';
    }
    if (text === 'xoa quy tac quat') {
      if (!allow || /[?？]/.test(message)) return denied;
      this.save({ limit: null });
      return 'Đã xóa quy tắc quạt.';
    }
    if (text === 'xem quy tac quat') return this.data.limit ? 'Bật quạt mức 2 khi vượt ' + this.data.limit + '°C.' : 'Chưa đặt quy tắc quạt.';
    if (/quy tac|\b(khi|neu)\b.*\b(bat|tat|mo|dong)\b/.test(text)) {
      const rule = text.match(/^(?:tao quy tac )?(?:moi )?(?:khi|neu) nhiet do (?:tren|vuot|lon hon) (\d{2})(?: do)?(?: c)? (?:thi )?bat quat$/);
      if (!allow) return denied;
      if (!context || !rule || +rule[1] < 15 || +rule[1] > 45 || /[?？]/.test(message))
        return 'Trong chat, hãy nhập “Khi nhiệt độ vượt 32 độ thì bật quạt” với ngưỡng 15–45°C.';
      context.pendingFan = { limit: +rule[1], until: Date.now() + 120000 };
      return 'Thay quy tắc hiện tại bằng bật quạt mức 2 khi vượt ' + rule[1] + '°C? Gõ “xác nhận quy tắc” trong 2 phút.';
    }
    const preference = text.match(/^(?:hay nho )?toi thich quat muc ([123])$/);
    if (preference || text === 'xoa so thich quat' || text === 'toi thich quat muc may') {
      if (!profile) return 'Hãy dùng cửa sổ chat Xiaozhi để lưu sở thích.';
      if (text.endsWith('may')) return level ? 'Bạn thích quạt mức ' + level + '.' : 'Chưa lưu mức quạt.';
      if (!allow || /[?？]/.test(message)) return denied;
      this.save({ levels: { ...this.data.levels, [profile]: preference?.[1] } });
      return preference ? 'Đã nhớ mức quạt ' + preference[1] + '.' : 'Đã xóa sở thích quạt.';
    }
  }
}
