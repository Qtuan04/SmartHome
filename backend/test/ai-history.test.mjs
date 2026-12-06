import {test} from 'node:test';
import assert from 'node:assert/strict';
import {queryPeriod,HistoryReader,renderHistory} from '../src/ai-history.mjs';
import {cleanHistory,validatePlan} from '../src/server.mjs';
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
 fetcher:async(url,options)=>{assert.match(url,/home_activity_history$/);const body=JSON.parse(options.body);assert.equal(body.p_device,'esp32_smarthome_test');assert.equal(body.p_timezone,'Asia/Bangkok');return {ok:true,json:async()=>({summary:[{entity:'fan',observed:true,on_seconds:101.6,on_count:1,off_count:1},{entity:'light',observed:true,on_seconds:999}],events:[]})};}});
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
test('Conversation context is bounded and excludes unsupported roles',()=>{
 const result=cleanHistory([{role:'system',text:'untrusted'},...Array.from({length:9},()=>({role:'assistant',text:'a'.repeat(900)}))]);
 assert.equal(result.length,6);assert.ok(result.every(item=>item.role==='model'&&item.parts[0].text.length===600));
});
