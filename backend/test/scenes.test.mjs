import {test} from 'node:test';
import assert from 'node:assert/strict';
import {mkdtempSync,rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {SceneStore} from '../src/scenes.mjs';
test('Scenes persist across restart and reject unsupported or unsafe actions',()=>{
  const dir=mkdtempSync(join(tmpdir(),'iothome-scenes-'));
  try {
    const path=join(dir,'scenes.json');const store=new SceneStore(path);
    const actions={light:'off',fan:'on',fan_speed:215,fan_off_timer_s:3600};
    store.save('Đi ngủ',actions);
    assert.deepEqual(new SceneStore(path).values['Đi ngủ'],actions);
    for(const invalid of [{door:'open'},{fan_speed:1},{fan_off_timer_s:-1},{fan_off_timer_s:86401},{light:'toggle'},{alarm:false}])assert.throws(()=>store.save('Đi ngủ',invalid));
    assert.deepEqual(new SceneStore(path).values['Đi ngủ'],actions);
    assert.throws(()=>store.save('Unknown',actions));
    store.save('Về nhà',{light:'off',fan:'off',light_on_at_minute:1080,light_off_at_minute:1200,fan_on_timer_s:600});
    assert.equal(new SceneStore(path).values['Về nhà'].light_on_at_minute,1080);
    for(const invalid of [{light_on_at_minute:1440},{light_on_at_minute:-1},{light_on_at_minute:30,light_on_timer_s:60}])assert.throws(()=>store.save('Về nhà',invalid));
    store.save('Về nhà',{});assert.deepEqual(store.values['Về nhà'],{});
  } finally {rmSync(dir,{recursive:true,force:true});}
});
