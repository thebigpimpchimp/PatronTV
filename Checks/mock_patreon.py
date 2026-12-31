"""A stand-in for Patreon with made-up creators and posts, for checking the app in the Simulator."""
import http.server, json, os, sys, urllib.parse
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'www')
BASE = 'http://127.0.0.1:9123'
SESSIONS = {'mock-session-0123456789', 'mock-session-renewed-9876543210'}
CREATORS = [('1', 'Slow Kiln', 'vase', False), ('2', 'Tiny Rail Co', 'station', False), ('3', 'Field Notes Radio', 'marsh', False), ('4', 'North Wall', 'wall', False), ('5', 'Mabel Cooks Late', 'noodles', False), ('6', 'Orbit Club', 'probe', False), ('7', 'Paper Boats', 'boats', False), ('8', 'Low Tide', 'synth', False), ('9', 'Harbour Light', 'light', True), ('10', 'Plate by Plate', 'plate', True)]
SIZE = 4
V, A = 'video_external_file', 'audio_file'
POSTS = [  # id, creator, art, title, type, seconds, date
    ('100', '2', 'station', 'Wiring the harbour station', V, 3128, '2026-12-28'), ('101', '1', 'tiles', 'Glaze tests, batch 14', V, 1296, '2026-12-28'),
    ('102', '5', 'noodles', 'Midnight dan dan noodles', V, 1102, '2026-12-27'), ('103', '6', 'probe', 'How we found the lost probe', 'youtube', None, '2026-12-26'),
    ('104', '7', 'boats', 'Storyboard walkthrough', 'vimeo', None, '2026-12-23'), ('105', '8', 'synth', 'Building a modular voice from scratch', V, 2465, '2026-12-22'),
    ('106', '9', 'light', 'Painting a fog bank', 'broken', 1608, '2026-12-21'), ('107', '3', 'marsh', 'Dawn chorus on the marsh', A, 2892, '2026-12-18'),
    ('108', '1', 'kiln', 'Firing day, start to finish', V, 3855, '2026-12-16'), ('109', '1', 'vase', 'Throwing a two-part vase', V, 2050, '2026-12-12'),
    ('110', '4', 'wall', 'Finding the crux, part 2', V, 4360, '2026-12-09'), ('111', '1', 'mugs', 'Pulling handles for ten mugs', V, 1795, '2026-12-02'),
    ('112', '10', 'plate', 'Painting the blue plates', V, 2850, '2026-11-21'), ('113', '1', 'teapot', 'Spouts that don’t drip', V, 2294, '2026-11-09'),
    ('114', '1', 'tiles', 'A text post that must stay hidden', 'text_only', None, '2026-11-08'), ('120', '3', 'marsh', 'Curlews at low water', A, 1500, '2026-10-02'), ('121', '3', 'light', 'Night walk with owls', V, 5400, '2026-09-12'),
    ('122', '3', 'boats', 'One minute of rain', V, 62, '2026-08-01'), ('123', '3', 'probe', 'Radio telescope visit', V, 2400, '2026-06-20'), ('115', '1', 'tiles', 'A locked post that must stay hidden', 'locked', 60, '2026-11-07')]
# ARCHIVE: a long back catalogue, with 40 text posts in a row that have nothing to play
import datetime
for n in range(120):
    day = (datetime.date(2026, 6, 1) - datetime.timedelta(days=5 * n)).isoformat()
    text = 30 <= n < 70
    POSTS.append((str(200 + n), '1', ['vase', 'kiln', 'mugs', 'teapot'][n % 4], 'The very first firing' if n == 119 else f'Archive {n + 1}', 'text_only' if text else V, None if text else 600 + (n * 397) % 5000, day))
def post(p):
    pid, c, art, title, kind, secs, date = p
    a = {'title': title, 'published_at': date + 'T17:00:00.000+00:00', 'post_type': kind, 'current_user_can_view': kind != 'locked', 'image': {'large_url': f'{BASE}/art/{art}.png'}, 'post_file': None, 'embed': None}
    if kind in (V, A, 'broken', 'locked'):
        a['post_type'] = V if kind != A else A
        a['post_file'] = {'name': 'video' if kind != A else 'episode.mp3', 'url': f'{BASE}/video/master.m3u8?token=x' if kind != 'broken' else f'{BASE}/video/missing.m3u8', 'full_content_duration': secs}
    if kind == 'youtube': a.update(post_type='video_embed', embed={'url': 'https://www.youtube.com/watch?v=dQw4w9WgXcQ', 'provider': 'YouTube'})
    if kind == 'vimeo': a.update(post_type='video_embed', embed={'url': 'https://vimeo.com/1/2', 'provider': 'Vimeo'})
    return {'type': 'post', 'id': pid, 'attributes': a, 'relationships': {'campaign': {'data': {'type': 'campaign', 'id': c}}}}
