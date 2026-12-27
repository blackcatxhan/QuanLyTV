"""Quản lý TV: a window to control an Android TV over ADB on the home network.

    python src\\app.py                  # opens the window
    python src\\app.py --no-window      # prints the address instead

It serves one page on 127.0.0.1, opens it as an app window in Microsoft Edge (or the default browser) and
quits when the window is closed. What may be removed or switched off is decided in remote.py and tvops.py.
Port 5555 is plaintext: home network only, and switch debugging off on the TV when you are done.
"""
import json
import os
import re
import secrets
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, unquote, urlsplit

HERE = getattr(sys, '_MEIPASS', os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, HERE)
import device as adb_device  # noqa: E402
import extras  # noqa: E402
import remote  # noqa: E402
import tvops  # noqa: E402

UI = os.path.join(HERE, 'ui')
STATIC = {'/style.css': 'text/css', '/app.js': 'text/javascript'}
PRIVATE_IP = re.compile(r'(10|192\.168|172\.(1[6-9]|2\d|3[01]))(\.\d{1,3}){2,3}')
MAX_UPLOAD = 2 * 1024 ** 3
OUTPUT = os.path.join(os.path.expanduser('~'), 'Downloads', 'QuanLyTV')


def pc_name(name):
    """A name from the TV, made safe for a Windows file."""
    return re.sub(r'[<>:"/\\|?*\x00-\x1f]', '_', name).strip('. ') or 'tep'


def free_path(*parts):
    """A path under OUTPUT that does not overwrite an earlier file."""
    path = os.path.join(OUTPUT, *map(pc_name, parts))
    os.makedirs(os.path.dirname(path), exist_ok=True)
    stem, ext = os.path.splitext(path)
    n = 2
    while os.path.exists(path):
        path, n = f'{stem} ({n}){ext}', n + 1
    return path


