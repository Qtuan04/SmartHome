// History is computed by code from Supabase, never invented by the language model.
import { usageLines } from './usage-history.mjs';
export function queryPeriod(query,now=new Date()) {
  if(!query||Object.keys(query).length!==4||!['group','entity','period','date'].every(key=>Object.hasOwn(query,key))||!['devices','safety','access','climate','telemetry','all'].includes(query.group)||!['day','week','month','year'].includes(query.period)||
    !/^\d{4}-\d{2}-\d{2}$/.test(query.date))throw new Error('invalid_history_query');
  const entities={devices:['all','light','fan','porch_light'],safety:['all','gas','fire'],access:['all','door'],climate:['all'],telemetry:['lux','fan_speed'],all:['all']};
  if(!entities[query.group].includes(query.entity))throw new Error('invalid_history_entity');
  const [year,month,day]=query.date.split('-').map(Number);
  const check=new Date(Date.UTC(year,month-1,day));
  if(year<2020||check.getUTCFullYear()!==year||check.getUTCMonth()!==month-1||check.getUTCDate()!==day)throw new Error('invalid_history_date');
  const localToday=new Date(now.getTime()+7*3600000).toISOString().slice(0,10);
  const weekStart = new Date(check.getTime() - ((check.getUTCDay()+6)%7)*86400000);
  const date = {day:query.date,week:weekStart.toISOString().slice(0,10),month:query.date.slice(0,7)+'-01',year:year+'-01-01'}[query.period];
  if(date>localToday)throw new Error('future_history_date');
  const start=new Date(date+'T00:00:00+07:00');
  const end=new Date({month:Date.UTC(year,month,1)-7*3600000,year:Date.UTC(year+1,0,1)-7*3600000,
    week:start.getTime()+7*86400000,day:start.getTime()+86400000}[query.period]);
  const weekEnd = new Date(weekStart.getTime()+6*86400000);
  return {start:start.toISOString(),end:new Date(Math.min(end.getTime(),now.getTime())).toISOString(),
    label:{year:`Năm ${year}`,month:`Tháng ${month}/${year}`,day:`Ngày ${day}/${month}/${year}`,
      week:`Tuần ${weekStart.toLocaleDateString('vi-VN',{timeZone:'UTC'})} – ${weekEnd.toLocaleDateString('vi-VN',{timeZone:'UTC'})}`}[query.period]};
}
const labels={light:'Đèn phòng',fan:'Quạt',porch_light:'Đèn sân',gas:'Khí gas',fire:'Lửa',door:'Cửa'};
const num=value=>Number.isFinite(Number(value))?Number(value):0;
const duration=value=>{const sec=Math.round(num(value));if(sec<60)return `${sec} giây`;return [sec>=3600?`${Math.floor(sec/3600)} giờ`:null,Math.floor(sec%3600/60)?`${Math.floor(sec%3600/60)} phút`:null,sec%60?`${sec%60} giây`:null].filter(Boolean).join(' ');};

