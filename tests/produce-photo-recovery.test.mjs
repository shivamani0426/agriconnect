import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { mkdtemp, readFile, realpath, rm, writeFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { once } from 'node:events';
import { promisify } from 'node:util';
import { fileURLToPath } from 'node:url';
import test from 'node:test';

const script = fileURLToPath(new URL('../scripts/produce-photo-recovery.mjs', import.meta.url));
const runFile = promisify(execFile);
const bucket = 'v2-produce-photos';
const objectPrefix = '/storage/v1/object/' + bucket + '/';
const farm = 'd1000000-0000-4000-8000-000000000001';
const first = farm + '/d1000000-0000-4000-8000-000000000002.png';
const second = farm + '/d1000000-0000-4000-8000-000000000003.png';
const photo = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2eoAAAAASUVORK5CYII=', 'base64');

test('crop photo backup and restore verify bytes and preserve existing objects', async () => {
  const root = await realpath(tmpdir());
  const directory = await mkdtemp(join(root, 'agri-photo-recovery-'));
  const archive = join(directory, 'archive');
  const list = join(directory, 'paths.txt');
  const stored = new Map([[first, photo], [second, photo]]);
  let publicBucket = false;
  let writes = 0;
  let interruptedRead = false;
  let droppedUploadResponse = false;
  const errors = [];
  const server = createServer(async (request, response) => {
    try {
      assert.equal(request.headers.apikey, 'sb_secret_synthetic_storage');
      assert.equal(request.headers.authorization, undefined);
      if (request.url === '/storage/v1/bucket/' + bucket) {
        response.setHeader('Content-Type', 'application/json');
        response.end(JSON.stringify({ id: bucket, public: publicBucket }));
        return;
      }
      assert.ok(request.url.startsWith(objectPrefix));
      const path = request.url.slice(objectPrefix.length);
      assert.ok([first, second].includes(path));
      if (request.method === 'POST') {
        assert.equal(request.headers['x-upsert'], 'false');
        assert.equal(request.headers['content-type'], 'image/png');
        assert.equal(stored.has(path), false);
        const chunks = [];
        for await (const chunk of request) chunks.push(chunk);
        stored.set(path, Buffer.concat(chunks));
        writes++;
        if (droppedUploadResponse && path === first) {
          droppedUploadResponse = false;
          response.destroy();
          return;
        }
        response.statusCode = 201;
        response.end('{}');
      } else if (stored.has(path)) {
        assert.equal(request.method, 'GET');
        if (interruptedRead && path === second) {
          interruptedRead = false;
          response.destroy();
          return;
        }
        response.setHeader('Content-Type', 'image/png');
        response.end(stored.get(path));
      } else {
        response.statusCode = path === first ? 404 : 400;
        response.setHeader('Content-Type', 'application/json');
        response.end('{"statusCode":"404"}');
      }
    } catch (error) {
      errors.push(error);
      response.statusCode = 500;
      response.end();
    }
  });
  try {
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    const env = {
      ...process.env,
      AGRI_STORAGE_URL: 'http://127.0.0.1:' + server.address().port,
      AGRI_STORAGE_KEY: 'sb_secret_synthetic_storage'
    };
    const run = (...args) => runFile(process.execPath, [script, ...args], { env });
    await writeFile(list, '\uFEFF' + second + '\r\n' + first + '\r\n');
    interruptedRead = true;
    assert.match((await run('backup', list, archive)).stdout, /Archived 2 photo/);
    assert.match((await run('verify', archive)).stdout, /Verified 2 photo/);
    const manifest = JSON.parse(await readFile(join(archive, 'manifest.json'), 'utf8'));
    assert.deepEqual(manifest.objects.map(entry => entry.path), [first, second]);

    stored.clear();
    const damaged = Buffer.from(photo);
    damaged[damaged.length - 1] ^= 1;
    const archivedFile = join(archive, 'objects', second);
    await writeFile(archivedFile, damaged);
    await assert.rejects(run('restore', archive), /failed its checksum/);
    assert.equal(writes, 0);
    await writeFile(archivedFile, photo);

    stored.set(second, damaged);
    await assert.rejects(run('restore', archive), /already has a different photo/);
    assert.equal(writes, 0);
    stored.clear();
    publicBucket = true;
    await assert.rejects(run('restore', archive), /private produce photo bucket is unavailable/);
    assert.equal(writes, 0);
    publicBucket = false;

    droppedUploadResponse = true;
    assert.match((await run('restore', archive)).stdout, /including 2 missing photo/);
    assert.deepEqual(stored, new Map([[first, photo], [second, photo]]));
    assert.match((await run('restore', archive)).stdout, /including 0 missing photo/);
    assert.equal(writes, 2);
    assert.deepEqual(errors, []);
  } finally {
    server.close();
    const resolved = await realpath(directory);
    assert.equal(dirname(resolved), root);
    assert.equal(resolved, directory);
    await rm(resolved, { recursive: true, force: true });
  }
});
