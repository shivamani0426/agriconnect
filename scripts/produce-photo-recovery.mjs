import { createHash } from 'node:crypto';
import { mkdir, readFile, realpath, stat, writeFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';

const bucket = 'v2-produce-photos';
const maxBytes = 5 * 1024 * 1024;
const uuid = '[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}';
const objectPath = new RegExp('^' + uuid + '/' + uuid + '[.](jpg|png|webp)$');
const mimeTypes = { jpg: 'image/jpeg', png: 'image/png', webp: 'image/webp' };

function mediaType(path) {
  return mimeTypes[objectPath.exec(path)?.[1]];
}

function verifyContent(bytes, mime) {
  const valid = {
    'image/jpeg': () => bytes.length > 4 && bytes.subarray(0, 3).equals(Buffer.from([255, 216, 255])),
    'image/png': () => bytes.length > 8 && bytes.subarray(0, 8).equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10])),
    'image/webp': () => bytes.length > 12 && bytes.toString('ascii', 0, 4) === 'RIFF' && bytes.toString('ascii', 8, 12) === 'WEBP'
  };
  if (bytes.length > maxBytes || !valid[mime]?.()) throw new Error('Invalid produce photo bytes');
}

function sha256(bytes) {
  return createHash('sha256').update(bytes).digest('hex');
}

async function storage() {
  const key = process.env.AGRI_STORAGE_KEY;
  const url = new URL(process.env.AGRI_STORAGE_URL ?? '');
  const localhost = ['localhost', '127.0.0.1', '[::1]'].includes(url.hostname);
  if (!key || url.username || url.password || url.pathname !== '/' || url.search || url.hash ||
      (url.protocol !== 'https:' && !(localhost && url.protocol === 'http:'))) {
    throw new Error('Set AGRI_STORAGE_URL to the project origin and AGRI_STORAGE_KEY to a Storage-authorized key');
  }
  const headers = key.startsWith('sb_secret_') ? { apikey: key } : { apikey: key, Authorization: 'Bearer ' + key };
  function request(path, method = 'GET', bytes, mime) {
    const endpoint = new URL('/storage/v1/' + path, url);
    return fetch(endpoint, {
      method, body: bytes, headers: bytes ? { ...headers, 'Content-Type': mime, 'x-upsert': 'false' } : headers,
      signal: AbortSignal.timeout(30000), redirect: 'error'
    });
  }
  const bucketResponse = await request('bucket/' + bucket);
  const bucketInfo = bucketResponse.ok ? await bucketResponse.json() : null;
  if (bucketInfo?.id !== bucket || bucketInfo?.public !== false) {
    throw new Error('The private produce photo bucket is unavailable');
  }
  return (path, ...options) => request('object/' + bucket + '/' + path, ...options);
}

async function download(request, path, allowMissing = false) {
  try {
    return await downloadOnce(request, path, allowMissing);
  } catch (error) {
    // Retrying a read is safe after a transport interruption. Content failures still stop the restore.
    if (!(error instanceof TypeError) && error?.name !== 'TimeoutError') throw error;
    await delay(250);
    return downloadOnce(request, path, allowMissing);
  }
}

async function downloadOnce(request, path, allowMissing) {
  const response = await request(path);
  if (allowMissing && response.status === 404) return null;
  if (allowMissing && response.status === 400) {
    const reason = await response.json().catch(() => null);
    if (String(reason?.statusCode) === '404') return null;
  }
  if (!response.ok) throw new Error('Storage read failed (HTTP ' + response.status + ')');
  if (response.headers.get('content-type')?.split(';')[0] !== mediaType(path)) {
    throw new Error('Storage photo MIME type does not match its path');
  }
  const chunks = [];
  let length = 0;
  for await (const chunk of response.body) {
    length += chunk.length;
    if (length > maxBytes) throw new Error('Photo exceeds the bucket size limit');
    chunks.push(chunk);
  }
  const bytes = Buffer.concat(chunks, length);
  verifyContent(bytes, mediaType(path));
  return bytes;
}

