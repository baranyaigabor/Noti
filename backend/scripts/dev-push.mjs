// Local runner for the real Worker code with local D1. wrangler dev speaks HTTP/1.1 only, but APNs needs
// HTTP/2, so this script sends the outbound APNs requests over HTTP/2 itself.
//
// Usage (from backend/):
//   npm run dev:push -- [--port 8787] [--host 127.0.0.1] [--persist <dir>] [--base-url <url>]
//                       [--key <AuthKey_XXXXXXXXXX.p8>] [--team-id <id>]
//
// The same values can come from the environment: NOTI_DEV_PORT, NOTI_DEV_HOST, NOTI_DEV_PERSIST,
// PUBLIC_BASE_URL, APNS_KEY_FILE, APNS_TEAM_ID, APNS_KEY_ID. Without a key the Worker runs as usual and
// skips every APNs send (the log says so). Nothing secret is printed: not the key, the team id or any token.
import fs from 'node:fs';
import http from 'node:http';
import http2 from 'node:http2';
import os from 'node:os';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath, pathToFileURL } from 'node:url';

const backendDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const require = createRequire(path.join(backendDir, 'package.json'));

function parseArgs(argv) {
  const options = {};
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (!arg.startsWith('--')) throw new Error(`unexpected argument: ${arg}`);
    const value = argv[i + 1];
    if (value === undefined || value.startsWith('--')) throw new Error(`missing value for ${arg}`);
    options[arg.slice(2)] = value;
    i++;
  }
  return options;
}

const args = parseArgs(process.argv.slice(2));
const port = Number(args.port ?? process.env.NOTI_DEV_PORT ?? 8787);
const host = args.host ?? process.env.NOTI_DEV_HOST ?? '127.0.0.1';
const persistDir = path.resolve(args.persist ?? process.env.NOTI_DEV_PERSIST ?? path.join(backendDir, '.wrangler/state/v3'));
const publicBaseUrl = args['base-url'] ?? process.env.PUBLIC_BASE_URL ?? '';
const keyFile = args.key ?? process.env.APNS_KEY_FILE ?? '';
const teamId = args['team-id'] ?? process.env.APNS_TEAM_ID ?? '';

if (!Number.isInteger(port) || port < 1 || port > 65535) throw new Error('port must be 1..65535');

// Apple names the key file AuthKey_<KEYID>.p8. APNS_KEY_ID overrides that when the file is renamed.
function keyIdFrom(file) {
  const fromName = /AuthKey_([A-Z0-9]{10})\.p8$/i.exec(path.basename(file));
  return process.env.APNS_KEY_ID?.trim() || (fromName ? fromName[1] : '');
}

const { build } = require('esbuild');
const { getPlatformProxy } = await import(pathToFileURL(require.resolve('wrangler')).href);

const workDir = fs.mkdtempSync(path.join(os.tmpdir(), 'noti-dev-push-'));
const bundlePath = path.join(workDir, 'worker.mjs');
const cleanup = () => fs.rmSync(workDir, { recursive: true, force: true });
process.on('exit', cleanup);

await build({
  entryPoints: [path.join(backendDir, 'src/index.ts')],
  bundle: true,
  format: 'esm',
  platform: 'neutral',
  mainFields: ['module', 'main'],
  outfile: bundlePath,
  logLevel: 'error',
});

// Outbound fetch: APNs hosts go over HTTP/2, everything else uses the normal fetch.
const realFetch = globalThis.fetch;
globalThis.fetch = async (url, init) => {
  const target = new URL(String(url));
  if (!target.hostname.endsWith('push.apple.com')) return realFetch(url, init);
  return new Promise((resolve, reject) => {
    const session = http2.connect(target.origin);
    session.on('error', reject);
    const request = session.request({ ':method': 'POST', ':path': target.pathname, ...init.headers });
    let status = 0;
    let body = '';
    request.on('response', (headers) => {
      status = headers[':status'];
    });
    request.on('data', (chunk) => {
      body += chunk;
    });
    request.on('end', () => {
      session.close();
      resolve(new Response(body || null, { status }));
    });
    request.on('error', reject);
    request.end(init.body);
  });
};

const { env } = await getPlatformProxy({ configPath: path.join(backendDir, 'wrangler.toml'), persist: { path: persistDir } });

let apnsKey = '';
let apnsKeyId = '';
if (keyFile !== '') {
  apnsKey = fs.readFileSync(keyFile, 'utf8');
  apnsKeyId = keyIdFrom(keyFile);
}
const apnsConfigured = apnsKey !== '' && apnsKeyId !== '' && teamId !== '';

const workerEnv = {
  ...env,
  PUBLIC_BASE_URL: publicBaseUrl,
  APNS_KEY_P8: apnsKey,
  APNS_KEY_ID: apnsKeyId,
  APNS_TEAM_ID: teamId,
};

const { default: app } = await import(pathToFileURL(bundlePath).href);

const server = http.createServer(async (req, res) => {
  const chunks = [];
  for await (const chunk of req) chunks.push(chunk);
  const body = ['GET', 'HEAD'].includes(req.method) ? undefined : Buffer.concat(chunks);
  const origin = `http://${req.headers.host ?? `${host}:${port}`}`;
  const response = await app.fetch(
    new Request(origin + req.url, { method: req.method, headers: req.headers, body }),
    workerEnv,
    {
      waitUntil: (promise) => {
        promise.catch(() => {});
      },
      passThroughOnException() {},
    },
  );
  // Hook tokens are credentials: the log shows the path with the token masked.
  const loggedPath = req.url.replace(/wh_[a-f0-9]+/, 'wh_…');
  console.log(new Date().toISOString().slice(11, 19), req.method, loggedPath, response.status);
  res.writeHead(response.status, Object.fromEntries(response.headers));
  res.end(Buffer.from(await response.arrayBuffer()));
});

function shutdown() {
  server.close(() => process.exit(0));
  setTimeout(() => process.exit(0), 1000).unref();
}
process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);

server.listen(port, host, () => {
  console.log(`ready on http://${host}:${port}`);
  console.log(`D1 state: ${persistDir}`);
  console.log(
    apnsConfigured
      ? 'APNs: configured, alerts and silent pushes are sent over HTTP/2'
      : 'APNs: not configured (no key, key id or team id). Pushes are selected and skipped, nothing is sent',
  );
});
