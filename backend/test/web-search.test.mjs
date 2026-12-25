import test from 'node:test';
import assert from 'node:assert/strict';
import { createWebSearch, getWebQuery } from '../src/web-search.mjs';

test('explicit searches do not intercept home commands', () => {
  assert.equal(getWebQuery('Hãy tìm trên web: cảm biến độ ẩm'), 'cảm biến độ ẩm');
  assert.equal(getWebQuery('Bật đèn phòng'), null);
  assert.equal(getWebQuery('Có tin mới về thiên văn học không?'), 'thiên văn học');
  assert.equal(getWebQuery('Có thông tin mới về quạt trong nhà không?'), null);
});

test('web search supplies safe links and plain-text snippets', async () => {
  const search = createWebSearch({ apiKey: 'test', fetcher: async (url, options) => {
    assert.equal(url.hostname, 'api.search.brave.com');
    assert.equal(options.headers['X-Subscription-Token'], 'test');
    return Response.json({ web: { results: [
      { title: 'Nguồn', url: 'https://example.com/page', description: '<strong>Độ ẩm</strong> &amp; nhiệt độ' },
      { title: 'Bỏ qua', url: 'javascript:alert(1)' },
    ] } });
  } });
  assert.deepEqual(await search('cảm biến độ ẩm'), {
    provider: 'Brave Search', sources: [{ title: 'Nguồn', url: 'https://example.com/page', summary: 'Độ ẩm & nhiệt độ' }],
  });
});
