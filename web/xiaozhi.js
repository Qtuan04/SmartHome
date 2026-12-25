import { createVoiceActivity } from './voice-activity.mjs';

const status = document.querySelector('#status');
const mic = document.querySelector('#mic');
const voice = document.querySelector('#voice');
const voiceOrb = document.querySelector('#voice-orb');
const messages = document.querySelector('#messages');
const textForm = document.querySelector('#text-form');
const textInput = document.querySelector('#text-input');
const textSend = document.querySelector('#text-send');
let conversation = crypto.randomUUID();
const prefix = 'xiaozhi-chat-v1:' + location.hash + ':';
const archive = document.querySelector('#archive');
const wide = matchMedia('(min-width:850px)');
const search = document.querySelector('#search');
const threads = document.querySelector('#threads');
const chats = new Map();
const storageNote = document.querySelector('#storage-note');
const changes = new Map();
const historyPrefix = 'xiaozhi-sync-v1:' + location.hash + ':';
let syncEnabled = false;
let syncing = false;
let retryHistory;
let initialHistory = true;
let interacted = false;

const nativeHost = window.IotHomeAssistant;
function sendToHost(message) {
  if (nativeHost) nativeHost.postMessage(message);
  else parent.postMessage(message, location.origin);
}

function syncHistory() {
  if (!syncEnabled || syncing) return;
  clearTimeout(retryHistory);
  syncing = true;
  sendToHost('xiaozhi-history:' + JSON.stringify([...changes.values()]));
}

function saveThread(thread, rows) {
  interacted = true;
  const modified = Math.max(Date.now(), (changes.get(thread)?.modified ?? 0) + 1);
  changes.set(thread, { thread, rows, modified });
  try {
    if (rows === null) localStorage.removeItem(prefix + thread);
    else localStorage.setItem(prefix + thread, JSON.stringify(rows));
    localStorage.setItem(historyPrefix + thread, String(modified));
  } catch { storageError(); }
  syncHistory();
}

function receiveHistory(result) {
  syncing = false;
  if (!result?.threads) {
    storageNote.hidden = false;
    storageNote.textContent = 'Chưa đồng bộ lịch sử với máy chủ. Đang thử lại…';
    retryHistory = setTimeout(syncHistory, 30000);
    return;
  }
  if (storageNote.textContent.startsWith('Chưa đồng bộ lịch sử')) storageNote.hidden = true;
  if (initialHistory && Object.keys(result.threads).length && storageNote.hidden) {
    const confirmation = 'Đã đồng bộ lịch sử với máy chủ Smart Home.';
    storageNote.textContent = confirmation;
    storageNote.style.color = '#24644e';
    storageNote.hidden = false;
    setTimeout(() => {
      if (storageNote.textContent === confirmation) storageNote.hidden = true;
      storageNote.style.removeProperty('color');
    }, 5000);
  }
  for (const [id, { rows, modified }] of Object.entries(result.threads)) {
    const pending = changes.get(id);
    if (rows && pending && pending.modified > modified) continue;
    changes.delete(id);
    if (rows) chats.set(id, rows);
    else chats.delete(id);
    try {
      if (rows) localStorage.setItem(prefix + id, JSON.stringify(rows));
      else localStorage.removeItem(prefix + id);
      localStorage.removeItem(historyPrefix + id);
    } catch { storageError(); }
  }
  if (initialHistory && !interacted && !waiting && !voiceMode && !dictation && !textInput.value) {
    switchChat(sortedChats()[0]?.[0] ?? crypto.randomUUID());
  } else showThreads();
  initialHistory = false;
  if (changes.size) syncHistory();
}

function storageError() {
  storageNote.hidden = false;
  storageNote.textContent = 'Không thể đọc hoặc lưu đầy đủ lịch sử trên trình duyệt này.';
}

function loadChats() {
  try {
    for (const key of Object.keys(localStorage)) {
      if (!key.startsWith(prefix)) continue;
      try {
        const rows = JSON.parse(localStorage.getItem(key));
        if (Array.isArray(rows) && rows.length && rows.every(row =>
          typeof row?.text === 'string' && Number.isFinite(row.at))) {
          chats.set(key.slice(prefix.length), rows);
        }
      } catch { storageError(); }
    }
  } catch { storageError(); }
}

function sortedChats() {
  return [...chats].sort((a,b) => b[1].at(-1).at - a[1].at(-1).at);
}

function switchChat(id) {
  cleanup();
  if (!wide.matches) archive.close();
  conversation = id;
  messages.replaceChildren();
  status.textContent = '';
  textInput.value = '';
  updateComposerAction();
  for (const row of chats.get(id) || []) renderMessage(row);
  messages.scrollTop = messages.scrollHeight;
  showThreads();
}

