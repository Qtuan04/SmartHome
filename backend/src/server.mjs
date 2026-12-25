import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { pathToFileURL } from 'node:url';
import { queryPeriod } from './ai-history.mjs';
import { handleHomeMessage } from './xiaozhi-home.mjs';
import { conversationalReply, withLatestClimate } from './xiaozhi-voice.mjs';
import { getWebQuery } from './web-search.mjs';
import { normalizeVietnamese } from './home-intents.mjs';
import { smartAnswer } from './smart-assistant.mjs';
import { withCommandSource } from './command-log.mjs';
import { runSavedScene, sceneFromSpeech } from './scenes.mjs';
import { applyCompound, isCompoundOutput, localCompound } from './xiaozhi-actions.mjs';

const fields = ['device', 'power', 'speed', 'on_minutes', 'off_minutes'];
const assistantAssets = new Map([
  ['/xiaozhi.html', 'text/html'],
  ['/xiaozhi.js', 'text/javascript'],
  ['/voice-activity.mjs', 'text/javascript'],
]);
export function validatePlan(plan) {
  if (!plan || typeof plan.reply !== 'string' || !plan.reply.trim() || plan.reply.length > 2000 ||
      !Array.isArray(plan.actions) || plan.actions.length > 2 ||
      Object.keys(plan).some(k => !['reply', 'actions', 'queries'].includes(k))) throw new Error('invalid_plan');
  if(plan.queries!==undefined){
    if(!Array.isArray(plan.queries)||plan.queries.length>2||(plan.actions.length&&plan.queries.length))throw new Error('invalid_queries');
    for(const query of plan.queries)queryPeriod(query);
  }
  const seen = new Set();
  for (const action of plan.actions) {
    if (!action || Object.keys(action).length !== fields.length ||
        fields.some(k => !Object.hasOwn(action, k)) ||
        !['light', 'fan'].includes(action.device) || seen.has(action.device) ||
        !['on', 'off', 'keep'].includes(action.power) ||
        ![null, 'low', 'medium', 'high'].includes(action.speed)) throw new Error('invalid_plan');
    seen.add(action.device);
    for (const key of ['on_minutes', 'off_minutes']) {
      if (action[key] !== null && (!Number.isInteger(action[key]) || action[key] < 0 || action[key] > 1440))
        throw new Error('invalid_timer');
    }
    if (action.speed !== null && (action.device !== 'fan' || action.power !== 'on')) throw new Error('invalid_speed');
    if (action.power === 'keep' && action.speed === null && action.on_minutes === null && action.off_minutes === null)
      throw new Error('empty_action');
  }
  return plan;
}

// Flutter validates and executes proposals. This parser never publishes to MQTT.
export function buildLocalPlan(message) {
  const fallback = {reply:'Bạn có thể hỏi về dữ liệu nhà, nhập lệnh như “Bật quạt nhẹ và tắt sau 20 phút”, hoặc nhập “Tra cứu trên Internet” kèm chủ đề. Để trò chuyện về chủ đề khác, hãy mở Xiaozhi.',actions:[]};
  if (/[?？\-+]/.test(message)) return fallback;
  const text = normalizeVietnamese(message)
    .replace(/^(?:(?:hay|lam on|nho ban|ban oi|giup toi|giup minh) )+/, '')
    .replace(/(?: (?:giup toi|giup minh|voi|di))+$/, '');
  if (/^(?:bat|tat|mo) no(?: (?:di|voi|giup toi))?$/.test(text)) {
    return { reply: 'Bạn muốn điều khiển đèn phòng hay quạt?', actions: [] };
  }
  const actions = [];
  const speedMap = {nhe:'low',yeu:'low',vua:'medium',manh:'high',1:'low',2:'medium',3:'high'};
  let sharedVerb;
  for (const clause of text.split(' va ')) {
    const tail = clause.match(/^(bat|tat) sau (\d+) (phut|gio)$/);
    if (tail && actions.length === 1 && sharedVerb) {
      const minutes = Number(tail[2]) * (tail[3] === 'gio' ? 60 : 1);
      if (!minutes || minutes > 1440) return fallback;
      actions[0][tail[1] === 'bat' ? 'on_minutes' : 'off_minutes'] = minutes;
      sharedVerb = null;
      continue;
    }
    const match = clause.match(/^(?:(huy hen|hen) )?(?:(bat|mo|tat) )?(den(?: phong)?|quat)(?: (?:muc )?(nhe|yeu|vua|manh|[123]))?(?: sau (\d+) (phut|gio))?$/);
    if (!match) return fallback;
    const [,prefix,verb,target,speed,count,unit] = match;
    const op = verb || sharedVerb;
    const device = target === 'quat' ? 'fan' : 'light';
    const power = op === 'tat' ? 'off' : 'on';
    if (!op || actions.some(a=>a.device===device) || (prefix && !verb) ||
        (speed && (device !== 'fan' || power === 'off' || prefix || count))) return fallback;
    const action = {device,power,speed:speedMap[speed] ?? null,on_minutes:null,off_minutes:null};
    if (prefix || count) {
      const cancel = prefix === 'huy hen';
      const minutes = Number(count) * (unit === 'gio' ? 60 : 1);
      if (cancel ? count : (!minutes || minutes > 1440)) return fallback;
      action.power = 'keep';
      action[power+'_minutes'] = cancel ? 0 : minutes;
      sharedVerb = null;
    } else sharedVerb = op;
    actions.push(action);
  }
  return validatePlan({reply:'Đề xuất điều khiển thiết bị theo yêu cầu.',actions});
}

