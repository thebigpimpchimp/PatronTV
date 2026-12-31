// Plays the part of a phone that scanned the code: uses the page's own encryption, exactly as served by the TV.
import fs from 'node:fs';
const link = new URL(fs.readFileSync('/tmp/link.txt', 'utf8'));
const page = await (await fetch(link.origin + '/')).text();
const Seal = new Function(page.match(/const Seal = [\s\S]*?\n\}\)\(\);/)[0] + '; return Seal;')();
const key = Buffer.from(new URLSearchParams(link.hash.slice(1)).get('k'), 'base64url');
const box = (m) => Buffer.from(Seal(key, crypto.getRandomValues(new Uint8Array(12)), new TextEncoder().encode(JSON.stringify(m)))).toString('base64');
const post = async (body) => { const r = await fetch(link.origin + '/submit', { method: 'POST', body }); return [r.status, r.ok ? await r.json() : null]; };
let failed = false;
const expect = (name, got, status, state) => { const ok = got[0] === status && (state === undefined || got[1]?.state === state); failed ||= !ok; console.log(ok ? 'PASS' : 'FAIL', name, JSON.stringify(got)); };
const step = process.argv[2];
if (step === 'start') {
  expect('page is served', [page.includes('Sign in to Patreon') ? 200 : 0], 200);
  expect('other paths are refused', [(await fetch(link.origin + '/secrets')).status], 404);
  const wrong = box({ kind: 'password', email: 'sam@example.com', password: 'nope' });
  expect('wrong password', await post(wrong), 200, 'credentials');
  expect('replayed message', await post(wrong), 403);
  expect('message without the key', await post(Buffer.alloc(80, 7).toString('base64')), 403);
  expect('fake session', await post(box({ kind: 'session', session_id: 'not-a-real-session-000' })), 200, 'credentials');
  expect('right password asks for a code', await post(box({ kind: 'password', email: 'sam@example.com', password: 'correct horse' })), 200, 'code');
} else {
  expect('wrong code', await post(box({ kind: 'code', code: '000000' })), 200, 'code');
  expect('right code', await post(box({ kind: 'code', code: '123 456' })), 200, 'done');
}
process.exit(failed ? 1 : 0);