function showThreads() {
  threads.replaceChildren();
  const query = search.value.trim().toLowerCase();
  let group;
  const ordered = sortedChats().sort((a,b) => Number(!!b[1][0].pinned) - Number(!!a[1][0].pinned));
  for (const [id, rows] of ordered) {
    if (!rows.some(row => row.text.toLowerCase().includes(query))) continue;
    const pinned = !!rows[0].pinned;
    if (group !== pinned) {
      group = pinned;
      const heading = document.createElement('h3');
      heading.textContent = pinned ? 'Đã ghim' : 'Gần đây';
      threads.append(heading);
    }
    const row = document.createElement('div');
    row.className = 'thread';
    const open = document.createElement('button');
    open.textContent = (rows.find(item => item.user) || rows[0]).text;
    open.setAttribute('aria-current', String(id === conversation));
    open.title = open.textContent + ' · ' + new Date(rows.at(-1).at).toLocaleString('vi-VN');
    open.onclick = () => {
      if (!canSwitch()) return;
      interacted = true;
      switchChat(id);
    };
    const pin = document.createElement('button');
    pin.textContent = pinned ? '★' : '☆';
    pin.title = pinned ? 'Bỏ ghim' : 'Ghim';
    pin.setAttribute('aria-label', pin.title);
    pin.onclick = () => {
      rows[0].pinned = !pinned;
      saveThread(id, rows);
      showThreads();
    };
    const remove = document.createElement('button');
    remove.textContent = '×';
    remove.title = 'Xóa cuộc trò chuyện';
    remove.setAttribute('aria-label', remove.title);
    remove.onclick = () => {
      if (!canSwitch()) return;
      if (!confirm('Xóa cuộc trò chuyện này khỏi trình duyệt?')) return;
      saveThread(id, null);
      chats.delete(id);
      if (conversation === id) switchChat(crypto.randomUUID());
      showThreads();
    };
    row.append(open, pin, remove);
    threads.append(row);
  }
  if (!threads.childElementCount) threads.textContent = query ? 'Không tìm thấy tin nhắn.' : 'Chưa có cuộc trò chuyện.';
}

function canSwitch() {
  if (!waiting && !voiceMode && !dictation && !textSend.disabled) return true;
  status.textContent = 'Hãy kết thúc lượt trò chuyện hiện tại trước khi chuyển.';
  return false;
}

document.querySelector('#history').onclick = () => {
  if (!canSwitch()) return;
  search.value = '';
  showThreads();
  if (wide.matches) archive.show();
  else archive.showModal();
};
document.querySelector('#quick-new').onclick = document.querySelector('#new-chat').onclick = () => {
  interacted = true;
  search.value = '';
  if (canSwitch()) switchChat(crypto.randomUUID());
};
document.querySelector('#close-history').onclick = () => archive.close();
search.oninput = showThreads;
wide.onchange = () => {
  archive.close();
  if (wide.matches) archive.show();
};
let profile;
try {
  const key = 'xiaozhi-profile' + location.hash;
  const saved = localStorage.getItem(key) || crypto.randomUUID();
  localStorage.setItem(key, saved);
  profile = saved;
} catch {
  // Embedded browsers can disable persistent storage.
}
let socket, audio, stream, encoder, processor, captureSource, sessionId;
let recording = false, waiting = false;
let voiceMode = false, captureStarted = false, replyFinished = false, voiceRequest;
let connectTimer, replyTimer, resumeTimer, reconnectTimer;
const backend = new URL(new URLSearchParams(location.search).get('backend') || 'http://127.0.0.1:8787');
let pendingTextAudio, turnIsText = false;
let dictation;
let pendingSentence = '';
let receivedReply = false;
let voiceRecoveries = 0;
let nextListenStatus = '';
const interrupt = document.querySelector('#interrupt');
const localVoice = document.querySelector('#local-voice');
const Recognition = globalThis.SpeechRecognition || globalThis.webkitSpeechRecognition;
if (localVoice && !Recognition) localVoice.checked = localVoice.disabled = false;
let listener;
let browserVoice = false;
let speechGeneration = 0;
const playing = new Set();

function silence() {
  speechGeneration++;
  speechQueue?.request.abort();
  speechQueue = undefined;
  for (const source of playing) source.stop();
  playing.clear();
  interrupt.hidden = true;
}

function updateComposerAction() {
  const showSend = !voiceMode && Boolean(textInput.value.trim());
  textSend.hidden = !showSend;
  voice.hidden = showSend;
  voiceOrb.hidden = !voiceMode || browserVoice;
  if (localVoice) localVoice.disabled = !Recognition || voiceMode;
  voiceOrb.disabled = !captureStarted;
}

function transcript(text, user, assistant = 'Trợ lý AI', sources = []) {
  if (typeof text !== 'string' || !text.trim()) return;
  const row = { text, user, assistant, sources, at: Date.now() };
  const rows = chats.get(conversation) || [];
  rows.push(row);
  chats.set(conversation, rows);
  saveThread(conversation, rows);
  renderMessage(row);
  showThreads();
  messages.scrollTop = messages.scrollHeight;
}

