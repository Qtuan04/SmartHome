import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { createInterface } from 'node:readline';

const python = fileURLToPath(new URL('../../.tools/risk-env/Scripts/python.exe', import.meta.url));
const script = fileURLToPath(new URL('../speak-vi.py', import.meta.url));
let worker;

export function spokenVietnamese(text) {
  return text.normalize('NFC')
    .replace(/(\d)[.,]\s*(?=\d)/g, '$1 phẩy ')
    .replace(/\s*°\s*C\b/gi, ' độ xê')
    .replace(/\s*%/g, ' phần trăm')
    .replace(/\blux\b/gi, 'lúc xơ')
    .replace(/ESP32/gi, 'bộ điều khiển')
    .replace(/Lệnh servo cửa/gi, 'Lệnh điều khiển cửa')
    .replace(/\bgas\b/gi, 'ga')
    .replace(/([^.!?\s])\s*\n+/g, '$1. ')
    .replace(/\s+/g, ' ').trim();
}

function startWorker() {
  const child = spawn(python, ['-X', 'utf8', script], {
    windowsHide: true, stdio: ['pipe', 'pipe', 'inherit'],
  });
  const pending = [];
  const stop = () => {
    if (worker?.child === child) worker = undefined;
    child.kill();
    for (const task of pending.splice(0)) {
      clearTimeout(task.timer);
      task.reject(new Error('Vietnamese speech unavailable'));
    }
  };
  child.once('error', stop);
  child.once('exit', stop);
  child.stdin.on('error', stop);
  createInterface({ input: child.stdout }).on('line', line => {
    const task = pending.shift();
    if (!task) return;
    clearTimeout(task.timer);
    if (line) task.resolve(Buffer.from(line, 'base64'));
    else task.reject(new Error('Empty Vietnamese speech'));
  });
  return { child, pending, stop };
}

export async function synthesizeVietnamese(text) {
  const spoken = spokenVietnamese(text);
  if (!spoken) throw new Error('Empty speech');
  worker ??= startWorker();
  const { child, pending, stop } = worker;
  if (pending.length >= 6) throw new Error('Speech queue full');
  return new Promise((resolve, reject) => {
    pending.push({ resolve, reject, timer: setTimeout(stop, 60000) });
    child.stdin.write(JSON.stringify(spoken) + '\n');
  });
}

export function stopSpeech() {
  worker?.stop();
}