export class HistoryReader {
  constructor({url,key,device,fetcher=fetch,now=()=>new Date(),maxRows=Infinity}){Object.assign(this,{url:url?.replace(/\/$/,''),key,device,fetcher,now,maxRows});}
  async request(path,options={}){
    if(!this.url||!this.key||!this.device)throw new Error('history_not_configured');
    const response=await this.fetcher(this.url+'/rest/v1/'+path,{...options,signal:AbortSignal.timeout(12000),
      headers:{apikey:this.key,Authorization:`Bearer ${this.key}`,'Content-Type':'application/json',...options.headers}});
    if(!response.ok)throw new Error('history_unavailable');
    return response;
  }
  async sensorStats(range, entity) {
    const climate = entity === 'climate';
    const params = new URLSearchParams({device_id:'eq.'+this.device,
      and:`(created_at.gte.${range.start},created_at.lt.${range.end})`,order:'created_at.asc,id.asc',
      select: climate ? 'temperature,humidity' : `value:payload->>${entity}`});
    if (!climate) {
      params.set('topic', entity === 'lux' ? 'eq.esp32/bh1750/data' : 'eq.esp32/device/state');
      if (entity === 'fan_speed') params.set('payload->>fan','eq.ON');
    }
    const fields = climate ? [['temperature',-40,80],['humidity',0,100]]
      : [['value',0,entity === 'lux' ? Infinity : 255]];
    const stats = fields.map(() => ({sum:0,min:Infinity,max:-Infinity}));
    let offset = 0, total = null, samples = 0;
    while (offset < this.maxRows) {
      params.set('limit',String(Math.min(1000,this.maxRows-offset)));
      params.set('offset',String(offset));
      const response = await this.request((climate ? 'dht_data?' : 'mqtt_messages?')+params,
        {headers:offset ? {} : {Prefer:'count=exact'}});
      const rows = await response.json();
      if (!Array.isArray(rows)) throw new Error('history_unavailable');
      const count = response.headers.get('content-range')?.split('/')[1];
      if (count && count !== '*') total = Number(count);
      for (const row of rows) {
        const values = fields.map(([key]) => row[key] == null || String(row[key]).trim() === '' ? NaN : Number(row[key]));
        if (!values.every((v,i) => Number.isFinite(v) && v >= fields[i][1] && v <= fields[i][2])) continue;
        samples++;
        values.forEach((v,i) => {const s = stats[i]; s.sum += v; s.min = Math.min(s.min,v); s.max = Math.max(s.max,v);});
      }
      offset += rows.length;
      if (!rows.length || (total !== null ? offset >= total : rows.length < 1000)) break;
    }
    const metric = i => samples ? {avg:stats[i].sum/samples,min:stats[i].min,max:stats[i].max} : null;
    return {samples,total,partial:total !== null ? offset < total : offset >= this.maxRows,
      ...(climate ? {temp:metric(0),humidity:metric(1)} : {value:metric(0)})};
  }
  async activity(range, query, group, usage) {
    const summaries = new Map(), events = [];
    const series = [];
    let event_count = 0;
    // The installed Supabase RPC accepts at most 32 days per request.
    for (let start = Date.parse(range.start); start < Date.parse(range.end);) {
      const end = Math.min(start + (usage ? 7 : 31)*86400000,Date.parse(range.end));
      const response = await this.request('rpc/home_activity_history',{method:'POST',body:JSON.stringify({
        p_device:this.device,p_group:group,p_start:new Date(start).toISOString(),p_end:new Date(end).toISOString(),
        p_bucket:usage || query.period === 'day' ? 'hour' : 'day',p_timezone:'Asia/Ho_Chi_Minh'})});
      const raw = await response.json();
      if (!Array.isArray(raw.summary)) throw new Error('history_unavailable');
      if (usage) {
        if (!Array.isArray(raw.series)) throw new Error('history_series_unavailable');
        series.push(...raw.series);
      }
      for (const row of raw.summary) {
        if (query.entity !== 'all' && row.entity !== query.entity) continue;
        const sum = summaries.get(row.entity) ?? {entity:row.entity,observed:false};
        sum.observed ||= row.observed;
        for (const key of ['on_count','off_count','on_seconds','alerts','opened','rfid_opened','app_opened','denied','security_alarms']) {
          sum[key] = (sum[key] ?? 0) + num(row[key]);
        }
        summaries.set(row.entity,sum);
      }
      events.unshift(...(raw.events ?? []).filter(e=>query.entity==='all'||e.entity===query.entity).slice(0,3));
      events.splice(3);
      event_count += num(raw.event_count);
      start = end;
    }
    return {summary:[...summaries.values()],events,event_count,series};
  }
  async read(query,{morning=false,usage=false,entities}={}){
    const range=queryPeriod(query,this.now());const groups=query.group==='all'?(usage?['devices']:['devices','safety','access','climate','lux','fan_speed']):
      [query.group === 'telemetry' ? query.entity : query.group];
    if (morning && query.period === 'day') {
      const noon = new Date(Date.parse(range.start) + 12 * 3600000).toISOString();
      if (range.end > noon) range.end = noon;
      range.label = 'Buổi sáng · ' + range.label;
    }
    const result={query,range,usage,entities,groups:{}};
    result.groups = Object.fromEntries(await Promise.all(groups.map(async group => [group,
      ['climate','lux','fan_speed'].includes(group) ? await this.sensorStats(range,group) : await this.activity(range,query,group,usage)])));
    return result;
  }
}
export function renderHistory(results){
  const lines=[];
  for(const result of results){
    if (!['mostUsedDay', 'leastUsedDay'].includes(result.usage)) lines.push(result.range.label+':');
    for(const [group,data]of Object.entries(result.groups)){
      if(result.usage && data.series) {
        for(const row of data.summary) {
          if(result.entities?.length && !result.entities.includes(row.entity)) continue;
          lines.push(...usageLines(result.range,data.series,row.entity,group,labels[row.entity],duration,result.usage),'');
        }
        continue;
      }
      if(group==='lux'||group==='fan_speed'){
        const name=group==='lux'?'Ánh sáng (lux)':'Tốc độ quạt khi bật (PWM)';
        lines.push(data.samples ? `• ${name}: TB ${data.value.avg.toFixed(1)}, thấp nhất ${data.value.min}, cao nhất ${data.value.max} · ${data.samples} mẫu.` : `• ${name}: chưa có mẫu đã lưu.`);
        continue;
      }
      if(group==='climate'){
        if(!data.samples){lines.push('• Chưa có mẫu nhiệt độ/độ ẩm được lưu.');continue;}
        lines.push(`• Nhiệt độ TB ${data.temp.avg.toFixed(1)}°C (thấp nhất ${data.temp.min.toFixed(1)}°C, cao nhất ${data.temp.max.toFixed(1)}°C).`);
        lines.push(`• Độ ẩm TB ${data.humidity.avg.toFixed(1)}% (thấp nhất ${data.humidity.min.toFixed(1)}%, cao nhất ${data.humidity.max.toFixed(1)}%) · ${data.samples} mẫu${data.partial?' · CHƯA TẢI ĐỦ, thống kê chỉ trên mẫu đã tải':''}.`);continue;
      }
      for(const row of data.summary){
        if(!row.observed){lines.push(`• ${labels[row.entity]??row.entity}: chưa có dữ liệu đã lưu.`);continue;}
        if(group==='devices')lines.push(`• ${labels[row.entity]}: bật ${num(row.on_count)} lần, tắt ${num(row.off_count)} lần; thời gian bật ghi nhận ${duration(row.on_seconds)}.`);
        if(group==='safety')lines.push(`• ${labels[row.entity]}: ${num(row.alerts)} đợt phát hiện; thời gian cảnh báo ghi nhận ${duration(row.on_seconds)}.`);
        if(group==='access')lines.push(`• Cửa: mở ${num(row.opened)} lần (RFID ${num(row.rfid_opened)}, app ${num(row.app_opened)}); từ chối thẻ ${num(row.denied)} lần; báo động ${num(row.security_alarms)} lần.`);
      }
      if(group==='access')for(const event of data.events){
        const date=new Date(event.at??event.occurred_at);if(!Number.isFinite(date.getTime()))continue;
        const action={opened:'Mở cửa',closed:'Đóng cửa',denied:'Từ chối thẻ',security_alarm:'Báo động cửa'}[event.action];
        if(action)lines.push(`  ${date.toLocaleString('vi-VN',{timeZone:'Asia/Ho_Chi_Minh',day:'2-digit',month:'2-digit',hour:'2-digit',minute:'2-digit'})} ${action}${event.details?.name?' · '+String(event.details.name).slice(0,30):''}`);
      }
    }
  }
  if(results.length===2){
    const [climateFirst,climateSecond]=results.map(result=>result.groups.climate);
    if(climateFirst?.samples&&climateSecond?.samples){
      const change=climateSecond.temp.avg-climateFirst.temp.avg;
      lines.push(Math.abs(change)<0.05
        ? 'So sánh: nhiệt độ trung bình hai kỳ gần như bằng nhau.'
        : `So sánh: nhiệt độ trung bình kỳ thứ hai ${change>0?'cao':'thấp'} hơn ${Math.abs(change).toFixed(1)} °C.`);
    }
    const first=results[0].groups.devices?.summary,second=results[1].groups.devices?.summary;
    if(first?.length===1&&second?.length===1&&first[0].entity===second[0].entity&&first[0].observed&&second[0].observed){
      const diff=num(second[0].on_seconds)-num(first[0].on_seconds);
      lines.push(`So sánh: thời gian bật ghi nhận của ${labels[first[0].entity]} ở kỳ thứ hai ${diff>=0?'nhiều':'ít'} hơn ${duration(Math.abs(diff))}.`);
    }
  }
  if (!results.every(result => ['mostUsedDay', 'leastUsedDay'].includes(result.usage))) {
    lines.push('Nguồn: lịch sử Supabase · giờ Việt Nam. Chỉ tính khoảng có dữ liệu; khoảng mất kết nối không được coi là tắt/an toàn.');
  }
  const reply = lines.join('\n');
  return results.some(result=>result.usage) ? reply : reply.slice(0,2000);
}
