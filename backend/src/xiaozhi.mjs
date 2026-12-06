import { handleHomeMessage } from './xiaozhi-home.mjs';

const temperatureTool = {
  name: 'iothome_get_temperature',
  description: 'Đọc nhiệt độ hiện tại từ cảm biến IotHome. Dùng khi người dùng hỏi nhiệt độ trong nhà.',
  inputSchema: { type: 'object', properties: {}, additionalProperties: false },
};

const lightTool = {
  name: 'iothome_set_light',
  description: 'Bật hoặc tắt đèn chính IotHome. Chỉ gọi khi người dùng yêu cầu rõ bật hoặc tắt đèn.',
  inputSchema: {
    type: 'object', properties: { state: { type: 'string', enum: ['on', 'off'] } },
    required: ['state'], additionalProperties: false,
  },
};

const versions = new Set(['2024-11-05', '2025-03-26', '2025-06-18', '2025-11-25']);
const toolResult = (text, isError = false) => ({ content: [{ type: 'text', text }], isError });

export function createXiaozhiHandler(bridge, allowLight, homeOptions) {
  const tools = allowLight ? [temperatureTool, lightTool] : [temperatureTool];
  if (homeOptions?.webSearch) tools.push({
    name: 'iothome_web_search',
    description: 'Tìm thông tin công khai khi người dùng yêu cầu tra cứu web. Trả về nguồn để trích dẫn. Không đưa thông tin nhà riêng hoặc thông tin đăng nhập vào truy vấn.',
    inputSchema: {
      type: 'object', properties: { query: { type: 'string', minLength: 1, maxLength: 240 } },
      required: ['query'], additionalProperties: false,
    },
  });
  if (homeOptions) tools.push({
    name: 'iothome_home_request',
    description: 'Điều khiển IotHome hoặc đọc dữ liệu khi người dùng hỏi. Với lệnh rõ ràng, gọi ngay và chỉ trả kết quả thực hiện. Dùng thiết bị được nhắc gần nhất trong chính cuộc trò chuyện để hiểu lệnh rút gọn: sau “bật quạt”, “tắt” là “tắt quạt”; sau “tắt đèn sân”, “bật lại” là “bật đèn sân”; sau khi nói về cửa, “đóng đi” là “đóng cửa đi”. Nếu nói “tắt cả hai” sau một lệnh điều khiển hai thiết bị, nêu cả hai thiết bị trong yêu cầu. Không đọc trạng thái thay cho lệnh. Giữ nguyên câu hỏi, phủ định và thời lượng. Chỉ báo thành công khi ESP32 xác nhận.',
    inputSchema: {
      type: 'object', properties: { message: { type: 'string', minLength: 1, maxLength: 1200 } },
      required: ['message'], additionalProperties: false,
    },
  });
  return async request => {
    if (request?.jsonrpc !== '2.0' || !Object.hasOwn(request, 'id')) return;
    const { id, method, params } = request;
    const reply = result => ({ jsonrpc: '2.0', id, result });
    const error = (code, message) => ({ jsonrpc: '2.0', id, error: { code, message } });
    if (method === 'initialize') return reply({
      protocolVersion: versions.has(params?.protocolVersion) ? params.protocolVersion : '2025-11-25',
      capabilities: { tools: {} },
      serverInfo: { name: 'IotHome', version: '1.0.0' },
    });
    if (method === 'ping') return reply({});
    if (method === 'tools/list') return reply({ tools });
    if (method !== 'tools/call') return error(-32601, 'Method not found');
    const args = params?.arguments ?? {};
    if (typeof args !== 'object' || Array.isArray(args)) return error(-32602, 'Invalid arguments');
    if (homeOptions?.webSearch && params?.name === 'iothome_web_search' &&
        Object.keys(args).length === 1 && typeof args.query === 'string' &&
        args.query.trim() && args.query.length <= 240) {
      try {
        const results = await homeOptions.webSearch(args.query);
        return reply(toolResult(JSON.stringify(results)));
      } catch {
        return reply(toolResult('Dịch vụ tìm kiếm chưa trả kết quả. Hãy thử lại sau.', true));
      }
    }
    if (homeOptions && params?.name === 'iothome_home_request' &&
        Object.keys(args).length === 1 && typeof args.message === 'string' &&
        args.message.trim() && args.message.length <= 1200) {
      const result = await handleHomeMessage(args.message, bridge, homeOptions);
      return reply(result ? toolResult(result, /^(?:Hẹn (?:bật|tắt) .+:|Bộ thu MQTT chưa sẵn sàng đặt hẹn giờ)/m.test(result))
        : toolResult('Chưa xác định được yêu cầu về IotHome. Hãy hỏi lại người dùng.', true));
    }
    if (params?.name === temperatureTool.name && Object.keys(args).length === 0) {
      const temp = bridge.snapshot().temp_c;
      return reply(Number.isFinite(temp)
        ? toolResult(`Nhiệt độ hiện tại: ${temp} °C.`)
        : toolResult('Chưa có dữ liệu nhiệt độ mới từ ESP32.', true));
    }
    if (allowLight && params?.name === lightTool.name &&
        Object.keys(args).length === 1 && ['on', 'off'].includes(args.state)) {
      try {
        await bridge.setLight(args.state);
        return reply(toolResult(args.state === 'on' ? 'ESP32 xác nhận đèn đã bật.' : 'ESP32 xác nhận đèn đã tắt.'));
      } catch (failure) {
        return reply(toolResult(failure.message, true));
      }
    }
    return error(-32602, 'Unknown tool or invalid arguments');
  };
}

export function startXiaozhi(bridge, endpoint, allowLight, homeOptions) {
  if (!endpoint) return;
  let url;
  try { url = new URL(endpoint); } catch { /* configuration error below */ }
  if (url?.protocol !== 'wss:' || url.username || url.password || !bridge) {
    console.error('Xiaozhi cần endpoint wss:// hợp lệ và bộ thu MQTT đã cấu hình.');
    return;
  }
  const handle = createXiaozhiHandler(bridge, allowLight, homeOptions);
  let socket, retry, deadline, stopped = false;
  function connect() {
    const connection = new WebSocket(url);
    socket = connection;
    deadline = setTimeout(() => connection.close(), 15000);
    connection.addEventListener('open', () => {
      clearTimeout(deadline);
      console.log('Đã mở kết nối MCP Xiaozhi.');
    });
    connection.addEventListener('message', async ({ data }) => {
      if (typeof data !== 'string' || data.length > 65536) return;
      try {
        const response = await handle(JSON.parse(data));
        if (response && connection.readyState === WebSocket.OPEN) connection.send(JSON.stringify(response));
      } catch {
        console.error('Không xử lý được thông điệp MCP Xiaozhi.');
      }
    });
    connection.addEventListener('close', () => {
      clearTimeout(deadline);
      if (stopped) return;
      console.error('MCP Xiaozhi đã ngắt. Thử kết nối lại sau 10 giây.');
      retry = setTimeout(connect, 10000);
    });
  }
  connect();
  return () => {
    stopped = true;
    clearTimeout(retry);
    clearTimeout(deadline);
    socket?.close();
  };
}

