import { existsSync, readFileSync } from 'node:fs';
import { execFile } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';
import WebSocket, { WebSocketServer } from 'ws';
import { groupedOutputRequest, handleHomeMessage } from './xiaozhi-home.mjs';
import { normalizeVietnamese } from './home-intents.mjs';
import { withCommandSource } from './command-log.mjs';
import { sceneFromSpeech } from './scenes.mjs';
import { applyCompound, isCompoundOutput, localCompound } from './xiaozhi-actions.mjs';

const python = fileURLToPath(new URL('../../.tools/risk-env/Scripts/python.exe', import.meta.url));
const recognizer = fileURLToPath(new URL('../recognize-home.py', import.meta.url));

export function conversationalReply(reply) {
  if (!reply) return reply;
  const lines = reply.replace(/ \((?:Lưu ý:|dữ liệu (?:trạng thái phủ|chỉ phủ))[^)\n]*\)/gi, '')
    .replace(/ \((\d+ lần bật)\)/g, ', $1').split('\n').map(line => {
    if (!/^(Nhiệt độ|Độ ẩm|Ánh sáng) (trung bình|cao nhất|thấp nhất):/.test(line)) return line;
    return line.replace(/([\d,]+)% \([+−][\d,]+%\)/g, '$1 điểm phần trăm')
      .replace(/°C \([+−][\d,]+%\)/g, '°C');
  });
  const report = lines.some(line => line.startsWith('ESP32: '));
  const offline = lines.includes('ESP32: chưa nhận được bản tin mới');
  const sentences = [];
  const missing = [];
  for (const line of lines) {
    if (line.startsWith('• bắt đầu ') && lines.some(summary =>
      summary.endsWith('Gần nhất: ' + line.slice(2) + '.'))) continue;
    if (line.startsWith('ESP32: ')) continue;
    const [label, value] = line.split(': ');
    if (!value || !/^(Nhiệt độ|Độ ẩm|Ánh sáng|Khí gas|Cảm biến lửa|Lệnh servo cửa|Đèn sân|Đèn phòng|Quạt|Cảnh báo cửa)$/.test(label)) {
      sentences.push(line.replace(/^Bản ghi gần nhất lúc (\d+:\d+):\d+ (\d+)\/(\d+)\/(\d+) có /,
        'Lần gần nhất mình đo được vào $1 ngày $2/$3/$4, ')
        .replace(/^ESP32 xác nhận đã (bật|tắt) (.+)\.$/, 'Đã $1 $2, ESP32 đã xác nhận.'));
      continue;
    }
    const name = label === 'Lệnh servo cửa' ? 'cửa' : label.toLowerCase();
    if (value.startsWith('chưa có')) {
      missing.push(name);
      continue;
    }
    if (label === 'Nhiệt độ') sentences.push('Trong nhà mình đang khoảng ' + value + '.');
    else if (label === 'Độ ẩm') sentences.push('Độ ẩm hiện là ' + value + '.');
    else if (label === 'Ánh sáng') sentences.push('Độ sáng đo được là ' + value + '.');
    else if (label === 'Lệnh servo cửa') sentences.push('Lệnh gần nhất cho cửa là ' + value + '.');
    else if (label === 'Khí gas' || label === 'Cảm biến lửa') {
      if (value.startsWith('đang phát hiện')) sentences.unshift('Cảnh báo! Cảm biến ' + value + '.');
      else sentences.push('Cảm biến ' + value + '.');
    } else sentences.push(label + ' ' + value + '.');
  }
  if (offline) sentences.unshift('Mình chưa nhận được dữ liệu mới từ nhà bạn.');
  else if (missing.length) sentences.unshift('Mình chưa có dữ liệu mới về ' + missing.join(', ') + '.');
  if (report && !sentences.length) return reply;
  return sentences.join(' ')
    .replace(/ \(lệnh từ [^()]*\)/gi, '')
    .replace(/\(([^()]+)\)/g, '$1')
    .replace(/\.{2,}/g, '.')
    .replace(/°C\. Độ ẩm hiện là/g, '°C, độ ẩm là')
    .replace('Đèn sân đang tắt. Đèn phòng đang tắt.', 'Đèn sân và đèn phòng đều đang tắt.')
    .replace('Đèn sân đang bật. Đèn phòng đang bật.', 'Đèn sân và đèn phòng đều đang bật.')
    .replace('Cảm biến không phát hiện khí gas. Cảm biến không phát hiện lửa.',
    'Các cảm biến không phát hiện khí gas hay lửa.');
}