function renderMessage({text, user, assistant, sources, at}) {
  const item = document.createElement('li');
  item.className = user ? 'user' : '';
  item.textContent = `${user ? 'Bạn' : assistant}: ${text}`;
  if (Array.isArray(sources) && sources.length) {
    const references = document.createElement('ul');
    references.className = 'sources';
    for (const source of sources) {
      const row = document.createElement('li');
      const link = document.createElement('a');
      if (!source || !URL.canParse(source.url)) continue;
      const url = new URL(source.url);
      if (!['https:', 'http:'].includes(url.protocol)) continue;
      link.href = url.href;
      link.textContent = source.title;
      link.target = '_blank';
      if (nativeHost) link.addEventListener('click', event => {
        event.preventDefault();
        sendToHost('xiaozhi-link:' + url.href);
      });
      link.rel = 'noopener noreferrer';
      row.append(link);
      if (source.summary) {
        const summary = document.createElement('p');
        summary.textContent = source.summary;
        row.append(summary);
      }
      references.append(row);
    }
    item.append(references);
  }
  const time = document.createElement('time');
  time.textContent = new Date(at).toLocaleString('vi-VN', {dateStyle:'short', timeStyle:'short'});
  item.append(time);
  messages.append(item);
}

function setMicLabel(active) {
  const label = active ? 'Kết thúc trò chuyện' : 'Nói chuyện với Trợ lý AI';
  voice.title = label;
  voice.setAttribute('aria-label', label);
  voice.setAttribute('aria-pressed', String(active));
}

function cleanup(message) {
  voiceRequest = undefined;
  browserVoice = false;
  const previousListener = listener;
  listener = undefined;
  previousListener?.abort();
  clearTimeout(connectTimer);
  clearTimeout(replyTimer);
  clearTimeout(resumeTimer);
  clearTimeout(reconnectTimer);
  reconnectTimer = undefined;
  recording = waiting = voiceMode = captureStarted = replyFinished = false;
  pendingSentence = '';
  receivedReply = false;
  voiceRecoveries = 0;
  nextListenStatus = '';
  silence();
  pendingTextAudio = undefined;
  turnIsText = false;
  stopCapture();
  stream?.getTracks().forEach(track => track.stop());
  if (encoder && encoder.state !== 'closed') encoder.close();
  if (audio && audio.state !== 'closed') void audio.close();
  const previous = socket;
  socket = audio = stream = encoder = processor = sessionId = undefined;
  previous?.close();
  mic.disabled = false;
  voice.disabled = false;
  textSend.disabled = false;
  setMicLabel(false);
  updateComposerAction();
  if (message) status.textContent = message;
}

function recoverVoice(message) {
  if (!voiceMode || (!stream && !browserVoice) || voiceRecoveries >= 2) {
    cleanup(message);
    return;
  }
  voiceRecoveries++;
  clearTimeout(connectTimer);
  clearTimeout(replyTimer);
  clearTimeout(resumeTimer);
  clearTimeout(reconnectTimer);
  stopCapture();
  silence();
  if (encoder && encoder.state !== 'closed') encoder.close();
  const previous = socket;
  socket = sessionId = encoder = pendingTextAudio = undefined;
  previous?.close();
  waiting = replyFinished = turnIsText = receivedReply = false;
  pendingSentence = '';
  nextListenStatus = message + ' Mình đang nghe lại.';
  status.textContent = message + ' Đang kết nối lại…';
  voice.disabled = false;
  updateComposerAction();
  reconnectTimer = setTimeout(() => {
    reconnectTimer = undefined;
    if (!voiceMode) return;
    if (browserVoice) listenVietnamese();
    else connect(true);
  }, 700);
}

function send(type, fields = {}) {
  if (socket?.readyState === WebSocket.OPEN) socket.send(JSON.stringify({ type, session_id: sessionId, ...fields }));
}

let speechQueue;

function enqueueSpeech(text, sources = [], caption = true) {
  if (!text.trim()) return;
  const queue = speechQueue ??= {
    request: new AbortController(), ready: Promise.resolve(), end: 0,
  };
  const context = audio ??= new AudioContext();
  const parts = text.trim().match(/.{1,180}?(?:[.!?](?=\s|$)|$)|.{1,180}(?:\s|$)|.{1,180}/gu) || [];
  for (const part of parts) {
    if (!part.trim()) continue;
    queue.ready = queue.ready.then(async () => {
      if (queue.request.signal.aborted) return;
      await context.resume();
      const buffer = await load(part.trim());
      if (queue.request.signal.aborted) return;
      const source = context.createBufferSource();
      source.buffer = buffer;
      source.connect(context.destination);
      playing.add(source);
      queue.finished = new Promise(resolve => {
        source.onended = () => {
          playing.delete(source);
          resolve();
        };
      });
      const start = Math.max(context.currentTime + 0.04, queue.end);
      source.start(start);
      queue.end = start + buffer.duration;
      if (caption) {
        setTimeout(() => {
          if (queue.request.signal.aborted) return;
          status.textContent = 'Trợ lý AI đang nói…';
          if (!queue.row) {
            transcript(part.trim(), false, 'Trợ lý AI', sources);
            queue.row = chats.get(conversation).at(-1);
            queue.item = messages.lastElementChild;
          } else {
            queue.row.text += ' ' + part.trim();
            queue.item.firstChild.textContent = 'Trợ lý AI: ' + queue.row.text;
            messages.scrollTop = messages.scrollHeight;
            saveThread(conversation, chats.get(conversation));
          }
        }, (start - context.currentTime) * 1000);
      }
    }).catch(() => {
      if (!queue.request.signal.aborted) recoverVoice('Chưa phát được giọng trả lời.');
    });
  }
  async function load(part) {
    const response = await fetch(new URL('/xiaozhi/speech', backend), {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ text: part }),
      signal: AbortSignal.any([queue.request.signal, AbortSignal.timeout(45000)]),
    });
    if (!response.ok) throw Error();
    return context.decodeAudioData(await response.arrayBuffer());
  }
}

