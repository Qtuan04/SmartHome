import { handleHomeMessage } from './xiaozhi-home.mjs';
import { normalizeVietnamese } from './home-intents.mjs';
import { sceneFromSpeech } from './scenes.mjs';
import { applyCompound, isCompoundOutput, localCompound, validateCompound } from './xiaozhi-actions.mjs';
import { withCommandSource } from './command-log.mjs';

const temperatureTool = {
  name: 'iothome_get_temperature',
  description: 'Đọc nhiệt độ hiện tại từ cảm biến IotHome. Dùng khi người dùng hỏi nhiệt độ trong nhà.',
  inputSchema: { type: 'object', properties: {}, additionalProperties: false },
};

const lightTool = {
  name: 'iothome_set_light',
  description: 'Chỉ điều khiển đèn chính. Với đèn sân, đèn xanh hoặc đèn xăng, dùng iothome_home_request.',
  inputSchema: {
    type: 'object', properties: { state: { type: 'string', enum: ['on', 'off'] } },
    required: ['state'], additionalProperties: false,
  },
};

const versions = new Set(['2024-11-05', '2025-03-26', '2025-06-18', '2025-11-25']);
const toolResult = (text, isError = false) => ({ content: [{ type: 'text', text }], isError });

export function createXiaozhiHandler(bridge, allowLight, homeOptions) {
  const mcpContext = {};
  const tools = allowLight && !homeOptions ? [temperatureTool, lightTool] : [temperatureTool];
  const compoundGuide = 'Hãy gọi iothome_plan_outputs với từng đoạn nguyên văn của cả câu. Nếu thiếu thiết bị, thao tác hoặc thời gian thì hỏi đúng phần còn thiếu.';
  const outstandingCompound = () => homeOptions?.voiceCompoundInput?.();
  const runScene = async name => {
    if (!homeOptions?.allowControl) return 'Điều khiển ngữ cảnh chưa được bật cho phiên thoại.';
    const voiceResult = await homeOptions.voiceOutputTurn?.();
    if (!voiceResult && await outstandingCompound()) return compoundGuide;
    return voiceResult ?? await withCommandSource('xiaozhi-mcp', () => homeOptions.runScene(name));
  };
  if (homeOptions?.runScene) tools.push({
    name: 'iothome_run_scene',
    description: 'Chạy ngữ cảnh Smart Home đã lưu khi người dùng yêu cầu Về nhà, Rời nhà hoặc Đi ngủ. Trả đúng kết quả xác nhận; không gọi thêm lệnh bật/tắt riêng cho cùng yêu cầu.',
    inputSchema: {
      type: 'object',
      properties: { name: { type: 'string', enum: ['Về nhà', 'Rời nhà', 'Đi ngủ'] } },
      required: ['name'], additionalProperties: false,
    },
  });
  if (homeOptions?.voiceCompoundInput) tools.push({
    name: 'iothome_plan_outputs',
    description: 'Dùng cho lệnh miền nhà thông minh có nhiều thao tác, gồm bật/tắt đèn phòng hoặc quạt và hẹn giờ. Chia TOÀN BỘ câu vừa nghe thành 2 đến 4 đoạn liên tiếp, đúng nguyên văn, đúng thứ tự. Không sửa từ, thêm thiết bị, đoán thời lượng hay gọi công cụ khác để thực thi một phần. Ví dụ “Tắt đèn phòng ngay, giữ quạt chạy thêm 15 phút rồi tắt” chia thành “Tắt đèn phòng ngay” và “giữ quạt chạy thêm 15 phút rồi tắt”. Đọc đúng phản hồi của công cụ. Nếu công cụ hỏi lại, hỏi người dùng thay vì thử lệnh khác.',
    inputSchema: {
      type:'object',
      properties:{phrases:{type:'array', minItems:2, maxItems:4,
        items:{type:'string', minLength:1, maxLength:1200}}},
      required:['phrases'], additionalProperties:false,
    },
  });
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
    description: 'Công cụ chính của nhà thông minh Smart Home. LUÔN gọi công cụ này (với nguyên văn câu người dùng, kể cả phủ định và câu hỏi) cho mọi câu về: nhiệt độ, độ ẩm, nóng/lạnh, ánh sáng trong nhà; đèn phòng, đèn sân, quạt, cửa; khí gas, cháy, báo động; lịch sử, thống kê, trung bình/cao nhất/thấp nhất, so sánh các ngày/tuần/tháng; lần bật/tắt gần nhất; an toàn của ngôi nhà; kết nối ESP32. ' +
      (homeOptions.voiceCompoundInput ? 'Riêng câu có nhiều bước kết hợp thao tác ngay và hẹn giờ, dùng iothome_plan_outputs cho toàn bộ câu. ' : '') +
      'Khi một lệnh nhắc nhiều thiết bị, gửi nguyên câu trong một lần gọi. Ví dụ “Bật đèn trong phòng và quạt cho tôi đi” và “Bật đèn quạt cho tôi đèn trong nhà” đều yêu cầu bật cả đèn phòng lẫn quạt. Nếu vừa hỏi người dùng chọn đèn nào cho một lệnh, câu trả lời “đèn phòng” là phần bổ sung cho lệnh đang chờ. Gửi lại đầy đủ thao tác và các thiết bị với tên đèn đã được làm rõ. Động từ bật hoặc tắt áp dụng cho toàn bộ danh sách, kể cả khi chỉ nói một lần. Thực hiện đủ các thiết bị được nêu và đọc kết quả của cả hai. ' +
      'Câu hỏi "nóng không", "nhiệt độ bao nhiêu", "độ ẩm hôm nay" là môi trường TRONG NHÀ, KHÔNG phải thời tiết bên ngoài; chỉ dùng dự báo thời tiết khi người dùng nói rõ ngoài trời, dự báo hoặc tên địa danh. ' +
      'Đọc lại kết quả công cụ đúng nội dung, ngắn gọn, giọng lịch sự; không thêm số liệu, giờ hay trạng thái không có trong kết quả; không dùng từ đệm như "nè", "rồi nè". Nếu công cụ báo thiếu dữ liệu hoặc mất kết nối, nói đúng nguyên nhân đó, không nói là an toàn. ' +
      'Trong lệnh nhà thông minh, “đèn xanh” và “đèn xăng” có thể là “đèn sân”. Mở quạt mặc định mức mạnh. Khi đang nói về quạt, giữ nguyên cụm “nhẹ lại” hoặc “nhẹ lại nữa” khi gọi công cụ để giảm đúng một nấc theo trạng thái quạt hiện tại. Với lệnh rõ ràng, gọi ngay và chỉ trả kết quả thực hiện. Dùng thiết bị được nhắc gần nhất trong chính cuộc trò chuyện để hiểu lệnh rút gọn: sau “bật quạt”, “tắt” là “tắt quạt”; sau “tắt đèn sân”, “bật lại” là “bật đèn sân”; sau khi nói về cửa, “đóng đi” là “đóng cửa đi”. Câu hỏi tiếp nối như “còn hôm qua”, “thế còn quạt” cũng gửi nguyên văn; công cụ tự nhớ ngữ cảnh. Nếu nói “tắt cả hai” sau một lệnh điều khiển hai thiết bị, nêu cả hai thiết bị trong yêu cầu. Không đọc trạng thái thay cho lệnh. Giữ nguyên câu hỏi, phủ định và thời lượng. Chỉ báo thành công khi kết quả ghi ESP32 xác nhận.',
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
    if (homeOptions?.voiceCompoundInput && params?.name === 'iothome_plan_outputs' &&
        Object.keys(args).length === 1 && Array.isArray(args.phrases) &&
        args.phrases.length >= 2 && args.phrases.length <= 4 &&
        args.phrases.every(phrase => typeof phrase === 'string' && phrase.length <= 1200)) {
      if (!homeOptions.allowControl) return reply(toolResult('Điều khiển thiết bị chưa được bật cho phiên thoại.', true));
      const input = await outstandingCompound();
      const voiceResult = await homeOptions.voiceOutputTurn?.();
      if (voiceResult) return reply(toolResult(voiceResult));
      if (!input) return reply(toolResult('Mình chưa có câu lệnh dài đã nhận dạng để đối chiếu.', true));
      const plan = validateCompound(input.message, args.phrases);
      if (plan.error) return reply(toolResult(plan.error, true));
      input.result ??= withCommandSource('xiaozhi-mcp', () => applyCompound(plan, bridge));
      return reply(toolResult(await input.result));
    }
    if (homeOptions?.runScene && params?.name === 'iothome_run_scene' &&
        Object.keys(args).length === 1 && ['Về nhà', 'Rời nhà', 'Đi ngủ'].includes(args.name)) {
      return reply(toolResult(await runScene(args.name)));
    }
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
      // One Xiaozhi device = one conversation; keep its context for follow-ups for 30 minutes of inactivity.
      if (!mcpContext.at || Date.now() - mcpContext.at > 1800000) for (const key of Object.keys(mcpContext)) delete mcpContext[key];
      mcpContext.at = Date.now();
      const scene = homeOptions.runScene && sceneFromSpeech(args.message);
      if (scene) return reply(toolResult(await runScene(scene)));
      const command = normalizeVietnamese(args.message);
      const voiceResult = /\b(?:bat|tat|mo)\b.*\b(?:den|quat)\b/.test(command)
        ? await homeOptions.voiceOutputTurn?.() : null;
      const compound = await outstandingCompound();
      if (!voiceResult && compound) return reply(toolResult(compoundGuide, true));
      if (!voiceResult && isCompoundOutput(args.message)) {
        const plan = localCompound(args.message);
        if (!homeOptions.allowControl) return reply(toolResult('Điều khiển thiết bị chưa được bật cho phiên thoại.', true));
        return reply(toolResult(plan ? await withCommandSource('xiaozhi-mcp',
          () => applyCompound(plan, bridge)) : compoundGuide, !plan || Boolean(plan.error)));
      }
      const result = voiceResult ?? await withCommandSource('xiaozhi-mcp',
        () => handleHomeMessage(args.message, bridge, { ...homeOptions, context: mcpContext }));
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
        const voiceResult = await homeOptions?.voiceOutputTurn?.();
        if (voiceResult) return reply(toolResult(voiceResult));
        if (await outstandingCompound()) return reply(toolResult(compoundGuide, true));
        await withCommandSource('xiaozhi-mcp', () => bridge.setLight(args.state));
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

