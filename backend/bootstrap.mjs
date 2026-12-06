import {SceneStore} from './src/scenes.mjs';
import { readFileSync } from 'node:fs';
import { parseConfiguration } from './src/config.mjs';
import { makeServer } from './src/server.mjs';
import { startBridge } from './src/bridge.mjs';
import { startXiaozhi } from './src/xiaozhi.mjs';
import { attachXiaozhiVoice } from './src/xiaozhi-voice.mjs';
import { synthesizeVietnamese } from './src/xiaozhi-text.mjs';
import { createWebSearch } from './src/web-search.mjs';
import { HistoryReader } from './src/ai-history.mjs';
import { AiAudit } from './src/ai-audit.mjs';
import {fileURLToPath} from 'node:url';

const values = parseConfiguration(readFileSync(new URL('.env', import.meta.url), 'utf8'));
for (const key of ['GEMINI_API_KEY', 'GEMINI_MODEL', 'PORT', 'MQTT_URL',
  'BRIDGE_DEVICE_ID', 'SUPABASE_URL', 'SUPABASE_KEY', 'TELEGRAM_BOT_TOKEN', 'TELEGRAM_CHAT_ID',
  'XIAOZHI_MCP_ENDPOINT', 'XIAOZHI_ALLOW_LIGHT', 'XIAOZHI_ALLOW_HOME_CONTROL', 'XIAOZHI_CLIENT_CONFIG', 'BRAVE_SEARCH_API_KEY']) {
  if (values[key] !== undefined && process.env[key] === undefined) process.env[key] = values[key];
}
const port = Number(process.env.PORT || 8787);
const historyReader=new HistoryReader({url:process.env.SUPABASE_URL,key:process.env.SUPABASE_KEY,device:process.env.BRIDGE_DEVICE_ID});
const audit=new AiAudit(fileURLToPath(new URL('./data/ai-audit.json',import.meta.url)));
const webSearch = createWebSearch({ apiKey: process.env.BRAVE_SEARCH_API_KEY?.trim() });
const server = makeServer({historyReader,audit,webSearch,synthesize:synthesizeVietnamese,sceneStore:new SceneStore(fileURLToPath(new URL('./data/scenes.json',import.meta.url)))});
let bridge, stopXiaozhi;
attachXiaozhiVoice(server);
server.homeBridge = () => bridge;
server.on('error', error => {
  console.error(error.code === 'EADDRINUSE' ? 'Cổng đang được backend khác sử dụng. Dừng terminal backend cũ bằng Ctrl+C rồi chạy lại.' : 'Không khởi động được backend.');
  process.exitCode = 1;
});
server.listen(port, '127.0.0.1', () => {
  console.log(`Trợ lý Nhà Tuấn: http://127.0.0.1:${port} (chỉ trên máy này)`);
  console.log(process.env.GEMINI_API_KEY ? 'Đã nạp khóa API từ cấu hình.' : 'Chưa có GEMINI_API_KEY trong backend/.env.');
  bridge = startBridge();
  stopXiaozhi = startXiaozhi(bridge, process.env.XIAOZHI_MCP_ENDPOINT, process.env.XIAOZHI_ALLOW_LIGHT === 'true', {
    historyReader, webSearch, allowControl: process.env.XIAOZHI_ALLOW_HOME_CONTROL === 'true',
  });
});
function shutdown() {
  stopXiaozhi?.();
  bridge?.stop();
  server.close(() => process.exit(0));
}
process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);