async function finishSpeech() {
  const queue = speechQueue;
  if (!queue) return;
  await queue.ready;
  await queue.finished;
  if (queue === speechQueue) speechQueue = undefined;
}

function makeEncoder() {
  const codec = new AudioEncoder({
    output(chunk) {
      const packet = new Uint8Array(chunk.byteLength);
      chunk.copyTo(packet);
      if (socket?.readyState === WebSocket.OPEN && socket.bufferedAmount < 262144) socket.send(packet);
    },
    error: () => cleanup('Không mã hóa được âm thanh gửi Trợ lý AI.'),
  });
  codec.configure({ codec: 'opus', sampleRate: 16000, numberOfChannels: 1, bitrate: 24000, opus: { frameDuration: 60000 } });
  return codec;
}

function encodeFrame(codec, samples, timestamp) {
  const frame = new AudioData({
    format: 'f32', sampleRate: 16000, numberOfFrames: samples.length,
    numberOfChannels: 1, timestamp, data: samples,
  });
  try { codec.encode(frame); } finally { frame.close(); }
}

function waitForReply() {
  receivedReply = false;
  send('listen', { state: 'stop' });
  status.textContent = turnIsText ? 'Đang chờ Trợ lý AI trả lời…' : 'Đang nhận dạng lời nói…';
  replyTimer = setTimeout(() => recoverVoice('Trợ lý AI chưa trả lời.'), 45000);
}

async function sendTextAudio(buffer) {
  try {
    const source = buffer.getChannelData(0);
    const codec = encoder = makeEncoder();
    send('listen', { state: 'start', mode: 'manual' });
    const block = new Float32Array(960);
    const startedAt = performance.now();
    for (let offset = 0; offset < source.length; offset += block.length) {
      const sendAt = startedAt + offset / 16;
      await new Promise(resolve => setTimeout(resolve, Math.max(0, sendAt - performance.now())));
      if (encoder !== codec || socket?.readyState !== WebSocket.OPEN) return;
      block.fill(0);
      block.set(source.subarray(offset, offset + block.length));
      encodeFrame(codec, block, offset * 62.5);
    }
    await codec.flush();
    if (encoder !== codec) return;
    codec.close();
    encoder = undefined;
    waitForReply();
  } catch {
    cleanup('Không gửi được tin nhắn cho Trợ lý AI.');
  }
}

function stopCapture() {
  recording = captureStarted = false;
  captureSource?.disconnect();
  captureSource = undefined;
  processor?.disconnect();
  processor = undefined;
  stream?.getAudioTracks().forEach(track => { track.enabled = false; });
}

async function finishCapture() {
  if (!captureStarted || !encoder) return;
  const codec = encoder;
  stopCapture();
  updateComposerAction();
  waiting = true;
  try {
    await codec.flush();
    if (encoder !== codec) return;
    codec.close();
    encoder = undefined;
    waitForReply();
  } catch {
    if (encoder === codec) recoverVoice('Không gửi được âm thanh.');
  }
}

voiceOrb.addEventListener('click', () => { void finishCapture(); });

function startCapture() {
  const detectVoice = createVoiceActivity();
  const preRoll = [];
  const samples = new Float32Array(960);
  let filled = 0, timestamp = 0;
  const enqueue = frame => {
    if (encoder.encodeQueueSize < 8) encodeFrame(encoder, frame, timestamp);
    timestamp += 60000;
  };
  waiting = captureStarted = replyFinished = false;
  processor = audio.createScriptProcessor(1024, 1, 1);
  processor.onaudioprocess = event => {
    if (!recording) return;
    for (const sample of event.inputBuffer.getChannelData(0)) {
      samples[filled++] = sample;
      if (filled !== samples.length) continue;
      filled = 0;
      const activity = detectVoice(samples);
      if (!captureStarted) {
        preRoll.push(samples.slice());
        if (preRoll.length > 8) preRoll.shift();
        if (activity !== 'start') continue;
        encoder = makeEncoder();
        send('listen', { state: 'start', mode: 'manual' });
        captureStarted = true;
        updateComposerAction();
        for (const frame of preRoll) enqueue(frame);
        preRoll.length = 0;
        continue;
      }
      enqueue(samples);
      if (activity === 'end') {
        void finishCapture();
        break;
      }
    }
  };
  captureSource = audio.createMediaStreamSource(stream);
  captureSource.connect(processor);
  processor.connect(audio.destination);
  stream.getAudioTracks().forEach(track => { track.enabled = true; });
  recording = true;
  voice.disabled = false;
  setMicLabel(true);
  updateComposerAction();
  status.textContent = nextListenStatus || 'Đang nghe… Bạn cứ nói tự nhiên.';
  nextListenStatus = '';
}

