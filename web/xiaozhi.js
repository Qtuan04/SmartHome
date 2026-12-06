import { createVoiceActivity } from './voice-activity.mjs';

const status = document.querySelector('#status');
const mic = document.querySelector('#mic');
const voice = document.querySelector('#voice');
const voiceOrb = document.querySelector('#voice-orb');
const messages = document.querySelector('#messages');
const textForm = document.querySelector('#text-form');
const textInput = document.querySelector('#text-input');
const textSend = document.querySelector('#text-send');
const conversation = crypto.randomUUID();
let socket, audio, stream, encoder, decoder, processor, captureSource, sessionId;
let recording = false, waiting = false, playbackAt = 0;
let voiceMode = false, captureStarted = false, replyFinished = false, voiceRequest;
let connectTimer, replyTimer, resumeTimer, reconnectTimer;
const backend = new URL(new URLSearchParams(location.search).get('backend') || 'http://127.0.0.1:8787');
let audioFailed = false;
let pendingTextAudio, turnIsText = false;
let dictation;
let spokenReply = [];

function updateComposerAction() {
  const showSend = !voiceMode && Boolean(textInput.value.trim());
  textSend.hidden = !showSend;
  voice.hidden = showSend;
  voiceOrb.hidden = !voiceMode;
  voiceOrb.disabled = !captureStarted;
}