def campaign(c): return {'type': 'campaign', 'id': c[0], 'attributes': {'name': c[1], 'url': BASE, 'avatar_photo_image_urls': {'default': f'{BASE}/art/avatar-{c[2]}.png'}}}
class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'
    def log_message(self, f, *a): print(self.command, urllib.parse.unquote(self.path)[:160], a[1] if len(a) > 1 else '', flush=True)
    def reply(self, status, body, kind='application/vnd.api+json', headers=()):
        body = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(status); self.send_header('Content-Type', kind); self.send_header('Content-Length', str(len(body)))
        for h in headers: self.send_header(*h)
        self.end_headers(); self.wfile.write(body)
    def error(self, status, name, detail): self.reply(status, {'errors': [{'code_name': name, 'title': name, 'detail': detail, 'status': str(status)}]})
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers['Content-Length'])) or b'{}')
        a = body['data']['attributes']
        if a['password'] != 'correct horse': return self.error(401, 'Unauthorized', 'Incorrect email or password.')
        if 'two_factor_code' not in a: return self.error(401, 'TwoFactorRequired', 'Two-factor code required.')
        if a['two_factor_code'] != '123456': return self.error(401, 'TwoFactorInvalid', 'That two-factor code is incorrect.')
        self.reply(200, {'data': {'type': 'user', 'id': '7'}}, headers=[('Set-Cookie', 'session_id=mock-session-0123456789; Path=/; HttpOnly; Max-Age=7776000'), ('Set-Cookie', 'patreon_device_id=device-1; Path=/; Max-Age=7776000')])
    def do_GET(self):
        url = urllib.parse.urlparse(self.path); q = dict(urllib.parse.parse_qsl(url.query))
        if url.path.startswith(('/art/', '/video/')):
            f = os.path.join(ROOT, url.path.lstrip('/'))
            if '/video/' in url.path and self.headers.get('Referer') != 'https://www.patreon.com/': print('NO REFERER', url.path, flush=True); return self.reply(403, b'', 'text/plain')
            if not os.path.exists(f): return self.reply(404, b'', 'text/plain')
            kind = {'png': 'image/png', 'm3u8': 'application/vnd.apple.mpegurl', 'ts': 'video/mp2t'}[f.rsplit('.', 1)[1]]
            return self.reply(200, open(f, 'rb').read(), kind)
        cookies = dict(c.split('=', 1) for c in (self.headers.get('Cookie') or '').split('; ') if '=' in c)
        flag = '/tmp/mock-signed-out'
        if os.path.exists(flag):
            left = int(open(flag).read() or 0)
            if left > 0: open(flag, 'w').write(str(left - 1)); return self.error(401, 'Unauthorized', 'Unauthorized')
        if cookies.get('session_id') not in SESSIONS: return self.error(401, 'Unauthorized', 'Unauthorized')
        by_id = {c[0]: campaign(c) for c in CREATORS}
        if url.path == '/api/current_user':
            inc = []
            if 'active_memberships' in q.get('include', ''):
                for c in CREATORS: inc += [{'type': 'member', 'id': 'm' + c[0], 'attributes': {'is_free_member': c[3]}, 'relationships': {'campaign': {'data': {'type': 'campaign', 'id': c[0]}}}}, by_id[c[0]]]
                inc.append({'type': 'campaign', 'id': '999', 'attributes': {'name': 'The user’s own page, must stay hidden'}})
            return self.reply(200, {'data': {'type': 'user', 'id': '7', 'attributes': {'full_name': 'Sam Example'}}, 'included': inc}, headers=[('Set-Cookie', 'session_id=mock-session-renewed-9876543210; Path=/; HttpOnly; Max-Age=7776000')])
        if url.path == '/api/search':
            return self.reply(200, {'data': [{'type': 'campaign-document', 'id': 'campaign_' + c[0], 'attributes': {'name': c[1], 'avatar_photo_url': f'{BASE}/art/avatar-{c[2]}.png'}} for c in CREATORS if q['q'].lower() in c[1].lower()]})
        if url.path in ('/api/stream', '/api/posts'):
            items = [p for p in POSTS if ('filter[campaign_id]' not in q or p[1] == q['filter[campaign_id]']) and q.get('filter[search_query]', '').lower() in p[3].lower()]
            if q.get('sort') == 'published_at' and q.get('filter[campaign_id]') != '3': items = items[::-1]
            import time; time.sleep(0.4)
            start = int(q.get('page[cursor]') or 0); page = items[start:start + SIZE]
            meta = {'pagination': {'cursors': {'next': str(start + SIZE) if start + SIZE < len(items) else None}}}
            return self.reply(200, {'data': [post(p) for p in page], 'included': list({p[1]: by_id[p[1]] for p in page}.values()), 'meta': meta})
        if url.path.startswith('/api/posts/'):
            p = next((p for p in POSTS if p[0] == url.path.rsplit('/', 1)[1]), None)
            if p: return self.reply(200, {'data': post(p), 'included': [by_id[p[1]]]})
        self.error(404, 'NotFound', 'Not found')
http.server.ThreadingHTTPServer(('127.0.0.1', 9123), Handler).serve_forever()
