"""Local preview: python3 serve.py, then http://127.0.0.1:8791/ (or /A-CPU.dc.html, or /sheet/A-CPU,A-CPU-Dark)."""
import http.server, json, os, re
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.environ.get('OUT') or os.path.join(HERE, 'out')
INJECT = {}  # first path part -> function that changes the page; used by check.py

class Handler(http.server.SimpleHTTPRequestHandler):
    def do_GET(self):
        parts = self.path.split('?')[0].strip('/').split('/')
        name, kind = os.path.basename(parts[-1]), 'text/html; charset=utf-8'
        try:
            if name == 'support.js':
                body, kind = open(f'{HERE}/preview.js', encoding='utf8').read(), 'text/javascript'
            elif parts[0] in ('', 'sheet'):
                m = json.load(open(f'{HERE}/boards.json'))
                names = [n for n in parts[1].split(',') if n in m] if len(parts) > 1 else list(m)
                body = '<body style="margin:0;background:#777;display:flex;gap:12px;flex-wrap:wrap;padding:8px">' + ''.join(
                    f'<iframe title="{n}" src="/{n}.dc.html" style="border:0;border-radius:18px;width:{m[n]["w"]}px;height:{m[n]["h"]}px"></iframe>' for n in names)
            else:
                body = open(f'{OUT}/{name}', encoding='utf8').read()
                body = INJECT.get(parts[0], lambda b: b)(body)
        except (OSError, KeyError):
            return self.send_error(404)
        self.send_response(200); self.send_header('Content-Type', kind); self.send_header('Cache-Control', 'no-store'); self.end_headers()
        self.wfile.write(body.encode())
    def log_message(self, *a): pass

def server(port): return http.server.ThreadingHTTPServer(('127.0.0.1', port), Handler)
if __name__ == '__main__': server(8791).serve_forever()