async function listenAfterReply() {
  const generation = speechGeneration;
  interrupt.hidden = false;
  const activeStream = stream;
  await finishSpeech();
  if (!voiceMode || stream !== activeStream || generation !== speechGeneration) return;
  resumeTimer = setTimeout(() => {
    interrupt.hidden = true;
    if (!voiceMode || stream !== activeStream) return;
    if (browserVoice) return listenVietnamese();
    if (sessionId && socket?.readyState === WebSocket.OPEN) startCapture();
    else connect();
  }, 200);
}

function receive(data) {
  if (data instanceof ArrayBuffer) return;
  const event = JSON.parse(data);
  if (event.type === 'relay_ready') {
    send('hello', {
      version: 1, transport: 'websocket',
      audio_params: { format: 'opus', sample_rate: 16000, channels: 1, frame_duration: 60 },
    });
  } else if (event.type === 'hello' && !sessionId && event.session_id) {
    clearTimeout(connectTimer);
    sessionId = event.session_id;
    if (pendingTextAudio) {
      const buffer = pendingTextAudio;
      pendingTextAudio = undefined;
      void sendTextAudio(buffer);
    } else {
      startCapture();
    }
  } else if (event.type === 'stt') {
    if (!turnIsText) {
      transcript(event.text, true);
      status.textContent = 'Đã nhận lời nói. Đang chuẩn bị câu trả lời…';
    }
  } else if (event.type === 'tts' && event.state === 'sentence_start') {
    if (typeof event.text !== 'string' || !event.text.trim() || /^\s*%\s*\w+/.test(event.text)) return;
    if (voiceMode) interrupt.hidden = false;
    receivedReply = true;
    clearTimeout(replyTimer);
    replyTimer = setTimeout(() => recoverVoice('Phản hồi thoại bị gián đoạn.'), 45000);
    status.textContent = 'Trợ lý AI đang trả lời…';
    if (!voiceMode) transcript(event.text, false);
    else {
      pendingSentence = (pendingSentence + ' ' + event.text).trim().replace(/(\d)\. (\d)/g, '$1,$2');
      if (event.local || (/[.!?…]$/.test(pendingSentence) && !/\d\.$/.test(pendingSentence))) {
        enqueueSpeech(pendingSentence);
        pendingSentence = '';
      }
    }
  } else if (event.type === 'tts' && event.state === 'stop') {
    clearTimeout(replyTimer);
    if (voiceMode) {
      if (!receivedReply && waiting) {
        recoverVoice('Chưa nhận được câu trả lời.');
        return;
      }
      if (!receivedReply) return;
      receivedReply = false;
      voiceRecoveries = 0;
      turnIsText = false;
      replyFinished = true;
      enqueueSpeech(pendingSentence);
      pendingSentence = '';
      void listenAfterReply();
      return;
    }
    waiting = false;
    turnIsText = false;
    mic.disabled = false;
    voice.disabled = false;
    textSend.disabled = false;
    setMicLabel(false);
    status.textContent = 'Bấm nút sóng âm để nói tiếp.';
    pendingSentence = '';
    updateComposerAction();
  } else if (event.type === 'alert') {
    status.textContent = event.message || 'Trợ lý AI báo lỗi.';
  }
}

async function prepareAudio() {
  if (!globalThis.AudioEncoder) throw Error();
  if (!audio) {
    audio = new AudioContext({ sampleRate: 16000 });
  }
  await audio.resume();
}

function connect(retry = false) {
  const endpoint = new URL('/xiaozhi/voice', backend);
  endpoint.protocol = endpoint.protocol === 'https:' ? 'wss:' : 'ws:';
  const connection = socket = new WebSocket(endpoint);
  connection.binaryType = 'arraybuffer';
  connection.onmessage = ({ data }) => {
    if (socket !== connection) return;
    try { receive(data); } catch { recoverVoice('Không xử lý được phản hồi Trợ lý AI.'); }
  };
  connection.onclose = ({ code, reason }) => {
    if (socket !== connection) return;
    clearTimeout(connectTimer);
    if (!sessionId && code === 1006 && !retry) {
      socket = undefined;
      status.textContent = 'Đang thử kết nối lại Trợ lý AI…';
      reconnectTimer = setTimeout(() => {
        reconnectTimer = undefined;
        connect(true);
      }, 1200);
      return;
    }
    if (!sessionId && code === 1006) {
      recoverVoice('Không kết nối được dịch vụ Trợ lý AI trên máy này.');
      return;
    }
    if (code === 1013) {
      cleanup('Trợ lý AI đang có phiên thoại khác. Kết thúc phiên đó rồi thử lại.');
      return;
    }
    if (code === 1011 && reason === 'Xiaozhi client configuration unavailable') {
      cleanup('Backend Smart Home chưa đọc được cấu hình Trợ lý AI.');
      return;
    }
    if (code === 1011) {
      recoverVoice('Backend Smart Home mất kết nối với máy chủ thoại.');
      return;
    }
    if (voiceMode && sessionId && (!waiting || replyFinished) && !captureStarted && (code === 1000 || code === 1005)) {
      socket = sessionId = undefined;
      if (recording) {
        stopCapture();
        connect();
      }
      return;
    }
    if (sessionId && !waiting && !recording && (code === 1000 || code === 1005)) {
      socket = sessionId = undefined;
      return;
    }
    recoverVoice('Kết nối thoại bị gián đoạn.');
  };
  status.textContent = 'Đang kết nối Trợ lý AI…';
  connectTimer = setTimeout(() => recoverVoice('Kết nối Trợ lý AI quá hạn.'), 15000);
}

