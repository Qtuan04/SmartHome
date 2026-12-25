import { normalizeVietnamese } from './home-intents.mjs';

const searchPrefix = /^(?:hãy\s+)?(?:(?:tìm(?:\s+kiếm)?|tra\s+cứu)(?:\s+trên)?\s+(?:web|google|internet|wikipedia)|(?:tìm\s+kiếm|tra\s+cứu))(?=$|[\s:])/iu;

export function getWebQuery(message) {
  const text = message.trim();
  if (searchPrefix.test(text)) return text.replace(searchPrefix, '').replace(/^[\s:]+/, '').trim();
  const normalized = normalizeVietnamese(text);
  // Keep device questions and commands on the local path.
  if (/\b(?:nha|iothome|esp32|quat|den|cua|cam bien|khi gas|lich su)\b/.test(normalized)) return null;
  if (/^(?:co |cho (?:toi|minh) xem )?(?:tin tuc|tin moi|tin moi nhat|thong tin moi|thong tin cap nhat|cap nhat moi)\b/.test(normalized)) {
    const words = text.split(/\s+/);
    const topic = words.findIndex(word => /^(về|của)$/i.test(word));
    if (topic >= 0) {
      const query = words.slice(topic + 1).join(' ').replace(/[?!.]+$/, '').replace(/\s+không$/iu, '').trim();
      if (query && !/^(?:chủ đề này|cái đó|nó)$/i.test(query)) return query;
    }
  }
  return null;
}

function plain(text) {
  return typeof text === 'string' ? text.replace(/<[^>]+>/g, '')
    .replace(/&(amp|quot|apos|lt|gt|nbsp|#39);/g, (_, name) =>
      ({ amp: '&', quot: '"', apos: "'", lt: '<', gt: '>', nbsp: ' ', '#39': "'" })[name])
    .trim() : '';
}

function safeSource(raw) {
  try {
    const url = new URL(raw.url);
    if (!['https:', 'http:'].includes(url.protocol) || url.username || url.password || url.href.length > 2048) return;
    const title = plain(raw.title).slice(0, 180);
    if (title) return { title, url: url.href, summary: plain(raw.summary).slice(0, 400) };
  } catch { /* Skip invalid result URLs. */ }
}

export function createWebSearch({ apiKey, fetcher = fetch } = {}) {
  return async query => {
    if (typeof query !== 'string' || !query.trim() || query.length > 240) {
      throw new RangeError('Hãy nhập nội dung cần tìm, tối đa 240 ký tự.');
    }
    const brave = Boolean(apiKey);
    const provider = brave ? 'Brave Search' : 'Wikipedia tiếng Việt';
    const url = new URL(brave ? 'https://api.search.brave.com/res/v1/web/search' : 'https://vi.wikipedia.org/w/api.php');
    url.search = new URLSearchParams(brave ? { q: query.trim(), count: 5, search_lang: 'vi' } : {
      action: 'query', list: 'search', srsearch: query.trim(), srlimit: 5, format: 'json',
    });
    const response = await fetcher(url, {
      redirect: 'error', signal: AbortSignal.timeout(8000),
      headers: {
        Accept: 'application/json',
        'User-Agent': 'IotHome/1.0 (local assistant web search)',
        ...(brave && { 'X-Subscription-Token': apiKey }),
      },
    });
    if (!response.ok) throw new Error('Search unavailable');
    const data = await response.json();
    const rows = brave ? data.web?.results ?? [] : data.query?.search;
    if (!Array.isArray(rows)) throw new Error('Unexpected search response');
    const sources = rows.slice(0, 5).filter(row => row && (brave || Number.isInteger(row.pageid)))
      .map(row => safeSource({
        title: row.title,
        url: brave ? row.url : `https://vi.wikipedia.org/?curid=${row.pageid}`,
        summary: brave ? row.description : row.snippet,
      })).filter(Boolean);
    return { provider, sources };
  };
}
