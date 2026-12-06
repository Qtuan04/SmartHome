import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import WebSocket, { WebSocketServer } from 'ws';

export function attachXiaozhiVoice(server, env = process.env) {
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
      forward(browser, upstream);
      forward(upstream, browser);
    });
  });
}