interrupt.onclick = () => {
  if (!voiceMode) return;
  const useBrowser = browserVoice;
  cleanup();
  if (localVoice) localVoice.checked = useBrowser;
  voice.click();
};

function listenVietnamese() {
  const request = voiceRequest;
  if (!browserVoice || !request || listener) return;
  waiting = false;
  interrupt.hidden = true;
  const recognition = listener = new Recognition();
  recognition.lang = 'vi-VN';
  recognition.interimResults = false;
  recognition.continuous = false;
  let words = '';
  let failure;
  recognition.onstart = () => {
    if (listener === recognition) {
      status.textContent = nextListenStatus || 'Đang nghe tiếng Việt…';
      nextListenStatus = '';
    }
  };
  recognition.onresult = event => {
    words = Array.from(event.results, result => result[0].transcript.trim()).join(' ');
  };
  recognition.onerror = event => { failure = event.error; };
  recognition.onend = async () => {
    if (listener !== recognition || voiceRequest !== request) return;
    listener = undefined;
    if (failure && failure !== 'no-speech') {
      if (['network','language-not-supported','service-not-allowed'].includes(failure)) {
        cleanup();
        localVoice.checked = false;
        voice.click();
      } else cleanup(dictationErrors[failure] || 'Không mở được nhận dạng giọng nói.');
      return;
    }
    if (!words) {
      resumeTimer = setTimeout(listenVietnamese, 400);
      return;
    }
    waiting = true;
    transcript(words, true);
    status.textContent = 'Đang xử lý lời nói…';
    try {
      const response = await requestReply(words, true);
      if (request !== voiceRequest) return;
      if (response.headers.get('content-type')?.startsWith('application/json')) {
        const { reply, sources } = await response.json();
        if (request !== voiceRequest) return;
        interrupt.hidden = false;
        status.textContent = 'Trợ lý AI đang trả lời…';
        enqueueSpeech(reply, sources);
        await finishSpeech();
        if (request === voiceRequest && !reconnectTimer) {
          voiceRecoveries = 0;
          listenVietnamese();
        }
      } else {
        await prepareAudio();
        if (request !== voiceRequest) return;
        const buffer = await audio.decodeAudioData(await response.arrayBuffer());
        if (request !== voiceRequest) return;
        turnIsText = true;
        if (sessionId && socket?.readyState === WebSocket.OPEN) await sendTextAudio(buffer);
        else {
          pendingTextAudio = buffer;
          connect();
        }
      }
    } catch {
      if (request === voiceRequest) recoverVoice('Chưa nhận được kết quả.');
    }
  };
  try { recognition.start(); }
  catch { cleanup('Không khởi động được nhận dạng tiếng Việt.'); }
}

voice.addEventListener('click', async () => {
  if (voiceMode) {
    cleanup('Đã kết thúc trò chuyện.');
    return;
  }
  if (waiting) return;
  voiceMode = true;
  setMicLabel(true);
  updateComposerAction();
  mic.disabled = true;
  textSend.disabled = true;
  const request = {};
  voiceRequest = request;
  if (Recognition && localVoice?.checked) {
    browserVoice = true;
    updateComposerAction();
    listenVietnamese();
    return;
  }
  try {
    if (!navigator.mediaDevices) throw Error();
    status.textContent = 'Đang mở micro…';
    await prepareAudio();
    const input = await navigator.mediaDevices.getUserMedia({
      audio: { channelCount: 1, echoCancellation: true, noiseSuppression: true, autoGainControl: true },
    });
    if (!voiceMode || voiceRequest !== request) {
      input.getTracks().forEach(track => track.stop());
      return;
    }
    stream = input;
    stream.getAudioTracks().forEach(track => { track.enabled = false; });
    if (sessionId && socket?.readyState === WebSocket.OPEN) startCapture();
    else connect();
  } catch {
    if (voiceMode && voiceRequest === request) cleanup(nativeHost
      ? 'Không mở được micro. Hãy cấp quyền micro cho Smart Home và cập nhật Android System WebView.'
      : 'Không mở được micro. Hãy dùng Chrome hoặc Edge trên localhost và cấp quyền micro.');
  }
});

const dictationErrors = {
  'not-allowed': 'Hãy cho phép dùng micro trong cài đặt trang, rồi thử lại.',
  'service-not-allowed': 'Trình duyệt đã chặn dịch vụ chép lời. Hãy mở Smart Home bằng Chrome.',
  'audio-capture': 'Không tìm thấy micro. Hãy kiểm tra micro đã được chọn trong Chrome hoặc Windows.',
  'no-speech': 'Chưa nghe thấy tiếng nói. Bấm mic, chờ báo đang nghe rồi nói gần micro.',
  network: 'Dịch vụ chép lời của trình duyệt không phản hồi. Hãy thử lại trong Chrome có kết nối Internet.',
  'language-not-supported': 'Trình duyệt chưa hỗ trợ chép lời tiếng Việt ở chế độ này.',
};

