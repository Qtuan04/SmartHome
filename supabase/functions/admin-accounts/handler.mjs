const headers = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Cache-Control': 'no-store',
};
const reply = (status, code) => Response.json({code}, {status, headers});
const uuid = /^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i;

export function handler(url, key, send = fetch) {
  return async req => {
    if (req.method === 'OPTIONS') return new Response('ok', {headers});
    if (req.method !== 'POST') return reply(405,'invalid');
    if (!key || !url) return reply(503,'setup');
    const token = req.headers.get('authorization');
    if (!/^Bearer [^ ]+$/i.test(token ?? '')) return reply(401,'denied');
    const body = await req.json().catch(()=>null);
    if (!body || typeof body.login !== 'string') return reply(400,'invalid');
    const {action, password, id=null, home=null, admin=false} = body;
    const login = body.login.trim().toLowerCase();
    const name = typeof body.name === 'string' ? body.name.trim() : '';
    const create = action === 'create';
    if (!['create','edit','reset','lock','unlock','delete'].includes(action) ||
        (create ? !/^[a-z0-9_]{3,32}$/.test(login) || id !== null : !uuid.test(id) || home !== null || admin !== false) ||
        typeof admin !== 'boolean' || (home !== null && (admin || !uuid.test(home))) ||
        ((create || action === 'edit') && (!name || name.length > 80)) ||
        ((create || action === 'reset') && (typeof password !== 'string' || password.trim().length < 8 || password.length > 72))) {
      return reply(400,'invalid');
    }
    const call = async (path, method, payload, auth = 'Bearer '+key) => {
      const res = await send(url+path, {method, headers:{
        apikey:key, authorization:auth, 'Content-Type':'application/json',
      }, body: JSON.stringify(payload), signal:AbortSignal.timeout(10000)});
      return {ok:res.ok, data:await res.json().catch(()=>null)};
    };
    const rpc = (name, args)=>call('/rest/v1/rpc/iothome_account_'+name,'POST',args);
    let reserved = false;
    try {
      const actor = await call('/auth/v1/user','GET',undefined,token);
      if (!actor.ok || !actor.data?.id || actor.data.id === id) return reply(403,'denied');
      const start = await rpc('begin',{p_actor:actor.data.id,p_target:id,p_login:login,p_action:action,p_home:home,p_admin:admin});
      if (!start.ok || !start.data?.ticket) {
        const reason = start.data?.message;
        return reply(403,['owner','protected','home','denied','busy'].includes(reason) ? reason : 'setup');
      }
      reserved = true;
      let payload;
      if (create) payload = {email:login+'@iothome.invalid', email_confirm:true, password,
        user_metadata:{username:login,display_name:name}};
      if (action === 'edit') payload = {user_metadata:{display_name:name}};
      if (action === 'reset') payload = {password};
      if (action === 'lock' || action === 'unlock') payload = {ban_duration:action==='lock'?'876000h':'none'};
      const res = await call('/auth/v1/admin/users'+(create?'':'/'+id),
        create?'POST':action==='delete'?'DELETE':'PUT',payload);
      const finish = await rpc('finish',{p_ticket:start.data.ticket,p_ok:res.ok,p_created:create && res.ok ? res.data?.id ?? null : null});
      if (!res.ok) {
        const code = res.data?.error_code ?? res.data?.code;
        return reply(409,['email_exists','user_already_exists'].includes(code)?'duplicate':code==='weak_password'?'weak':'rejected');
      }
      if (!finish.ok || finish.data !== 'done') return reply(409,finish.data==='partial'?'partial':'unknown');
      return reply(200,'done');
    } catch {
      return reply(503,reserved?'unknown':'unavailable');
    }
  };
}
