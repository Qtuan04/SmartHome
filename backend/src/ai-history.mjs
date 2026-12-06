// History is computed by code from Supabase, never invented by the language model.
export function queryPeriod(query,now=new Date()) {
  if(!query||Object.keys(query).length!==4||!['group','entity','period','date'].every(key=>Object.hasOwn(query,key))||!['devices','safety','access','climate','all'].includes(query.group)||!['day','month'].includes(query.period)||
    !/^\d{4}-\d{2}-\d{2}$/.test(query.date))throw new Error('invalid_history_query');
  const entities={devices:['all','light','fan','porch_light'],safety:['all','gas','fire'],access:['all','door'],climate:['all'],all:['all']};
  if(!entities[query.group].includes(query.entity))throw new Error('invalid_history_entity');
  const [year,month,day]=query.date.split('-').map(Number);
  const check=new Date(Date.UTC(year,month-1,day));
  if(year<2020||check.getUTCFullYear()!==year||check.getUTCMonth()!==month-1||check.getUTCDate()!==day)throw new Error('invalid_history_date');
  const localToday=new Date(now.getTime()+7*3600000).toISOString().slice(0,10);
  const date=query.period==='month'?`${query.date.slice(0,7)}-01`:query.date;
  if(date>localToday)throw new Error('future_history_date');
  const start=new Date(date+'T00:00:00+07:00');
  const end=query.period==='month'?new Date(Date.UTC(year,month,1)-7*3600000):new Date(start.getTime()+86400000);
  return {start:start.toISOString(),end:new Date(Math.min(end.getTime(),now.getTime())).toISOString(),
    label:query.period==='month'?`Tháng ${month}/${year}`:`Ngày ${day}/${month}/${year}`};
}
const labels={light:'Đèn phòng',fan:'Quạt',porch_light:'Đèn sân',gas:'Khí gas',fire:'Lửa',door:'Cửa'};
const num=value=>Number.isFinite(Number(value))?Number(value):0;
const duration=value=>{const sec=Math.round(num(value));if(sec<60)return `${sec} giây`;return [sec>=3600?`${Math.floor(sec/3600)} giờ`:null,Math.floor(sec%3600/60)?`${Math.floor(sec%3600/60)} phút`:null,sec%60?`${sec%60} giây`:null].filter(Boolean).join(' ');};

export class HistoryReader {
  constructor({url,key,device,fetcher=fetch,now=()=>new Date(),maxRows=50000}){Object.assign(this,{url:url?.replace(/\/$/,''),key,device,fetcher,now,maxRows});}
  async request(path,options={}){
    if(!this.url||!this.key||!this.device)throw new Error('history_not_configured');
    const response=await this.fetcher(this.url+'/rest/v1/'+path,{...options,signal:AbortSignal.timeout(12000),
      headers:{apikey:this.key,Authorization:`Bearer ${this.key}`,'Content-Type':'application/json',...options.headers}});
    if(!response.ok)throw new Error('history_unavailable');
    return response;
  }
  async climate(range){
    let offset=0,total=null;const readings=[];
    while(offset<this.maxRows){
      const params=new URLSearchParams({select:'temperature,humidity,created_at',device_id:'eq.'+this.device,
        and:`(created_at.gte.${range.start},created_at.lt.${range.end})`,order:'created_at.asc,id.asc',limit:String(Math.min(1000,this.maxRows-offset)),offset:String(offset)});
      const response=await this.request('dht_data?'+params,{headers:{Prefer:'count=exact'}});
      const rows=await response.json();if(!Array.isArray(rows))throw new Error('history_unavailable');
      total=Number(response.headers.get('content-range')?.split('/')[1])||total;
      readings.push(...rows);offset+=rows.length;
      if(rows.length<1000||(total!==null&&offset>=total))break;
    }
    const valid=readings.filter(r=>typeof r.temperature==='number'||typeof r.temperature==='string')
      .filter(r=>Number.isFinite(Number(r.temperature))&&Number(r.temperature)>=-40&&Number(r.temperature)<=80&&
        (typeof r.humidity==='number'||typeof r.humidity==='string')&&Number.isFinite(Number(r.humidity))&&Number(r.humidity)>=0&&Number(r.humidity)<=100);
    const metric=key=>valid.length?{avg:valid.reduce((s,r)=>s+Number(r[key]),0)/valid.length,
      min:Math.min(...valid.map(r=>Number(r[key]))),max:Math.max(...valid.map(r=>Number(r[key])))}:null;
    return {samples:valid.length,total,partial:total!==null?readings.length<total:offset>=this.maxRows,temp:metric('temperature'),humidity:metric('humidity')};
  }
  async read(query,{morning=false}={}){
    const range=queryPeriod(query,this.now());const groups=query.group==='all'?['devices','safety','access','climate']:[query.group];
    if (morning && query.period === 'day') {
      const noon = new Date(Date.parse(range.start) + 12 * 3600000).toISOString();
      if (range.end > noon) range.end = noon;
      range.label = 'Buổi sáng · ' + range.label;
    }
    const result={query,range,groups:{}};
    await Promise.all(groups.map(async group=>{
      if(group==='climate'){result.groups.climate=await this.climate(range);return;}
      const response=await this.request('rpc/home_activity_history',{method:'POST',body:JSON.stringify({
        p_device:this.device,p_group:group,p_start:range.start,p_end:range.end,p_bucket:query.period==='month'?'day':'hour',p_timezone:'Asia/Bangkok',
      })});
      const raw=await response.json();if(!Array.isArray(raw.summary))throw new Error('history_unavailable');
      result.groups[group]={summary:raw.summary.filter(r=>query.entity==='all'||r.entity===query.entity),
        events:(raw.events??[]).filter(r=>query.entity==='all'||r.entity===query.entity).slice(0,3),event_count:raw.event_count};
    }));return result;
  }
}
export function renderHistory(results){
  const lines=[];
  for(const result of results){
    lines.push(result.range.label+':');
    for(const [group,data]of Object.entries(result.groups)){
      if(group==='climate'){
        if(!data.samples){lines.push('• Chưa có mẫu nhiệt độ/độ ẩm được lưu.');continue;}
        lines.push(`• Nhiệt độ TB ${data.temp.avg.toFixed(1)}°C (thấp nhất ${data.temp.min.toFixed(1)}°C, cao nhất ${data.temp.max.toFixed(1)}°C).`);
        lines.push(`• Độ ẩm TB ${data.humidity.avg.toFixed(1)}% · ${data.samples} mẫu${data.partial?' · CHƯA TẢI ĐỦ, thống kê chỉ trên mẫu đã tải':''}.`);continue;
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
        if(action)lines.push(`  ${date.toLocaleTimeString('vi-VN',{timeZone:'Asia/Bangkok',hour:'2-digit',minute:'2-digit'})} ${action}${event.details?.name?' · '+String(event.details.name).slice(0,30):''}`);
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
  lines.push('Nguồn: lịch sử Supabase · giờ Việt Nam. Chỉ tính khoảng có dữ liệu; khoảng mất kết nối không được coi là tắt/an toàn.');
  return lines.join('\n').slice(0,2000);
}
