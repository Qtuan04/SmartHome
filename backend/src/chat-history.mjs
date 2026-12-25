import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const uuid = /^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i;

export function createChatHistory(directory, reader) {
  return async (req, send) => {
    if (!reader?.url || !reader.key || !reader.device) return send(503, {});
    const authorization = req.headers.authorization;
    if (!/^Bearer \S+$/.test(authorization ?? '')) return send(401, {});
    try {
      const user = await reader.fetcher(reader.url + '/auth/v1/user', {
        headers: { apikey: reader.key, Authorization: authorization },
        signal: AbortSignal.timeout(8000),
      });
      if (!user.ok) return send(401, {});
      const { id } = await user.json();
      if (!uuid.test(id)) return send(401, {});
      const chunks = [];
      let size = 0;
      for await (const chunk of req) {
        size += chunk.length;
        if (size > 8 * 1024 * 1024) return send(413, {});
        chunks.push(chunk);
      }
      const { owner, device, updates = [] } = JSON.parse(Buffer.concat(chunks).toString());
      if (id !== owner || device !== reader.device) return send(403, {});
      if (!Array.isArray(updates)) return send(400, {});
      const key = createHash('sha256').update(JSON.stringify([reader.url,id,device])).digest('hex');
      const path = join(directory, key + '.json');
      // No awaits between reading and replacing the file: serialize changes in this process.
      const threads = existsSync(path) ? JSON.parse(readFileSync(path, 'utf8')) : {};
      let changed = false;
      for (const update of updates) {
        const { thread, rows, modified } = update;
        if (!uuid.test(thread) || !Number.isSafeInteger(modified)) return send(400, {});
        if (rows !== null && (!Array.isArray(rows) || !rows.length || !rows.every(row =>
          typeof row?.text === 'string' && typeof row.user === 'boolean' && Number.isFinite(row.at)))) {
          return send(400, {});
        }
        const previous = threads[thread];
        // A deleted conversation must never be imported again from another port.
        if (previous && (previous.rows === null || previous.modified >= modified)) continue;
        threads[thread] = { rows, modified };
        changed = true;
      }
      if (changed) {
        mkdirSync(directory, { recursive: true });
        writeFileSync(path + '.tmp', JSON.stringify(threads), { mode: 0o600 });
        renameSync(path + '.tmp', path);
      }
      send(200, { threads });
    } catch {
      send(503, {});
    }
  };
}