export function makeServer({chatHistory,historyReader,audit,sceneStore,synthesize,webSearch} = {}) {
  // Demo server binds only to this computer. No public deployment or shared secret in Flutter.
  let busy = false;
  const homeConversations = new Map();
  let calls = [];
  const server = createServer(async (req, res) => {
    const origin = req.headers.origin;
    let allowed = !origin;
    if (origin) {
      try { const url = new URL(origin); allowed = ['http:', 'https:'].includes(url.protocol) &&
        ['localhost', '127.0.0.1', '[::1]'].includes(url.hostname); } catch { allowed = false; }
    }
    const localHost = /^(localhost|127\.0\.0\.1|\[::1\])(:\d+)?$/.test(req.headers.host ?? '') ||
      (!origin && /^10\.0\.2\.2(:\d+)?$/.test(req.headers.host ?? ''));
    if (!allowed || !localHost) {
      res.writeHead(403); res.end(); return;
    }
    if (origin) { res.setHeader('Access-Control-Allow-Origin', origin); res.setHeader('Vary', 'Origin'); }
    res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
    res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');
    res.setHeader('Cache-Control', 'no-store');
    const send = (status, value) => { res.writeHead(status, {'Content-Type': 'application/json; charset=utf-8'}); res.end(JSON.stringify(value)); };
    if (req.method === 'OPTIONS') { res.writeHead(204); res.end(); return; }
    const assetType = assistantAssets.get(req.url.split('?')[0]);
    if (req.method === 'GET' && assetType) {
      try {
        const asset = await readFile(new URL('../../web' + req.url.split('?')[0], import.meta.url));
        res.writeHead(200, {'Content-Type': assetType + '; charset=utf-8'});
        res.end(asset);
      } catch {
        send(404, {error: 'Chưa tìm thấy giao diện trợ lý.'});
      }
      return;
    }
    if (req.url === '/xiaozhi/history' && req.method === 'POST' && chatHistory) {
      return chatHistory(req, send);
    }
    const speechOnly = req.url === '/xiaozhi/speech';
    if ((speechOnly || req.url === '/xiaozhi/text-audio') && req.method === 'POST') {
      if (!synthesize) { send(503, { error: 'Chưa bật chuyển chữ cho Xiaozhi.' }); return; }
      if (!req.headers['content-type']?.startsWith('application/json')) {
        send(415, { error: 'Yêu cầu phải là JSON.' }); return;
      }
      let value, conversationId, profile, voice, memory;
      try {
        let body = '';
        req.setEncoding('utf8');
        for await (const chunk of req) {
          body += chunk;
          if (Buffer.byteLength(body) > 8192) throw Error();
        }
        const request = JSON.parse(body);
        value = request?.text?.trim();
        voice = request?.voice === true;
        memory = request?.memory;
        if (typeof request?.profile === 'string' && /^[a-f0-9-]{36}$/i.test(request.profile)) profile = request.profile;
        if (typeof request?.conversation === 'string' && /^[\da-f-]{36}$/i.test(request.conversation)) {
          conversationId = request.conversation;
        }
        if (!value || value.length > 1200) throw Error();
      } catch {
        send(400, { error: 'Tin nhắn không hợp lệ.' }); return;
      }
      try {
        // Read replies verbatim without interpreting them as new commands.
        if (speechOnly) {
          const wav = await synthesize(value);
          res.writeHead(200, { 'Content-Type': 'audio/wav' });
          res.end(wav);
          return;
        }
        const query = getWebQuery(value);
        if (query !== null) {
          if (conversationId) homeConversations.delete(conversationId);
          if (!query || query.length > 240) { send(200, { reply: 'Hãy nhập nội dung cần tìm, tối đa 240 ký tự.' }); return; }
          if (!webSearch) { send(200, { reply: 'Tính năng tra cứu chưa được cấu hình.' }); return; }
          try {
            const { provider, sources } = await webSearch(query);
            send(200, { reply: sources.length ? `Kết quả từ ${provider}` : `Không tìm thấy kết quả trên ${provider}.`, sources });
          } catch {
            send(200, { reply: 'Chưa truy cập được dịch vụ tìm kiếm. Hãy thử lại sau.' });
          }
          return;
        }
        let context;
        if (conversationId) {
          const now = Date.now();
          const previous = homeConversations.get(conversationId);
          // Keep the conversation context for 30 minutes so follow-ups keep working.
          context = previous && now - previous.at < 1800000 ? previous : {};
          context.at = now;
          context.profile = profile;
          homeConversations.delete(conversationId);
          homeConversations.set(conversationId, context);
          if (homeConversations.size > 100) homeConversations.delete(homeConversations.keys().next().value);
        }
        const allowControl = !voice || process.env.XIAOZHI_ALLOW_HOME_CONTROL === 'true';
        if (isCompoundOutput(value)) {
          const plan = localCompound(value);
          if (!allowControl || plan) {
            const reply = allowControl
              ? await withCommandSource(voice ? 'xiaozhi-voice' : 'chat',
                () => applyCompound(plan, server.homeBridge?.()))
              : 'Điều khiển thiết bị chưa được bật cho phiên thoại.';
            send(200, {reply});
          } else {
            const wav = await synthesize(value);
            res.writeHead(200, {'Content-Type': 'audio/wav'});
            res.end(wav);
          }
          return;
        }
        const scene = sceneFromSpeech(value);
        if (scene) {
          const reply = allowControl
            ? await withCommandSource(voice ? 'xiaozhi-voice' : 'chat', () => server.runScene(scene))
            : 'Điều khiển ngữ cảnh chưa được bật cho phiên thoại.';
          send(200, { reply });
          return;
        }
        const bridge = server.homeBridge?.();
        const coach = context && profile && allowControl ? bridge?.coach : null;
        coach?.restoreMemory(profile, memory);
        const before = coach?.memory(profile);
        const reply = await withCommandSource(voice ? 'xiaozhi-voice' : 'chat',
          () => handleHomeMessage(value, bridge, { historyReader, context, allowControl }));
        if (reply !== null) {
          const after = coach?.memory(profile);
          const changed = JSON.stringify(before) !== JSON.stringify(after);
          const answer = await withLatestClimate(reply, historyReader);
          send(200, { reply: conversationalReply(answer), memory: changed ? after : undefined });
          return;
        }
        const wav = await synthesize(value);
        res.writeHead(200, { 'Content-Type': 'audio/wav' });
        res.end(wav);
      } catch {
        send(503, { error: 'Chưa chuyển được chữ thành âm thanh cho Xiaozhi.' });
      }
      return;
    }
    if(req.url==='/scenes' && req.method==='GET'){send(sceneStore?200:503,sceneStore?.values??{error:'Chưa cấu hình ngữ cảnh.'});return;}
    if(req.url==='/scenes' && req.method==='POST'){
      if(!sceneStore){send(503,{error:'Chưa cấu hình ngữ cảnh.'});return;}
      try{if(!req.headers['content-type']?.startsWith('application/json'))throw Error();let body='';for await(const chunk of req){body+=chunk.toString();if(body.length>2000)throw Error();}const value=JSON.parse(body);send(200,sceneStore.save(value.name,value.actions));}catch{send(400,{error:'Không lưu được ngữ cảnh.'});}return;
    }
    if(req.url==='/ai/audit'&&req.method==='GET'){send(200,audit?.recent()??[]);return;}
    if(req.url==='/ai/result'&&req.method==='POST'){
      if(!audit){send(503,{error:'Nhật ký AI chưa được cấu hình.'});return;}
      if(!req.headers['content-type']?.startsWith('application/json')){send(415,{error:'Yêu cầu phải là JSON.'});return;}
      try{let text='';for await(const chunk of req){text+=chunk.toString();if(text.length>500)throw new Error();}
        const value=JSON.parse(text);audit.report(value.id,value.status,value.request_id);send(200,{ok:true});
      }catch{send(400,{error:'Kết quả lệnh không hợp lệ.'});}return;
    }
    if (req.url === '/xiaozhi/alerts' && req.method === 'GET') {
      const snapshot = server.homeBridge?.()?.snapshot() ?? {};
      send(200, { fire: snapshot.fire, gas: snapshot.gas, temp_c: snapshot.temp_c });
      return;
    }
    if (req.url === '/xiaozhi/timer-events' && req.method === 'GET') {
      const bridge = server.homeBridge?.();
      send(200, {device: bridge?.status?.().device, events: bridge?.timerEvents?.() ?? []});
      return;
    }
    if (req.url === '/bridge' && req.method === 'GET') {
      const bridge = server.homeBridge?.();
      send(bridge ? 200 : 503, bridge ? bridge.status() : {error:'Bộ thu nền chưa được cấu hình.'}); return;
    }
    if (req.url === '/bridge/telegram' && req.method === 'POST') {
      const bridge = server.homeBridge?.();
      if (!bridge) {send(503,{error:'Bộ thu nền chưa chạy.'});return;}
      if (!req.headers['content-type']?.startsWith('application/json')) {send(415,{error:'Yêu cầu phải là JSON.'});return;}
      try {
        let text=''; for await(const chunk of req){text+=chunk.toString();if(text.length>100)throw new Error();}
        const value=JSON.parse(text); if(typeof value.enabled!=='boolean')throw new Error();
        bridge.setTelegram(value.enabled);send(200,bridge.status());
      }catch{send(400,{error:'Không lưu được tùy chọn Telegram.'});}
      return;
    }
    if (req.url === '/health' && req.method === 'GET') { send(200, { ready: true, provider: 'local' }); return; }
    if (req.url !== '/chat' || req.method !== 'POST') { send(404, {error: 'Không có địa chỉ này.'}); return; }
    if (!req.headers['content-type']?.startsWith('application/json')) { send(415, { error: 'Yêu cầu phải là JSON.' }); return; }
    calls = calls.filter(time => Date.now() - time < 60000);
    if (busy || calls.length >= 12) { send(429, {error: 'Hãy chờ yêu cầu trước hoàn tất rồi thử lại.'}); return; }
    busy = true;
    calls.push(Date.now());
    try {
      let text = '';
      req.setEncoding('utf8');
      for await (const chunk of req) {
        text += chunk.toString();
        if (Buffer.byteLength(text) > 32000) throw Object.assign(new Error('Yêu cầu quá dài.'), {status: 413});
      }
      let body;
      try { body = JSON.parse(text); } catch { throw Object.assign(new Error('JSON không hợp lệ.'), {status: 400}); }
      if(typeof body?.message!=='string'||!body.message.trim()||body.message.length>1200){
        send(400,{error:'Câu hỏi cần có từ 1 đến 1200 ký tự.'});return;
      }
      const previousMessage = Array.isArray(body.history)
        ? body.history.findLast(entry => entry?.role === 'user')?.text : undefined;
      const query = getWebQuery(body.message);
      if (query !== null) {
        if (!query || query.length > 240) {
          send(200, { reply: 'Hãy nhập nội dung cần tìm, tối đa 240 ký tự.', actions: [] }); return;
        }
        try {
          if (!webSearch) throw new Error('Search unavailable');
          const { provider, sources } = await webSearch(query);
          const reply = sources.length
            ? ['Kết quả từ ' + provider, ...sources.map(source =>
                source.title + '\n' + source.summary + '\n' + source.url)].join('\n\n')
            : 'Không tìm thấy kết quả trên ' + provider + '.';
          send(200, { reply, actions: [] });
        } catch {
          send(200, { reply: 'Chưa truy cập được dịch vụ tìm kiếm. Hãy thử lại sau.', actions: [] });
        }
        return;
      }
      const local = await smartAnswer({
        message: body.message, bridge: server.homeBridge?.(), historyReader, previousMessage,
      });
      if(local){send(200,{reply:local,actions:[],queries:[],sources:['IoTHome · ESP32/Supabase']});return;}
      const plan = buildLocalPlan(body.message);
      if(audit)plan.id=audit.add(body.message,plan);
      send(200, plan);
    } catch (error) {
      send(error.status ?? 502, { error: error.status ? error.message : 'Không đọc được phản hồi AI. Hãy thử lại.' });
    } finally { busy = false; }
  });
  server.runScene = name => runSavedScene(name, sceneStore, server.homeBridge?.());
  return server;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const port = Number(process.env.PORT || 8787);
  makeServer().listen(port, '127.0.0.1', () => console.log(`Trợ lý AI: http://127.0.0.1:${port} (chỉ trên máy này)`));
}

