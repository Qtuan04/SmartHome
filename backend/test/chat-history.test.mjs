import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { randomUUID } from 'node:crypto';
import { makeServer } from '../src/server.mjs';
import { createChatHistory } from '../src/chat-history.mjs';

test('chat survives port changes and backend restart, isolates owners and preserves deletions', async t => {
  const directory = mkdtempSync(join(tmpdir(), 'xiaozhi-history-'));
  t.after(() => rmSync(directory, { recursive: true }));
  const owner = randomUUID();
  const device = 'test-house';
  const thread = randomUUID();
  const reader = {
    device, url: 'https://example.invalid', key: 'test',
    fetcher: async (_, options) => Response.json({id:options.headers.Authorization.slice(7)}),
  };
  async function start() {
    const server = makeServer({chatHistory:createChatHistory(directory, reader)});
    await new Promise(resolve => server.listen(0,'127.0.0.1',resolve));
    t.after(() => server.close());
    return server;
  }
  let server = await start();
  async function sync(port, updates, user = owner, token = owner) {
    const origin = 'http://localhost:' + port;
    const response = await fetch('http://127.0.0.1:' + server.address().port + '/xiaozhi/history', {
      method:'POST', headers:{Origin:origin, Authorization:'Bearer ' + token,'Content-Type':'application/json'},
      body: JSON.stringify({owner:user,device,updates}),
    });
    assert.equal(response.headers.get('access-control-allow-origin'),origin);
    return response;
  }
  const rows = [{user:true, text:'Đèn đang bật không?',at:1,pinned:true}];
  const update = {thread, rows, modified:1};
  assert.equal((await sync(53660,[update])).status,200);
  await new Promise(resolve => server.close(resolve));
  server = await start();
  assert.deepEqual((await (await sync(59290,[])).json()).threads[thread].rows, rows);
  const other = randomUUID();
  assert.equal((await sync(59290,[],owner,other)).status,403);
  assert.deepEqual((await (await sync(59290,[],other,other)).json()).threads,{});
  await sync(59290,[{thread,rows:null,modified:2}]);
  assert.equal((await (await sync(53660,[update])).json()).threads[thread].rows,null);
});
