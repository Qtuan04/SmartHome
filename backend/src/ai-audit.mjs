import {randomUUID} from 'node:crypto';
import {readFileSync,writeFileSync,renameSync,mkdirSync} from 'node:fs';
import {dirname} from 'node:path';
export class AiAudit {
  constructor(path){this.path=path;mkdirSync(dirname(path),{recursive:true});try{this.rows=JSON.parse(readFileSync(path,'utf8'));}catch{this.rows=[];}}
  save(){writeFileSync(this.path+'.tmp',JSON.stringify(this.rows.slice(-200)),{mode:0o600});renameSync(this.path+'.tmp',this.path);}
  add(message,plan){const row={id:randomUUID(),at:new Date().toISOString(),message:message.slice(0,1200),
    actions:plan.actions,status:plan.actions.length?'planned':'answered',reply:plan.reply,sources:plan.sources??[]};
    this.rows.push(row);this.rows=this.rows.slice(-200);this.save();return row.id;}
  report(id,status,requestId){
    if(!['confirmed','failed','unknown'].includes(status))throw new Error('invalid_result');
    const row=this.rows.find(row=>row.id===id);
    if(!row||row.status!=='planned'||!row.actions.length)throw new Error('invalid_audit_id');
    row.status=status;row.finished_at=new Date().toISOString();
    if(typeof requestId==='string'&&/^app_[0-9_]+$/.test(requestId))row.request_id=requestId;
    this.save();
  }
  recent(){return this.rows.slice(-50).reverse();}
}
