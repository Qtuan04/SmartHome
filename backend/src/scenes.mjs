import {readFileSync,writeFileSync,mkdirSync,renameSync} from 'node:fs';
import {dirname} from 'node:path';
export class SceneStore {
 constructor(path){this.path=path;this.values={'Về nhà':{light:'on',fan:'on',fan_speed:235},'Rời nhà':{light:'off',fan:'off'},'Đi ngủ':{light:'off',fan:'on',fan_speed:215}};try{this.values={...this.values,...JSON.parse(readFileSync(path,'utf8'))};}catch(e){if(e.code!=='ENOENT')throw e;}}
 save(name,value){
 if(!['Về nhà','Rời nhà','Đi ngủ'].includes(name)||!value||typeof value!=='object'||Array.isArray(value))throw Error('invalid_scene');
 if(value.fan_speed!==undefined && value.fan!=='on')throw Error('invalid_scene');
 const clocks=['light_on_at_minute','light_off_at_minute','fan_on_at_minute','fan_off_at_minute'];
 const keys=['light','fan','fan_speed','fan_off_timer_s','light_on_timer_s','light_off_timer_s','fan_on_timer_s',...clocks];
 if(Object.keys(value).some(k=>!keys.includes(k))||Object.entries(value).some(([k,v])=>['light','fan'].includes(k)?!['on','off'].includes(v):k==='fan_speed'?![215,235,255].includes(v):!Number.isInteger(v)||v<0||v>(clocks.includes(k)?1439:86400)))throw Error('invalid_scene');
 for(const device of ['light','fan'])for(const direction of ['on','off'])if(value[`${device}_${direction}_at_minute`]!==undefined&&value[`${device}_${direction}_timer_s`]!==undefined)throw Error('invalid_scene');
 const next={...this.values,[name]:value};mkdirSync(dirname(this.path),{recursive:true});writeFileSync(this.path+'.tmp',JSON.stringify(next));renameSync(this.path+'.tmp',this.path);this.values=next;return next;
 }
}