function recognizeHome(packets) {
  if (!existsSync(python) || !packets.length) return [];
  return new Promise(resolve => {
    const child = execFile(python, [recognizer], { windowsHide: true, timeout: 5000 }, (error, output) => {
      if (error) return resolve([]);
      try { resolve(JSON.parse(output)); } catch { resolve([]); }
    });
    child.stdin.on('error', () => resolve([]));
    child.stdin.end(JSON.stringify(packets));
  });
}

export function resolveVoiceQuestion(original, words) {
  if (!original || !words.length) return original;
  const text = normalizeVietnamese(original);
  // Preserve explicit devices, commands, dates and questions already understood.
  if (/\b(bat|tat|mo|dong|quat|den|cua|gas|lua|hen|dung|lich su|hom qua|tuan|thang|nhiet do|do am|tinh trang|bao cao|anh sang)\b/.test(text)) return original;
  const heard = words.join(' ');
  if (/độ ẩm (hiện tại|là bao nhiêu)/.test(heard)) return 'Độ ẩm hiện tại là bao nhiêu?';
  if (/độ trong nhà.*nhiêu/.test(heard)) return 'Nhiệt độ trong nhà bao nhiêu?';
  if (/cáo (?:tình )?trạng ngôi|tình trạng ngôi nhà/.test(heard)) return 'Báo cáo tình trạng ngôi nhà';
  return original;
}

export async function readVoiceQuestion(message, bridge, historyReader, context) {
  if (typeof message !== 'string' || !message.trim() || message.length > 1200) return null;
  // Vietnamese accent folding would turn “lựa” (choose) into “lửa” (fire).
  message = message.normalize('NFC').replace(/(?<!\p{L})lựa(?!\p{L})/giu, 'luachon');
  const text = normalizeVietnamese(message);
  if (/^(?:hay )?(?:bat|tat|mo|dong) (?:cai gi|cai ay|thiet bi nao do|gi do)$/.test(text)) {
    return 'Mình chưa nghe rõ thiết bị. Bạn vui lòng nói lại tên thiết bị và thao tác.';
  }
  // Actuation stays on the existing MCP path. Never replay an STT event as a command.
  if (/\b(bat|tat|mo|dong|chinh quat|giam|tang|hen|quy tac|toi thich|xac nhan)\b/.test(text) &&
      !/^(?:trong )?(?:thang|tuan|nam|ngay) (?:nay|truoc|qua)\b/.test(text) &&
      !/\b(dang|da|chua|khong|hay tat|hay dong|bao lau|may lan|lich su|hom qua|tai sao|vi sao|lan cuoi|gan nhat|luc nao|khi nao|bao nhieu lan)\b/.test(text)) return null;
  const overview = /^(?:trong )?nha(?: toi| minh| em)? (?:hien tai |bay gio )?co (?:du lieu |thong tin |nhung )?gi(?: khong)?$/.test(text);
  const reply = await handleHomeMessage(overview ? 'Tổng quan nhà' : message, bridge, {
    historyReader, context, allowControl: false,
  });
  return withLatestClimate(reply, historyReader);
}