mic.addEventListener('click', async () => {
  if (nativeHost) {
    mic.disabled = voice.disabled = textSend.disabled = true;
    status.textContent = 'Đang mở nhận dạng tiếng Việt…';
    sendToHost('xiaozhi-dictate');
    return;
  }
  if (dictation) {
    dictation.stop();
    return;
  }
  const Recognition = globalThis.SpeechRecognition || globalThis.webkitSpeechRecognition;
  if (!Recognition) {
    status.textContent = 'Trình duyệt chưa hỗ trợ nhập bằng giọng nói. Hãy thử Chrome.';
    return;
  }
  const recognition = dictation = new Recognition();
  const prefix = textInput.value.trimEnd();
  recognition.lang = 'vi-VN';
  recognition.interimResults = true;
  recognition.continuous = false;
  let received = false;
  recognition.onstart = () => {
    status.textContent = 'Đang nghe tiếng Việt…';
  };
  recognition.onresult = event => {
    const words = Array.from(event.results, result => result[0].transcript.trim()).join(' ');
    if (!words) return;
    received = true;
    textInput.value = [prefix, words].filter(Boolean).join(' ').slice(0, textInput.maxLength);
    updateComposerAction();
  };
  recognition.onerror = event => {
    if (event.error === 'aborted') return;
    status.textContent = dictationErrors[event.error] || 'Dịch vụ chép lời gặp lỗi. Hãy thử lại.';
  };
  recognition.onend = () => {
    if (dictation !== recognition) return;
    dictation = undefined;
    mic.setAttribute('aria-pressed', 'false');
    mic.title = 'Đọc để nhập tiếng Việt';
    mic.setAttribute('aria-label', mic.title);
    voice.disabled = textSend.disabled = false;
    if (status.textContent === 'Đang nghe tiếng Việt…' || status.textContent === 'Đang mở micro…') {
      status.textContent = received
        ? 'Bạn có thể sửa câu trong ô nhập trước khi gửi.'
        : dictationErrors['no-speech'];
    }
  };
  try {
    mic.disabled = voice.disabled = textSend.disabled = true;
    status.textContent = 'Đang mở micro…';
    if ('processLocally' in recognition && typeof Recognition.available === 'function') {
      const options = { langs: [recognition.lang], processLocally: true };
      const availability = await Recognition.available(options).catch(() => 'unavailable');
      if (dictation !== recognition) return;
      recognition.processLocally = availability === 'available';
    }
    mic.setAttribute('aria-pressed', 'true');
    mic.title = 'Dừng chép lời';
    mic.setAttribute('aria-label', mic.title);
    recognition.start();
  } catch {
    status.textContent = 'Không khởi động được nhập bằng giọng nói.';
    recognition.onend();
  } finally {
    mic.disabled = false;
  }
});

const announce = document.querySelector('#announce');
const alertMessage = document.querySelector('#alert-message');
const announced = new Map();
let alertTimer;
async function checkAlerts() {
  if (!announce.checked) return;
  try {
    const response = await fetch(new URL('/xiaozhi/alerts', backend), {signal: AbortSignal.timeout(4000)});
    if (!response.ok) throw Error();
    const data = await response.json();
    if (!announce.checked) return;
    const alerts = [];
    for (const [key, label] of [['fire','Cảm biến đang báo lửa.'], ['gas','Cảm biến đang báo khí gas.']]) {
      if (data[key] === 'NORMAL') announced.delete(key);
      if (data[key] === 'DETECTED' && !announced.has(key)) {
        announced.set(key, label);
        alerts.push(label);
      }
    }
    if (data.temp_c <= 33 && Number.isFinite(data.temp_c)) announced.delete('heat');
    if (data.temp_c >= 35 && !announced.has('heat')) {
      const heat = 'Nhiệt độ trong nhà đã lên tới ' + data.temp_c + ' độ C.';
      announced.set('heat', heat);
      alerts.push(heat);
    }
    alertMessage.hidden = !announced.size;
    alertMessage.textContent = [...announced.values()].join(' ');
    if (alerts.length) {
      if (voiceMode) cleanup('Đã dừng trò chuyện để đọc cảnh báo.');
      dictation?.abort();
      enqueueSpeech(alerts.join(' '), [], false);
      void finishSpeech();
    }
  } catch {
    alertMessage.hidden = false;
    alertMessage.textContent = 'Chưa kết nối được dịch vụ cảnh báo.';
  } finally {
    if (announce.checked) alertTimer = setTimeout(checkAlerts, 5000);
  }
}
if (announce) announce.onchange = () => {
  clearTimeout(alertTimer);
  announced.clear();
  alertMessage.hidden = true;
  if (announce.checked) void checkAlerts();
};

