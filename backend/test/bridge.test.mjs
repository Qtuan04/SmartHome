import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync,rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {HomeBridge} from '../src/bridge-core.mjs';
const device='esp32_smarthome_bridge_test';
function options(t,fetcher){const directory=mkdtempSync(join(tmpdir(),'home-bridge-test-'));
 t.after(()=>{if(directory.startsWith(join(tmpdir(),'home-bridge-test-')))rmSync(directory,{recursive:true,force:true});});
 return {device,url:'https://example.invalid',key:'test',botToken:'test',chatId:'test',directory,fetcher};}
const packet=(values={})=>Buffer.from(JSON.stringify({device,ts:10,...values}));
test('Command acknowledgements require live exact-device state and expire',t=>{
 let time=Date.parse('2026-11-25T00:00:00Z');
 const bridge=new HomeBridge({...options(t),now:()=>new Date(time)});
 bridge.accept('esp32/device/state',packet({request_id:'wrong-device',device:'other'}));
 bridge.accept('esp32/device/state',packet({request_id:'retained'}),{retain:true});
 bridge.accept('esp32/mqsensor/data',packet({request_id:'sensor'}));
 assert.deepEqual(bridge.status().command_acks,[]);
 bridge.accept('esp32/device/state',packet({request_id:'command-1',light:'ON'}));
 assert.equal(bridge.status().command_acks[0].request_id,'command-1');
 assert.equal(bridge.status().command_acks[0].device,device);
 time+=120001;assert.deepEqual(bridge.status().command_acks,[]);
});
test('Bridge filters device/topic and retained state; live packets are durable',async t=>{
 const opts=options(t);const bridge=new HomeBridge(opts);
 assert.equal(bridge.accept('esp32/device/state',packet({light:'ON'}),{retain:true}),false);
 assert.equal(bridge.accept('esp32/light/cmd',packet({light:'ON'})),false);
 assert.equal(bridge.accept('esp32/device/state',packet({device:'another'})),false);
 assert.equal(bridge.accept('esp32/device/state',packet({light:'ON'})),true);
 const recovered=new HomeBridge(opts);
 assert.equal(recovered.queue.length,1);assert.equal(recovered.queue[0].ingest_id,bridge.queue[0].ingest_id);
});
test('Failed storage keeps original IDs/timestamps for retry after restart',async t=>{
 let fail=true;const sent=[];
 const opts=options(t,async(_url,req)=>{sent.push(JSON.parse(req.body));return {ok:!fail,status:fail?503:200};});
 let bridge=new HomeBridge(opts);
 bridge.accept('esp32/dht22/data',packet({status:'OK',temp_c:28,hum_pct:70}));
 await bridge.flush();assert.equal(bridge.queue.length,1);
 bridge=new HomeBridge(opts);fail=false;await bridge.flush();
 assert.deepEqual(sent[0],sent[1]);assert.equal(bridge.queue.length,0);
 assert.equal(new HomeBridge(opts).queue.length,0);
});
test('Telegram independent of storage, once per episode across process restart',async t=>{
 const messages=[];const opts=options(t,async(url,req)=>{assert.match(url,/telegram/);messages.push(JSON.parse(req.body));return {ok:true,json:async()=>({ok:true})};});
 let bridge=new HomeBridge(opts);
 bridge.accept('esp32/mqsensor/data',packet({gas:'DETECTED'}));
 bridge.accept('esp32/mqsensor/data',packet({gas:'DETECTED'}));
 bridge.accept('esp32/flamesensor/data',packet({fire:'DETECTED'}));
 await bridge.sendAlerts();assert.equal(messages.length,2);
 bridge=new HomeBridge(opts);await bridge.sendAlerts();assert.equal(messages.length,2);
 bridge.accept('esp32/mqsensor/data',packet({gas:'NORMAL'}));
 bridge.accept('esp32/mqsensor/data',packet({gas:'DETECTED'}));
 await bridge.sendAlerts();assert.equal(messages.length,3);
 bridge.setTelegram(false);bridge=new HomeBridge(opts);
 assert.equal(bridge.status().telegram_enabled,false);
});
test('Missing database RPC gives actionable SQL instruction and does not discard packets',async t=>{
 const bridge=new HomeBridge(options(t,async()=>({ok:false,status:404,json:async()=>({code:'PGRST202'})})));
 bridge.accept('esp32/device/state',packet({fan:'OFF'}));await bridge.flush();
 assert.match(bridge.status().database_error,/SUPABASE_ALL_IN_ONE/);assert.equal(bridge.queue.length,1);
});