async function backup(listFile, archive) {
  const paths = (await readFile(listFile, 'utf8')).replace(/^\uFEFF/, '').split(/\r?\n/).filter(Boolean);
  if (paths.some(path => !mediaType(path)) || new Set(paths).size !== paths.length) {
    throw new Error('The object list contains an invalid or repeated path');
  }
  const request = await storage();
  await mkdir(archive, { mode: 0o700 });
  const objects = [];
  for (const path of paths.sort()) {
    const bytes = await download(request, path);
    const filename = join(archive, 'objects', path);
    await mkdir(dirname(filename), { recursive: true, mode: 0o700 });
    await writeFile(filename, bytes, { flag: 'wx', mode: 0o600 });
    objects.push({ path, bytes: bytes.length, sha256: sha256(bytes) });
  }
  await writeFile(join(archive, 'manifest.json'), JSON.stringify({ version: 1, bucket, objects }, null, 2) + '\n',
    { flag: 'wx', mode: 0o600 });
  return objects.length;
}

async function readObject(archive, entry) {
  const filename = join(archive, 'objects', entry.path);
  if (await realpath(filename) !== filename) throw new Error('An archive photo is linked to another path');
  if ((await stat(filename)).size !== entry.bytes) throw new Error('An archive photo has the wrong size');
  const bytes = await readFile(filename);
  if (bytes.length !== entry.bytes || sha256(bytes) !== entry.sha256) {
    throw new Error('An archive photo failed its checksum');
  }
  verifyContent(bytes, mediaType(entry.path));
  return bytes;
}

async function verify(archive) {
  const directory = await realpath(archive);
  const manifest = JSON.parse(await readFile(join(directory, 'manifest.json'), 'utf8'));
  if (manifest?.version !== 1 || manifest.bucket !== bucket || !Array.isArray(manifest.objects)) {
    throw new Error('Invalid photo archive manifest');
  }
  const seen = new Set();
  for (const entry of manifest.objects) {
    if (typeof entry?.path !== 'string' || !mediaType(entry.path) || seen.has(entry.path) ||
        !Number.isInteger(entry.bytes) || entry.bytes < 1 || entry.bytes > maxBytes ||
        typeof entry.sha256 !== 'string' || !/^[a-f0-9]{64}$/.test(entry.sha256)) {
      throw new Error('Invalid photo manifest entry');
    }
    seen.add(entry.path);
    await readObject(directory, entry);
  }
  return { directory, objects: manifest.objects };
}

async function restore(archive) {
  const { directory, objects } = await verify(archive);
  const request = await storage();
  const missing = [];
  for (const entry of objects) {
    const existing = await download(request, entry.path, true);
    if (existing === null) missing.push(entry);
    else if (sha256(existing) !== entry.sha256) throw new Error('Destination already has a different photo');
  }
  for (const entry of missing) {
    const bytes = await readObject(directory, entry);
    let uploadStatus;
    try {
      uploadStatus = (await request(entry.path, 'POST', bytes, mediaType(entry.path))).status;
    } catch (error) {
      if (!(error instanceof TypeError) && error?.name !== 'TimeoutError') throw error;
      // The destination might have saved the object before the response was lost.
    }
    const stored = await download(request, entry.path, true);
    if (stored === null || sha256(stored) !== entry.sha256) {
      const result = uploadStatus === undefined ? 'upload response unavailable' : 'upload HTTP ' + uploadStatus;
      throw new Error('Restored photo could not be verified (' + result + ')');
    }
  }
  return { total: objects.length, restored: missing.length };
}

const [command, ...args] = process.argv.slice(2);
try {
  if (command === 'backup' && args.length === 2) {
    console.log('Archived %d photo(s).', await backup(args[0], args[1]));
  } else if (command === 'verify' && args.length === 1) {
    console.log('Verified %d photo(s).', (await verify(args[0])).objects.length);
  } else if (command === 'restore' && args.length === 1) {
    const counts = await restore(args[0]);
    console.log('Verified %d destination photo(s), including %d missing photo(s) restored.', counts.total, counts.restored);
  } else {
    throw new Error('Use backup <object-list> <new-archive-folder>, verify <archive-folder>, or restore <archive-folder>');
  }
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
}