let restoredMemory;
function receiveHostMessage(raw) {
  let data;
  try { data = JSON.parse(raw); } catch { return; }
  if (nativeHost && data && (Object.hasOwn(data, 'dictation') || data.dictationError)) {
    mic.disabled = voice.disabled = textSend.disabled = false;
    if (typeof data.dictation === 'string' && data.dictation.trim()) {
      textInput.value = [textInput.value.trimEnd(), data.dictation.trim()]
        .filter(Boolean).join(' ').slice(0, textInput.maxLength);
      updateComposerAction();
      status.textContent = 'Bạn có thể sửa câu trong ô nhập trước khi gửi.';
    } else {
      status.textContent = data.dictationError
        ? 'Android chưa có dịch vụ nhận dạng giọng nói. Bạn có thể nhập bằng bàn phím.'
        : '';
    }
  }
  if (data && Object.hasOwn(data, 'history')) receiveHistory(data.history);
  if (data && Object.hasOwn(data, 'memory') && !syncEnabled) {
    syncEnabled = true;
    for (const [thread, rows] of chats) {
      if (!changes.has(thread)) changes.set(thread, { thread, rows, modified: rows.at(-1).at });
    }
    try {
      for (const key of Object.keys(localStorage)) {
        if (!key.startsWith(historyPrefix)) continue;
        const thread = key.slice(historyPrefix.length);
        changes.set(thread, {thread, rows:chats.get(thread) ?? null, modified:Number(localStorage.getItem(key))});
      }
    } catch { storageError(); }
    syncHistory();
  }
  if (data?.memory) restoredMemory = data.memory;
  if (data?.saved === false) {
    storageNote.hidden = false;
    storageNote.textContent = 'Đã lưu trên máy, chưa đồng bộ sở thích với Supabase.';
  }
}
addEventListener('message', event => {
  if (event.origin === location.origin && event.source === parent && typeof event.data === 'string') {
    receiveHostMessage(event.data);
  }
});
if (nativeHost) window.receiveIotHomeAssistantMessage = receiveHostMessage;
if (nativeHost || parent !== window) sendToHost('xiaozhi-ready');

async function requestReply(text, voice) {
  const response = await fetch(new URL('/xiaozhi/text-audio', backend), {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ text, conversation, profile, voice, memory: restoredMemory }), signal: AbortSignal.timeout(35000),
  });
  if (!response.ok) throw Error();
  restoredMemory = undefined;
  if ((nativeHost || parent !== window) && response.headers.get('content-type')?.startsWith('application/json')) {
    const { memory } = await response.clone().json();
    if (memory) sendToHost('xiaozhi-save:' + JSON.stringify(memory));
  }
  return response;
}

textInput.addEventListener('input', updateComposerAction);
textForm.addEventListener('submit', async event => {
  event.preventDefault();
  const text = textInput.value.trim();
  if (!text || textSend.disabled) return;
  transcript(text, true);
  textInput.value = '';
  updateComposerAction();
  textSend.disabled = true;
  mic.disabled = true;
  voice.disabled = true;
  waiting = turnIsText = true;
  status.textContent = 'Đang chuẩn bị tin nhắn cho Trợ lý AI…';
  try {
    await prepareAudio();
    const response = await requestReply(text, false);
    if (response.headers.get('content-type')?.startsWith('application/json')) {
      const { reply, sources } = await response.json();
      transcript(reply, false, 'Trợ lý AI', sources);
      waiting = turnIsText = false;
      mic.disabled = voice.disabled = textSend.disabled = false;
      status.textContent = '';
      return;
    }
    const buffer = await audio.decodeAudioData(await response.arrayBuffer());
    if (sessionId && socket?.readyState === WebSocket.OPEN) await sendTextAudio(buffer);
    else {
      pendingTextAudio = buffer;
      connect();
    }
  } catch {
    cleanup('Không chuyển được tin nhắn cho Trợ lý AI. Hãy thử lại.');
    if (!textInput.value) textInput.value = text;
    updateComposerAction();
  }
});

const timerEventsSince = Date.now();
const notifiedTimers = new Set();
const timerPoll = new AbortController();
let timerPollTimeout;
async function checkTimerEvents() {
  try {
    if (waiting || captureStarted || dictation || speechQueue) return;
    const response = await fetch(new URL('/xiaozhi/timer-events', backend), {
      signal: AbortSignal.any([timerPoll.signal, AbortSignal.timeout(4000)]),
    });
    if (!response.ok || timerPoll.signal.aborted || waiting || captureStarted || dictation || speechQueue) return;
    const {device, events} = await response.json();
    const selectedDevice = location.hash
      ? JSON.parse(decodeURIComponent(location.hash.slice(1)))[1] : null;
    if (selectedDevice && selectedDevice !== device) return;
    const notifications = [];
    for (const event of events) {
      if (event.at < timerEventsSince || notifiedTimers.has(event.id)) continue;
      notifiedTimers.add(event.id);
      notifications.push(event.text);
    }
    if (!notifications.length) return;
    transcript(notifications.join(' '), false);
    if (voiceMode && recording && !captureStarted) {
      stopCapture();
      enqueueSpeech(notifications.join(' '), [], false);
      await listenAfterReply();
    }
  } catch {
    // Recheck after a temporary backend disconnect.
  } finally {
    if (!timerPoll.signal.aborted) timerPollTimeout = setTimeout(checkTimerEvents, 2000);
  }
}

addEventListener('pagehide', () => {
  timerPoll.abort();
  clearTimeout(timerPollTimeout);
  if (announce) announce.checked = false;
  clearTimeout(alertTimer);
  dictation?.abort();
  cleanup();
});
loadChats();
const latest = sortedChats()[0];
if (latest) switchChat(latest[0]);
else showThreads();
if (wide.matches) archive.show();
updateComposerAction();
void checkTimerEvents();
