import { HomeCoach } from './src/home-coach.mjs';
import { createChatHistory } from './src/chat-history.mjs';
import {SceneStore} from './src/scenes.mjs';
import { readFileSync } from 'node:fs';
import { parseConfiguration } from './src/config.mjs';
import { makeServer } from './src/server.mjs';
import { startBridge } from './src/bridge.mjs';
import { startXiaozhi } from './src/xiaozhi.mjs';
import { attachXiaozhiVoice } from './src/xiaozhi-voice.mjs';
import { synthesizeVietnamese, stopSpeech } from './src/xiaozhi-text.mjs';
import { createWebSearch } from './src/web-search.mjs';
import { HistoryReader } from './src/ai-history.mjs';
import { HomeData } from './src/home-data.mjs';
import { CommandLog, withCommandSource } from './src/command-log.mjs';
import { AiAudit } from './src/ai-audit.mjs';
import {fileURLToPath} from 'node:url';

const values = parseConfiguration(readFileSync(new URL('.env', import.meta.url), 'utf8'));
for (const key of ['PORT', 'MQTT_URL',
  'BRIDGE_DEVICE_ID', 'SUPABASE_URL', 'SUPABASE_KEY', 'TELEGRAM_BOT_TOKEN', 'TELEGRAM_CHAT_ID',
  'XIAOZHI_MCP_ENDPOINT', 'XIAOZHI_ALLOW_LIGHT', 'XIAOZHI_ALLOW_HOME_CONTROL', 'XIAOZHI_CLIENT_CONFIG', 'BRAVE_SEARCH_API_KEY']) {
  if (values[key] !== undefined && process.env[key] === undefined) process.env[key] = values[key];
}
const port = Number(process.env.PORT || 8787);
const historyReader=new HistoryReader({url:process.env.SUPABASE_URL,key:process.env.SUPABASE_KEY,device:process.env.BRIDGE_DEVICE_ID});
// Device command log: local file always, Supabase table device_command_log once the SQL migration is installed.
const commandLog = new CommandLog({ file: fileURLToPath(new URL('./data/command-log.json', import.meta.url)),
  url: process.env.SUPABASE_URL, key: process.env.SUPABASE_KEY, device: process.env.BRIDGE_DEVICE_ID });
historyReader.smart = new HomeData(historyReader, { commandLog });
const audit=new AiAudit(fileURLToPath(new URL('./data/ai-audit.json',import.meta.url)));
const webSearch = createWebSearch({ apiKey: process.env.BRAVE_SEARCH_API_KEY?.trim() });
const chatHistory = createChatHistory(fileURLToPath(new URL('./data/chats', import.meta.url)), historyReader);
const server = makeServer({historyReader,chatHistory,audit,webSearch,synthesize:synthesizeVietnamese,sceneStore:new SceneStore(fileURLToPath(new URL('./data/scenes.json',import.meta.url)))});
let bridge, stopXiaozhi;
attachXiaozhiVoice(server, process.env, historyReader);
server.homeBridge = () => bridge;
server.on('error', error => {
  console.error(error.code === 'EADDRINUSE' ? 'Cổng đang được backend khác sử dụng. Dừng terminal backend cũ bằng Ctrl+C rồi chạy lại.' : 'Không khởi động được backend.');
  process.exitCode = 1;
});
server.listen(port, '127.0.0.1', () => {
  console.log(`Trợ lý Nhà Tuấn: http://127.0.0.1:${port} (chỉ trên máy này)`);
  bridge = startBridge(process.env, { commandLog });
  if (bridge) {
    bridge.coach = new HomeCoach(fileURLToPath(new URL('./data/coach.json', import.meta.url)), historyReader);
    setInterval(() => withCommandSource('auto-rule', () => bridge.coach.tick(bridge))
      .catch(() => console.error('Không lưu được trạng thái quy tắc')), 5000).unref();
  }
  stopXiaozhi = startXiaozhi(bridge, process.env.XIAOZHI_MCP_ENDPOINT, process.env.XIAOZHI_ALLOW_LIGHT === 'true', {
    historyReader, webSearch, voiceOutputTurn: () => server.voiceOutputTurn,
    voiceCompoundInput: () => server.voiceCompoundInput, runScene: server.runScene,
    allowControl: process.env.XIAOZHI_ALLOW_HOME_CONTROL === 'true',
  });
});
function shutdown() {
  stopSpeech();
  stopXiaozhi?.();
  bridge?.stop();
  server.close(() => process.exit(0));
}
process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);
