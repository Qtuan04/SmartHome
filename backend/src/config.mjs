import { parseEnv } from 'node:util';

// Windows editors/PowerShell may save UTF-8 with a BOM. Node's dotenv parser
// can otherwise treat that character as part of the first variable name.
export function parseConfiguration(text) {
  return parseEnv(text.replace(/^\uFEFF/, ''));
}