export async function withLatestClimate(reply, historyReader) {
  if (!historyReader?.device || !/(Nhiệt độ|Độ ẩm): chưa có dữ liệu mới/.test(reply)) return reply;
  try {
    const params = new URLSearchParams({
      device_id: 'eq.' + historyReader.device, select: 'created_at,temperature,humidity',
      order: 'created_at.desc', limit: '1',
    });
    const response = await historyReader.request('dht_data?' + params);
    const [last] = await response.json();
    if (!last?.created_at || !Number.isFinite(last.temperature) || !Number.isFinite(last.humidity)) return reply;
    const at = new Date(last.created_at).toLocaleString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' });
    return reply + '\nBản ghi gần nhất lúc ' + at + ' có nhiệt độ ' + last.temperature +
      '°C và độ ẩm ' + last.humidity + '%.';
  } catch {
    return reply;
  }
}

export function attachXiaozhiVoice(server, env = process.env, historyReader) {
  const relay = new WebSocketServer({ noServer: true, maxPayload: 16384 });
  server.on('upgrade', (request, socket, head) => {
    if (request.url !== '/xiaozhi/voice' ||
        !/^(localhost|127\.0\.0\.1)(:\d+)?$/.test(request.headers.host ?? '') ||
        !/^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(request.headers.origin ?? '')) {
      socket.destroy();
      return;
    }
    const busy = relay.clients.size > 0;
    relay.handleUpgrade(request, socket, head, browser => {
      if (busy) {
        browser.close(1013, 'Another voice session is active');
        return;
      }
      let upstream;
      try {
        const path = env.XIAOZHI_CLIENT_CONFIG ||
          join(env.LOCALAPPDATA, 'py-xiaozhi', 'py-xiaozhi', 'config', 'config.json');
        const { SYSTEM_OPTIONS: config } = JSON.parse(readFileSync(path, 'utf8'));
        const { WEBSOCKET_URL, WEBSOCKET_ACCESS_TOKEN } = config.NETWORK;
        const url = new URL(WEBSOCKET_URL);
        if (url.protocol !== 'wss:' || !WEBSOCKET_ACCESS_TOKEN || !config.DEVICE_ID || !config.CLIENT_ID) throw Error();
        upstream = new WebSocket(url, {
          handshakeTimeout: 10000, maxPayload: 65536,
          headers: {
            Authorization: `Bearer ${WEBSOCKET_ACCESS_TOKEN.replace(/^Bearer /i, '')}`,
            'Protocol-Version': '1', 'Device-Id': config.DEVICE_ID, 'Client-Id': config.CLIENT_ID,
          },
        });
      } catch {
        browser.close(1011, 'Xiaozhi client configuration unavailable');
        return;
      }
      const forward = (from, to) => from.on('message', (data, binary) => {
        if (to.readyState === WebSocket.OPEN && to.bufferedAmount < 262144) to.send(data, { binary });
      });
      upstream.on('open', () => {
        if (browser.readyState === WebSocket.OPEN) browser.send(JSON.stringify({ type: 'relay_ready' }));
      });
      upstream.on('error', () => browser.close(1011, 'Xiaozhi connection failed'));
      upstream.on('close', () => browser.close());
      browser.on('close', () => upstream.terminate());
      browser.on('error', () => upstream.terminate());
      let frames;
      let recognition = [];
      let turn;
      const clearTurn = () => {
        if (server.voiceOutputTurn === turn?.reply) server.voiceOutputTurn = undefined;
        if (server.voiceCompoundInput === turn?.input) server.voiceCompoundInput = undefined;
        if (turn && !turn.claimed) turn.finish(null);
        turn?.setInput(null);
        turn = undefined;
      };
      browser.on('close', clearTurn);
      browser.on('message', (data, binary) => {
        if (binary) {
          if (frames && frames.length < 200 && data.length <= 1500) frames.push(data.toString('base64'));
          else frames = undefined;
          return;
        }
        let event;
        try { event = JSON.parse(data.toString()); } catch { return; }
        if (event.type !== 'listen') return;
        if (event.state === 'start') {
          clearTurn();
          frames = [];
          recognition = [];
        } else if (event.state === 'stop') {
          if (!turn && env.XIAOZHI_ALLOW_HOME_CONTROL === 'true') {
            const {promise, resolve} = Promise.withResolvers();
            const input = Promise.withResolvers();
            turn = {reply: promise, finish: resolve, input: input.promise, setInput: input.resolve,
              claimed: false, expires: Date.now() + 6000};
            const pending = turn;
            server.voiceOutputTurn = promise;
            server.voiceCompoundInput = input.promise;
            setTimeout(() => {
              if (!pending.claimed) pending.finish(null);
              pending.setInput(null);
            }, 6000).unref();
          }
          recognition = recognizeHome(frames ?? []);
          frames = undefined;
        }
      });
      forward(browser, upstream);
      const context = {};
      let localReply = false;
      let queue = Promise.resolve();
      let queuedBytes = 0;
      // All spoken replies use the same local voice. Only relay upstream text.
      upstream.on('message', (data, binary) => {
        if (binary) return;
        queuedBytes += data.length;
        if (queuedBytes > 2 * 1024 * 1024) {
          browser.close(1011, 'Voice queue full');
          return;
        }
        queue = queue.then(async () => {
          queuedBytes -= data.length;
          if (browser.readyState !== WebSocket.OPEN) return;
          const event = JSON.parse(data.toString());
          if (event?.type === 'stt') {
            const pending = turn;
            if (pending?.claimed) return;
            const scene = sceneFromSpeech(event.text);
            const compound = isCompoundOutput(event.text);
            const plan = compound ? localCompound(event.text) : null;
            pending?.setInput(compound ? {message: event.text} : null);
            if (pending && !pending.claimed && Date.now() < pending.expires &&
                typeof event.text === 'string' && event.text.length <= 1200 &&
                (plan || scene || groupedOutputRequest(event.text))) {
              pending.claimed = true;
              browser.send(JSON.stringify(event));
              if (upstream.readyState === WebSocket.OPEN) {
                upstream.send(JSON.stringify({ type: 'abort', session_id: event.session_id }));
              }
              const reply = await withCommandSource('xiaozhi-voice',
                () => plan ? applyCompound(plan, server.homeBridge?.()) : scene ? server.runScene(scene) :
                  handleHomeMessage(event.text, server.homeBridge?.(), { historyReader, context }))
                .catch(() => 'Chưa xác nhận được kết quả điều khiển. Hãy kiểm tra trạng thái thiết bị.');
              pending.finish(reply);
              localReply = Boolean(reply);
              if (reply && browser.readyState === WebSocket.OPEN) {
                browser.send(JSON.stringify({ type: 'tts', state: 'sentence_start', text: conversationalReply(reply), local: true }));
                browser.send(JSON.stringify({ type: 'tts', state: 'stop', local: true }));
              }
              return;
            }
            if (pending && !pending.claimed) {
              pending.expires = 0;
              pending.finish(null);
            }
            const text = resolveVoiceQuestion(event.text, await recognition);
            if (browser.readyState !== WebSocket.OPEN) return;
            browser.send(JSON.stringify({ ...event, text }));
            const reply = scene || compound ? null : await readVoiceQuestion(text, server.homeBridge?.(), historyReader, context);
            localReply = Boolean(reply);
            if (reply && browser.readyState === WebSocket.OPEN) {
              browser.send(JSON.stringify({ type: 'tts', state: 'sentence_start', text: conversationalReply(reply), local: true }));
              browser.send(JSON.stringify({ type: 'tts', state: 'stop', local: true }));
              if (upstream.readyState === WebSocket.OPEN) {
                upstream.send(JSON.stringify({ type: 'abort', session_id: event.session_id }));
              }
            }
            return;
          }
          // Suppress the superseded cloud audio until the next transcript.
          if (localReply && event?.type === 'tts') return;
          if (browser.bufferedAmount < 262144) browser.send(data, { binary });
        }).catch(() => browser.close(1011, 'Voice response failed'));
      });
    });
  });
}