class Session:
    """The one TV this window is talking to, and everything the page shows about it."""

    def __init__(self):
        self.lock = threading.RLock()          # one ADB conversation at a time
        self.changed = threading.Condition()   # wakes the pages that are listening
        self.version = 0
        self.device = None
        self.host = ''
        self.info = {}
        self.apps = []
        self.found = []
        self.scanning = False
        self.connecting = False
        self.error = ''
        self.job = None
        self.done_bytes = 0
        self.details = {}        # package -> real name, version, icon
        self.sleep_at = 0
        self.timer = None

    def publish(self):
        with self.changed:
            self.version += 1
            self.changed.notify_all()

    def state(self):
        return {'host': self.host, 'connected': self.device is not None, 'connecting': self.connecting,
                'scanning': self.scanning, 'found': self.found, 'info': self.info, 'apps': self.apps,
                'job': self.job, 'error': self.error, 'output': OUTPUT, 'details': self.details,
                'sleep_at': self.sleep_at, 'saved': self.known()}

    def known(self):
        """TVs connected before: {serial: {host, model}}."""
        try:
            with open(remote.SAVED, encoding='utf-8') as f:
                return json.load(f).get('tvs', {})
        except (OSError, ValueError, AttributeError):
            return {}

    def remember(self, host):
        serial = self.tv('getprop ro.serialno').strip() or host
        tvs = self.known()
        tvs[serial] = {'host': host, 'model': self.info.get('model', '')}
        os.makedirs(adb_device.HOME_DIR, exist_ok=True)
        with open(remote.SAVED, 'w', encoding='utf-8') as f:
            json.dump({'host': host, 'serial': serial, 'tvs': tvs}, f)

    def reconnect(self, host):
        """Connect to the saved TV; if its address changed, look for the same serial number."""
        self.connect(host)
        if self.device is not None:
            return
        try:
            with open(remote.SAVED, encoding='utf-8') as f:
                serial = json.load(f)['serial']
        except (OSError, ValueError, KeyError):
            return
        self.scan()
        for other in self.found:
            if other == host:
                continue
            self.connect(other)
            if self.device is not None:
                if self.tv('getprop ro.serialno').strip() == serial:
                    return
                self.drop('')

    def drop(self, reason):
        if self.device is not None:
            try:
                self.device.close()
            except Exception:
                pass
        self.device, self.info, self.apps, self.error = None, {}, [], reason
        self.publish()

    def adb(self, work):
        """Run `work(device)` alone; a broken connection is dropped and reported."""
        with self.lock:
            if self.device is None:
                raise remote.Failed('Chưa kết nối TV.')
            try:
                return work(self.device)
            except OSError as e:
                if getattr(e, 'filename', None):   # a file on this PC, not the connection
                    raise remote.Failed(f'Không đọc hoặc ghi được tệp trên máy tính ({e.strerror}).')
                self.drop('Mất kết nối với TV.')
                raise remote.Failed('Mất kết nối với TV.')
            except Exception as e:
                self.drop('Mất kết nối với TV.')
                raise remote.Failed(f'Mất kết nối với TV ({type(e).__name__}).')

    def tv(self, *args):
        """What remote.py and tvops.py call: ('--push', local, remote) or one shell line."""
        if args[0] == '--push':
            self.push(args[1], args[2])
            return ''
        return self.adb(lambda d: d.shell(args[0], transport_timeout_s=600.0, read_timeout_s=600.0))

    def push(self, local, target):
        self.done_bytes = 0
        self.adb(lambda d: d.push(local, target, progress_callback=self.progress,
                                  transport_timeout_s=600.0, read_timeout_s=600.0))

    def pull(self, source, local):
        self.done_bytes = 0
        self.adb(lambda d: d.pull(source, local, progress_callback=self.progress,
                                  transport_timeout_s=600.0, read_timeout_s=600.0))

    def screenshot(self):
        data = self.adb(lambda d: d.exec_out('screencap -p', decode=False, read_timeout_s=60.0))
        start = data.find(b'\x89PNG\r\n')      # some TVs print driver warnings ahead of the picture
        if start < 0:
            raise remote.Failed('Không chụp được. TV hình, HDMI và vài ứng dụng phim chặn chụp màn hình.')
        return data[start:]

    def progress(self, path, block, total):
        self.done_bytes += block               # the library reports each block, not the running total
        percent = min(100, self.done_bytes * 100 // total) if total > 0 else 0
        if self.job and percent != self.job.get('percent'):
            self.job['percent'] = percent
            if self.job['kind'] == 'install' and percent == 100:
                self.job['stage'] = 'install'
            self.publish()

    def connect(self, host):
        if not PRIVATE_IP.fullmatch(host):
            raise remote.Refused('Hãy nhập địa chỉ IP trong mạng nhà, ví dụ 192.168.1.50.')
        with self.lock:
            self.drop('')
            self.host, self.connecting = host, True
            self.publish()
            try:
                self.device = adb_device.open_device(host)
                self.refresh()
                self.remember(host)
            except Exception as e:
                self.drop(f'Không kết nối được {host}. TV đã bật, đã bật gỡ lỗi mạng và bấm Cho phép chưa? '
                          f'({type(e).__name__})')
            finally:
                self.connecting = False
                self.publish()

    def refresh(self, with_apps=True):
        with self.lock:
            info = tvops.status(self.tv)
            apps = tvops.apps(self.tv) if with_apps else self.apps
            if (info, apps) != (self.info, self.apps):
                self.info, self.apps = info, apps
                self.publish()
            unknown = [a['package'] for a in self.apps if a['package'] not in self.details]
            if unknown:
                found = extras.app_details(self.tv, unknown)
                # Also remember the ones the TV could not describe, so they are not asked about again.
                self.details.update({p: found.get(p, {}) for p in unknown})
                self.publish()

    def scan(self):
        if self.scanning:
            return
        self.scanning, self.found = True, []
        self.publish()
        try:
            self.found = remote.scan(remote.local_prefixes())
        finally:
            self.scanning = False
            self.publish()

    def run_job(self, kind, name, work):
        self.job = {'kind': kind, 'name': name, 'state': 'running', 'percent': 0, 'stage': 'push', 'message': ''}
        self.publish()
        try:
            self.job['message'] = work() or ''
            self.job['state'] = 'done'
        except (remote.Refused, remote.Failed) as e:
            self.job.update(state='error', message=str(e))
        except OSError as e:
            self.job.update(state='error', message=f'Lỗi tệp trên máy tính: {e.strerror}')
        self.publish()
        if self.device is not None:
            try:
                self.refresh()
            except remote.Failed:
                pass

    # --- long jobs ---------------------------------------------------------------------------

    def install_file(self, path, name, check_suffix=True):
        def work():
            self.details = {}                      # an update may change a name or an icon
            remote.install(self.tv, path, check_suffix=check_suffix)
        self.run_job('install', name, work)

    def upload_file(self, path, name, folder):
        def work():
            target = tvops.safe_child(folder, name)
            self.push(path, target)
            return f'Đã chép vào {target}'
        self.run_job('upload', name, work)

    def download(self, source):
        def work():
            clean = tvops.safe_path(source)
            local = free_path(os.path.basename(clean))
            self.pull(clean, local)
            return f'Đã lưu {local}'
        self.run_job('download', os.path.basename(str(source)), work)

    def backup(self, package):
        def work():
            paths = tvops.apk_paths(self.tv, package)
            folder = os.path.dirname(free_path('APK', package, 'base.apk'))
            for path in paths:
                self.pull(path, free_path('APK', package, path.rsplit('/', 1)[-1]))
            return f'Đã lưu {len(paths)} tệp APK vào {folder}'
        self.run_job('backup', package, work)

    def record(self, seconds):
        def work():
            length = max(3, min(60, int(seconds)))
            temp = '/data/local/tmp/cyt-record.mp4'
            self.tv(f'screenrecord --time-limit {length} --bit-rate 6000000 {temp}')
            if not self.tv(f'[ -s {temp} ] && echo yes').strip():
                raise remote.Failed('TV không quay được màn hình.')
            local = free_path(time.strftime('quay-%Y%m%d-%H%M%S.mp4'))
            try:
                self.pull(temp, local)
            finally:
                self.tv(f'rm -f {temp}')
            return f'Đã lưu {local}'
        self.run_job('record', f'{seconds} giây', work)

    def uninstall(self, package):
        def work():
            remote.uninstall(self.tv, package)
        self.run_job('uninstall', package, work)

    def step(self, percent):
        if self.job and percent != self.job.get('percent'):
            self.job['percent'] = percent
            self.publish()

    def install_url(self, url):
        def work():
            with tempfile.TemporaryDirectory(prefix='cyt-url-') as temp:
                path = os.path.join(temp, 'download.apk')
                self.job['stage'] = 'fetch'
                extras.fetch_apk(url, path, self.step)
                self.job.update(stage='push', percent=0)
                self.details = {}
                remote.install(self.tv, path)
        self.run_job('install', url.rsplit('/', 1)[-1][:80] or url[:80], work)

    def theme(self, name):
        def work():
            if name:
                extras.apply_theme(self.tv, name, self.step)
                return f'Đã áp dụng {name}'
            extras.reset_theme(self.tv)
            return 'Đã về giao diện gốc'
        self.run_job('theme', name or 'mặc định', work)

    def sleep_timer(self, minutes):
        if not str(minutes).isdigit() or int(minutes) > 600:
            raise remote.Refused('Số phút không hợp lệ.')
        if self.timer:
            self.timer.cancel()
        self.timer, self.sleep_at = None, 0
        if int(minutes):
            self.sleep_at = int(time.time()) + int(minutes) * 60
            self.timer = threading.Timer(int(minutes) * 60, self.sleep_now)
            self.timer.daemon = True
            self.timer.start()
        self.publish()

    def sleep_now(self):
        self.sleep_at = 0
        try:
            tvops.key(self.tv, 'sleep')
        except (remote.Failed, remote.Refused):
            self.error = 'Hẹn giờ không gửi được lệnh ngủ tới TV.'
        self.publish()

    def save_screenshot(self):
        data = self.screenshot()
        local = free_path(time.strftime('man-hinh-%Y%m%d-%H%M%S.png'))
        with open(local, 'wb') as f:
            f.write(data)
        return local

    # --- quick actions, answered directly ----------------------------------------------------

    def act(self, name, body):
        def text(key):
            return str(body.get(key, ''))
        actions = {
            'key': lambda: tvops.key(self.tv, text('key')),
            'text': lambda: tvops.type_text(self.tv, text('text')),
            'url': lambda: tvops.open_url(self.tv, text('url')),
            'launch': lambda: tvops.launch(self.tv, text('package')),
            'stop': lambda: tvops.force_stop(self.tv, text('package')),
            'clear': lambda: tvops.clear_data(self.tv, text('package')),
            'disable': lambda: tvops.disable(self.tv, text('package')),
            'enable': lambda: tvops.enable(self.tv, text('package')),
            'disabled': lambda: tvops.disabled(self.tv),
            'files': lambda: tvops.list_dir(self.tv, text('path')),
            'mkdir': lambda: tvops.make_dir(self.tv, text('path'), text('name')),
            'delete': lambda: tvops.delete(self.tv, text('path')),
            'reboot': lambda: tvops.reboot(self.tv),
            'freeram': lambda: tvops.free_memory(self.tv),
            'screen': lambda: tvops.open_screen(self.tv, text('name')),
            'log': lambda: tvops.log(self.tv),
            'savescreen': self.save_screenshot,
            'reveal': self.reveal,
            'disconnect': lambda: self.drop(''),
            'usage': lambda: extras.usage(self.tv),
            'settings': lambda: extras.settings(self.tv),
            'volume': lambda: extras.set_volume(self.tv, text('value')),
            'timeout': lambda: extras.set_timeout(self.tv, text('value')),
            'dns': lambda: extras.set_dns(self.tv, text('mode'), text('host')),
            'tap': lambda: extras.tap(self.tv, self.info.get('screen'), body.get('x'), body.get('y'),
                                      body.get('x2'), body.get('y2')),
            'themes': extras.themes,
            'dock': lambda: extras.read_config(self.tv).get('dock_apps', []),
            'setdock': lambda: extras.set_dock(self.tv, body.get('apps')),
            'timer': lambda: self.sleep_timer(text('minutes')),
        }
        if name not in actions:
            return None
        result = actions[name]()
        if name in ('clear', 'disable', 'enable', 'launch', 'stop', 'freeram'):
            self.refresh()
        return {'result': result}

    def reveal(self):
        os.makedirs(OUTPUT, exist_ok=True)
        os.startfile(OUTPUT)

    def busy(self):
        return bool(self.job and self.job['state'] == 'running')

    def watch(self, seconds=3.0):
        turn = 0
        while True:
            time.sleep(seconds)
            turn += 1
            if self.device is None or self.busy():
                continue
            try:
                self.refresh(with_apps=turn % 4 == 0)
            except (remote.Failed, remote.Refused):
                pass


def background(target, *args):
    threading.Thread(target=target, args=args, daemon=True).start()


def serve(session, token, port=0):
    listeners = {'count': 0, 'seen': False, 'left': 0.0}
    job_slot = threading.Lock()

    class Handler(BaseHTTPRequestHandler):
        # Keep-alive: closing after every answer (HTTP/1.0) made some Windows PCs reset the connection
        # before the page had read it.
        protocol_version = 'HTTP/1.1'

        def log_message(self, *args):
            pass

        def ours(self):
            """This address only, so another site cannot reach us through DNS rebinding."""
            return self.headers.get('Host') == f'127.0.0.1:{self.server.server_port}'

        def allowed(self):
            query = parse_qs(urlsplit(self.path).query)
            given = self.headers.get('X-Token') or query.get('t', [''])[0]
            return self.ours() and secrets.compare_digest(given.encode(), token.encode())

        def answer(self, code, body=b'', kind='application/json'):
            self.send_response(code)
            self.send_header('Content-Type', kind if kind.startswith('image/') else kind + '; charset=utf-8')
            self.send_header('Content-Length', str(len(body)))
            self.send_header('Cache-Control', 'no-store')
            self.end_headers()
            self.wfile.write(body)

        def fail(self, code, message):
            self.answer(code, json.dumps({'error': message}).encode())

        def drain(self, size):
            """Read a refused body away, or Windows resets the connection before the answer arrives."""
            while 0 < size <= MAX_UPLOAD:
                chunk = self.rfile.read(min(size, 1 << 20))
                if not chunk:
                    break
                size -= len(chunk)

        def do_GET(self):
            path = urlsplit(self.path).path
            if path in STATIC and self.ours():     # the page's own files hold nothing secret
                return self.file(path[1:], STATIC[path])
            if not self.allowed():
                return self.answer(403)
            if path == '/':
                return self.file('index.html', 'text/html')
            if path == '/events':
                return self.events()
            if path == '/theme.jpg':
                name = parse_qs(urlsplit(self.path).query).get('name', [''])[0]
                try:
                    with open(os.path.join(extras.theme_folder(name), 'screenshot.jpg'), 'rb') as f:
                        return self.answer(200, f.read(), 'image/jpeg')
                except (remote.Refused, OSError):
                    return self.answer(404)
            if path == '/screen.png':
                try:
                    return self.answer(200, session.screenshot(), 'image/png')
                except remote.Failed as e:
                    return self.fail(503, str(e))
            self.answer(404)

        def file(self, name, kind):
            with open(os.path.join(UI, name), 'rb') as f:
                self.answer(200, f.read(), kind)

        def events(self):
            self.send_response(200)
            self.send_header('Content-Type', 'text/event-stream')
            self.send_header('Cache-Control', 'no-store')
            self.send_header('Connection', 'close')
            self.end_headers()
            listeners['count'] += 1
            listeners['seen'] = True
            sent = -1
            try:
                while True:
                    with session.changed:
                        if session.version == sent:
                            session.changed.wait(2.0)
                        sent, data = session.version, json.dumps(session.state())
                    self.wfile.write(f'data: {data}\n\n'.encode())
                    self.wfile.flush()
            except OSError:
                pass
            finally:
                listeners['count'] -= 1
                listeners['left'] = time.monotonic()

        def do_POST(self):
            size = int(self.headers.get('Content-Length') or 0)
            if not self.allowed():
                self.drain(size)
                return self.answer(403)
            path = urlsplit(self.path).path
            try:
                if path in ('/api/install', '/api/upload'):
                    return self.upload(path, size)
                body = json.loads(self.rfile.read(min(size, 16384)) or b'{}')
                name = path[len('/api/'):]
                if name == 'scan':
                    background(session.scan)
                elif name == 'connect':
                    host = str(body.get('host', '')).strip()
                    if not PRIVATE_IP.fullmatch(host):
                        raise remote.Refused('Hãy nhập địa chỉ IP trong mạng nhà, ví dụ 192.168.1.50.')
                    background(session.connect, host)
                elif name in ('uninstall', 'download', 'backup', 'record', 'install_url', 'theme'):
                    field = {'uninstall': 'package', 'download': 'path', 'backup': 'package', 'record': 'seconds',
                             'install_url': 'url', 'theme': 'name'}
                    value = str(body.get(field[name], ''))
                    if name == 'install_url':
                        extras.check_url(value)
                    if name == 'theme' and value:
                        extras.theme_folder(value)
                    if name == 'record' and not value.isdigit():
                        raise remote.Refused('Thời lượng không hợp lệ.')
                    self.start_job(getattr(session, name), value)
                else:
                    result = session.act(name, body)
                    if result is None:
                        return self.answer(404)
                    return self.answer(200, json.dumps(result).encode())
                self.answer(202, b'{}')
            except remote.Refused as e:
                self.fail(400, str(e))
            except remote.Failed as e:
                self.fail(502, str(e))
            except ValueError:
                self.fail(400, 'Yêu cầu không hợp lệ.')

        def start_job(self, target, *args, cleanup=None):
            if not job_slot.acquire(blocking=False):
                raise remote.Refused('Đang làm việc khác, chờ xong đã.')

            def run():
                try:
                    target(*args)
                finally:
                    job_slot.release()
                    if cleanup:
                        shutil.rmtree(cleanup, ignore_errors=True)
            background(run)

        def upload(self, path, size):
            name = os.path.basename(unquote(self.headers.get('X-Name', '')))
            folder_on_tv = unquote(self.headers.get('X-Dir', ''))
            install = path == '/api/install'
            if (not name or (install and not name.lower().endswith('.apk')) or not 0 <= size <= MAX_UPLOAD
                    or session.device is None):
                self.close_connection = True
                self.drain(size)
                raise remote.Refused('Cần kết nối TV và chọn tệp hợp lệ (cài ứng dụng thì phải là .apk).')
            temp = tempfile.mkdtemp(prefix='cyt-up-')
            local = os.path.join(temp, 'upload.apk' if install else 'upload.bin')
            try:
                with open(local, 'wb') as f:
                    while size:
                        chunk = self.rfile.read(min(size, 1 << 20))
                        if not chunk:
                            raise remote.Refused('Tải tệp bị ngắt giữa chừng.')
                        f.write(chunk)
                        size -= len(chunk)
                if install:
                    self.start_job(session.install_file, local, name, cleanup=temp)
                else:
                    tvops.safe_child(folder_on_tv, name)
                    self.start_job(session.upload_file, local, name, folder_on_tv, cleanup=temp)
            except remote.Refused:
                shutil.rmtree(temp, ignore_errors=True)
                raise
            self.answer(202, b'{}')

    server = ThreadingHTTPServer(('127.0.0.1', port), Handler)
    server.daemon_threads = True
    server.listeners = listeners
    return server


def open_window(url):
    for base in (os.environ.get('ProgramFiles(x86)'), os.environ.get('ProgramFiles')):
        edge = os.path.join(base or '', 'Microsoft', 'Edge', 'Application', 'msedge.exe')
        if base and os.path.exists(edge):
            subprocess.Popen([edge, f'--app={url}', '--window-size=1280,820'])
            return
    webbrowser.open(url)


def main(argv):
    if argv[:1] in (['-h'], ['--help']):
        print(__doc__)
        return 0
    if argv and argv != ['--no-window']:
        print('usage: app.py [--no-window]', file=sys.stderr)
        return 2
    session = Session()
    token = secrets.token_urlsafe(24)
    server = serve(session, token)
    url = f'http://127.0.0.1:{server.server_port}/?t={token}'
    background(server.serve_forever)
    background(session.watch)
    try:
        session.host = remote.saved_host()
        background(session.reconnect, session.host)
    except remote.Refused:
        background(session.scan)
    if argv:
        print(url, flush=True)
    else:
        open_window(url)
    started = time.monotonic()
    try:
        while True:
            time.sleep(1)
            seen, now = server.listeners['seen'], time.monotonic()
            closed = not argv and seen and not server.listeners['count'] and now - server.listeners['left'] > 8
            never_opened = not seen and not argv and now - started > 120
            if (closed or never_opened) and not session.busy():
                return 0
    except KeyboardInterrupt:
        return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
