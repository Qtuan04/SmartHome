import {test} from 'node:test';
import assert from 'node:assert/strict';
import {queryPeriod,HistoryReader,renderHistory} from '../src/ai-history.mjs';
import {validatePlan} from '../src/server.mjs';
const now=new Date('2026-11-22T12:00:00Z');
const query={group:'devices',entity:'fan',period:'day',date:'2026-11-21'};
test('AI dates use UTC+7 and reject future, invalid dates and extra fields',()=>{
 const range=queryPeriod(query,now);
 assert.equal(range.start,'2026-11-20T17:00:00.000Z');assert.equal(range.end,'2026-11-21T17:00:00.000Z');
 assert.equal(queryPeriod({...query,period:'month',date:'2024-02-15'},now).end,'2024-02-29T17:00:00.000Z');
 for(const change of [{date:'2026-11-23'},{date:'2026-02-30'},{entity:'door'},{extra:1}])assert.throws(()=>queryPeriod({...query,...change},now));
 assert.throws(()=>validatePlan({reply:'test',queries:[query],actions:[{device:'fan',power:'off',speed:null,on_minutes:null,off_minutes:null}]}));
});
test('History response filters the selected device and keeps seconds exact',async()=>{
 const reader=new HistoryReader({url:'https://example.invalid',key:'test',device:'esp32_smarthome_test',now:()=>now,
 fetcher:async(url,options)=>{assert.match(url,/home_activity_history$/);const body=JSON.parse(options.body);assert.equal(body.p_device,'esp32_smarthome_test');assert.equal(body.p_timezone,'Asia/Ho_Chi_Minh');return {ok:true,json:async()=>({summary:[{entity:'fan',observed:true,on_seconds:101.6,on_count:1,off_count:1},{entity:'light',observed:true,on_seconds:999}],events:[]})};}});
 const result=await reader.read(query);assert.equal(result.groups.devices.summary.length,1);
 assert.match(renderHistory([result]),/1 phút 42 giây/);assert.doesNotMatch(renderHistory([result]),/999/);
});
test('Climate limits expose partial results and invalid sensor samples are excluded',async()=>{
 const reader=new HistoryReader({url:'https://example.invalid',key:'test',device:'esp32_smarthome_test',now:()=>now,maxRows:2,
 fetcher:async()=>({ok:true,headers:new Headers({'content-range':'0-1/3'}),json:async()=>[{temperature:28,humidity:70},{temperature:29,humidity:150}]})});
 const result=await reader.read({group:'climate',entity:'all',period:'day',date:'2026-11-21'});
 assert.equal(result.groups.climate.samples,1);assert.equal(result.groups.climate.partial,true);assert.equal(result.groups.climate.temp.avg,28);
 assert.match(renderHistory([result]),/CHƯA TẢI ĐỦ/);
});
test('calendar weeks cross years and annual activity sums disjoint RPC windows', async () => {
 const week = queryPeriod({...query,period:'week',date:'2025-01-01'},now);
 assert.equal(week.start,'2024-12-29T17:00:00.000Z');
 assert.equal(week.end,'2025-01-05T17:00:00.000Z');
 const windows = [];
 const reader = new HistoryReader({url:'https://example.invalid',key:'test',device:'unit',now:()=>now,
   fetcher:async (_,options)=>{
     const body=JSON.parse(options.body);
     assert.equal(body.p_bucket,'day');
     assert.ok(Date.parse(body.p_end)-Date.parse(body.p_start)<=32*86400000);
     if(windows.length)assert.equal(body.p_start,windows.at(-1).p_end);
     windows.push(body);
     return {ok:true,json:async()=>({summary:[{entity:'fan',observed:true,on_count:1,on_seconds:20}]})};
   }});
 const result=await reader.read({...query,period:'year',date:'2024-06-15'});
 assert.equal(windows[0].p_start,'2023-12-31T17:00:00.000Z');
 assert.equal(windows.at(-1).p_end,'2024-12-31T17:00:00.000Z');
 assert.equal(result.groups.devices.summary[0].on_seconds,20*windows.length);
 assert.equal(result.groups.devices.summary[0].on_count,windows.length);
});
test('usage ranks recorded time, distinguishes missing days and finds recurring local hours',async()=>{
 const row=(day,hour,seconds,coverage=3600)=>({entity:'fan',at:`2026-11-${day}T${hour}:00:00+07:00`,
   observed:true,on_seconds:seconds,coverage_seconds:coverage});
 const series=[row(16,18,60),row(17,18,20),row(17,22,600),row(19,12,0)];
 for(let hour=0;hour<24;hour++)series.push(row(18,String(hour).padStart(2,'0'),0));
 const reader=new HistoryReader({url:'https://example.invalid',key:'test',device:'unit',now:()=>now,
   fetcher:async(_,options)=>{
     assert.equal(JSON.parse(options.body).p_bucket,'hour');
     return {ok:true,json:async()=>({summary:[{entity:'fan',observed:true}],series})};
   }});
 const answer=renderHistory([await reader.read({...query,period:'week'},{usage:true})]);
 for(const line of ['Nhiều nhất: 17/11','Ít nhất trong các ngày có hoạt động: 16/11','18h–19h (2/2',
   'Không bật cả ngày: 18/11','trong phần ngày có dữ liệu: 19/11','Thiếu toàn bộ dữ liệu: 20/11–22/11']) assert.ok(answer.includes(line),line);
});