function transcript(text, user, assistant = 'Trợ lí AI', sources = []) {
  if (typeof text !== 'string' || !text.trim()) return;
  const item = document.createElement('li');
  item.className = user ? 'user' : '';
  item.textContent = `${user ? 'Bạn' : assistant}: ${text}`;
  if (sources.length) {
    const references = document.createElement('ul');
    references.className = 'sources';
    for (const source of sources) {
      const row = document.createElement('li');
      const link = document.createElement('a');
      const url = new URL(source.url);
      if (!['https:', 'http:'].includes(url.protocol)) continue;
      link.href = url.href;
      link.textContent = source.title;
      link.target = '_blank';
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
  messages.append(item);
  while (messages.children.length > 60) messages.firstElementChild.remove();
  item.scrollIntoView({ block: 'nearest' });
}

function setMicLabel(active) {
  const label = active ? 'Kết thúc trò chuyện' : 'Nói chuyện với Trợ lí AI';
  voice.title = label;
  voice.setAttribute('aria-label', label);
  voice.setAttribute('aria-pressed', String(active));
}

function cleanup(message) {
  clearTimeout(connectTimer);
  clearTimeout(replyTimer);
  clearTimeout(resumeTimer);
  clearTimeout(reconnectTimer);
  recording = waiting = voiceMode = captureStarted = replyFinished = false;
  spokenReply = [];
  globalThis.speechSynthesis?.cancel();
  pendingTextAudio = undefined;
  turnIsText = false;
  stopCapture();
  stream?.getTracks().forEach(track => track.stop());
  if (encoder && encoder.state !== 'closed') encoder.close();
  if (decoder && decoder.state !== 'closed') decoder.close();
  if (audio && audio.state !== 'closed') void audio.close();
  const previous = socket;
  socket = audio = stream = encoder = decoder = processor = sessionId = undefined;
  previous?.close();
  mic.disabled = false;
  voice.disabled = false;
  textSend.disabled = false;
  setMicLabel(false);
  updateComposerAction();
  if (message) status.textContent = message;
}

function send(type, fields = {}) {
  if (socket?.readyState === WebSocket.OPEN) socket.send(JSON.stringify({ type, session_id: sessionId, ...fields }));
}

function play(frame) {
  try {
    const buffer = audio.createBuffer(frame.numberOfChannels, frame.numberOfFrames, frame.sampleRate);
    for (let channel = 0; channel < frame.numberOfChannels; channel++) {
      frame.copyTo(buffer.getChannelData(channel), { planeIndex: channel, format: 'f32-planar' });
    }
    const source = audio.createBufferSource();
    source.buffer = buffer;
    source.connect(audio.destination);
    playbackAt = Math.max(playbackAt, audio.currentTime + 0.03);
    source.start(playbackAt);
    playbackAt += buffer.duration;
  } finally {
    frame.close();
  }
}

function speakText(text) {
  if (!globalThis.speechSynthesis || !text) return Promise.resolve();
  return new Promise(resolve => {
    const utterance = new SpeechSynthesisUtterance(text);
    utterance.lang = 'vi-VN';
    const timer = setTimeout(() => {
      speechSynthesis.cancel();
      resolve();
    }, 20000);
    utterance.onend = utterance.onerror = () => { clearTimeout(timer); resolve(); };
    speechSynthesis.speak(utterance);
  });
}

function makeEncoder() {
  const codec = new AudioEncoder({
    output(chunk) {
      const packet = new Uint8Array(chunk.byteLength);
      chunk.copyTo(packet);
      if (socket?.readyState === WebSocket.OPEN && socket.bufferedAmount < 262144) socket.send(packet);
    },
    error: () => cleanup('Không mã hóa được âm thanh gửi Trợ lí AI.'),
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
  send('listen', { state: 'stop' });
  status.textContent = turnIsText ? 'Đang chờ Trợ lí AI trả lời…' : 'Đang nhận dạng lời nói…';
  replyTimer = setTimeout(() => cleanup('Trợ lí AI chưa trả lời. Hãy thử lại.'), 45000);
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
    cleanup('Không gửi được tin nhắn cho Trợ lí AI.');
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
    if (encoder === codec) cleanup('Không gửi được âm thanh.');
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
  status.textContent = 'Đang nghe… Bạn cứ nói tự nhiên.';
}

async function listenAfterReply(text) {
  const activeStream = stream;
  if (decoder?.state === 'configured') {
    try { await decoder.flush(); } catch { audioFailed = true; }
  }
  if (!voiceMode || stream !== activeStream) return;
  if (audioFailed) await speakText(text);
  if (!voiceMode || stream !== activeStream) return;
  const remaining = Math.max(0, playbackAt - audio.currentTime) * 1000;
  resumeTimer = setTimeout(() => {
    if (!voiceMode || stream !== activeStream) return;
    if (sessionId && socket?.readyState === WebSocket.OPEN) startCapture();
    else connect();
  }, remaining + 200);
}

function receive(data) {
  if (data instanceof ArrayBuffer) {
    if (!turnIsText && decoder?.state === 'configured') {
      decoder.decode(new EncodedAudioChunk({ type: 'key', timestamp: audioTimestamp, data }));
      audioTimestamp += 60000;
    }
    return;
  }
  const event = JSON.parse(data);
  if (event.type === 'relay_ready') {
    send('hello', {
      version: 1, transport: 'websocket',
      audio_params: { format: 'opus', sample_rate: 16000, channels: 1, frame_duration: 60 },
    });
  } else if (event.type === 'hello' && !sessionId && event.session_id) {
    clearTimeout(connectTimer);
    sessionId = event.session_id;
    if (decoder && decoder.state !== 'closed') decoder.close();
    decoder = new AudioDecoder({ output: play, error: () => { audioFailed = true; } });
    decoder.configure({ codec: 'opus', sampleRate: 48000, numberOfChannels: 1 });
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
    status.textContent = 'Trợ lí AI đang trả lời…';
    transcript(event.text, false);
    if (typeof event.text === 'string') spokenReply.push(event.text);
  } else if (event.type === 'tts' && event.state === 'stop') {
    clearTimeout(replyTimer);
    if (voiceMode && !turnIsText) {
      replyFinished = true;
      const reply = spokenReply.join(' ');
      spokenReply = [];
      status.textContent = 'Trợ lí AI đang trả lời…';
      void listenAfterReply(reply);
      return;
    }
    waiting = false;
    turnIsText = false;
    mic.disabled = false;
    voice.disabled = false;
    textSend.disabled = false;
    setMicLabel(false);
    status.textContent = 'Bấm nút sóng âm để nói tiếp.';
    spokenReply = [];
    updateComposerAction();
  } else if (event.type === 'alert') {
    status.textContent = event.message || 'Trợ lí AI báo lỗi.';
  }
}

let audioTimestamp = 0;
async function prepareAudio() {
  if (!globalThis.AudioEncoder || !globalThis.AudioDecoder) throw Error();
  if (!audio) {
    audio = new AudioContext({ sampleRate: 16000 });
  }
  await audio.resume();
}

function connect(retry = false) {
  playbackAt = audioTimestamp = 0;
  audioFailed = false;
  const endpoint = new URL('/xiaozhi/voice', backend);
  endpoint.protocol = endpoint.protocol === 'https:' ? 'wss:' : 'ws:';
  const connection = socket = new WebSocket(endpoint);
  connection.binaryType = 'arraybuffer';
  connection.onmessage = ({ data }) => {
    if (socket !== connection) return;
    try { receive(data); } catch { cleanup('Không xử lý được phản hồi Trợ lí AI.'); }
  };
  connection.onclose = ({ code, reason }) => {
    if (socket !== connection) return;
    clearTimeout(connectTimer);
    if (!sessionId && code === 1006 && !retry) {
      socket = undefined;
      status.textContent = 'Đang thử kết nối lại Trợ lí AI…';
      reconnectTimer = setTimeout(() => connect(true), 1200);
      return;
    }
    if (!sessionId && code === 1006) {
      cleanup('Không kết nối được dịch vụ Trợ lí AI trên máy này. Kiểm tra backend IotHome rồi thử lại.');
      return;
    }
    if (code === 1013) {
      cleanup('Trợ lí AI đang có phiên thoại khác. Kết thúc phiên đó rồi thử lại.');
      return;
    }
    if (code === 1011 && reason === 'Xiaozhi client configuration unavailable') {
      cleanup('Backend IotHome chưa đọc được cấu hình Trợ lí AI.');
      return;
    }
    if (code === 1011) {
      cleanup('Backend IotHome không kết nối được máy chủ thoại Trợ lí AI.');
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
    cleanup('Không kết nối được Trợ lí AI. Kiểm tra backend và thiết bị đã kích hoạt.');
  };
  status.textContent = 'Đang kết nối Trợ lí AI…';
  connectTimer = setTimeout(() => cleanup('Kết nối Trợ lí AI quá hạn.'), 15000);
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
    if (voiceMode && voiceRequest === request) cleanup('Không mở được micro. Hãy dùng Chrome hoặc Edge trên localhost và cấp quyền micro.');
  }
});

const dictationErrors = {
  'not-allowed': 'Hãy cho phép dùng micro trong cài đặt trang, rồi thử lại.',
  'service-not-allowed': 'Trình duyệt đã chặn dịch vụ chép lời. Hãy mở IotHome bằng Chrome.',
  'audio-capture': 'Không tìm thấy micro. Hãy kiểm tra micro đã được chọn trong Chrome hoặc Windows.',
  'no-speech': 'Chưa nghe thấy tiếng nói. Bấm mic, chờ báo đang nghe rồi nói gần micro.',
  network: 'Dịch vụ chép lời của trình duyệt không phản hồi. Hãy thử lại trong Chrome có kết nối Internet.',
  'language-not-supported': 'Trình duyệt chưa hỗ trợ chép lời tiếng Việt ở chế độ này.',
};

mic.addEventListener('click', async () => {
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
  status.textContent = 'Đang chuẩn bị tin nhắn cho Trợ lí AI…';
  try {
    await prepareAudio();
    const response = await fetch(new URL('/xiaozhi/text-audio', backend), {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ text, conversation }), signal: AbortSignal.timeout(35000),
    });
    if (!response.ok) throw Error();
    if (response.headers.get('content-type')?.startsWith('application/json')) {
      const { reply, sources } = await response.json();
      transcript(reply, false, 'Trợ lí AI', sources);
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
    cleanup('Không chuyển được tin nhắn cho Trợ lí AI. Hãy thử lại.');
    if (!textInput.value) textInput.value = text;
    updateComposerAction();
  }
});

addEventListener('pagehide', () => {
  dictation?.abort();
  cleanup();
});
updateComposerAction();
