"""The second set of features: real app names and sizes, TV settings, launcher themes and dock, taps,
and fetching an APK from a link. Same rule as tvops.py: check first, quote everything."""
import base64
import json
import os
import re
import shlex
import sys
import tempfile
import urllib.request
import uuid

import remote
import tvops
from remote import Failed, Refused

HERE = getattr(sys, '_MEIPASS', os.path.dirname(os.path.abspath(__file__)))
HELPER = os.path.join(HERE, 'helper', 'info.dex')
THEMES = os.path.join(HERE, 'themes') if hasattr(sys, '_MEIPASS') else os.path.join(os.path.dirname(HERE), 'themes')
HELPER_ON_TV = '/data/local/tmp/cyt-info.dex'
LAUNCHER_DIR = f'/sdcard/Android/data/{remote.LAUNCHER}/files'
LAUNCHER_URI = f'content://{remote.LAUNCHER}.theme'
STAGE = '/data/local/tmp/cyt-theme'
DNS_HOST = re.compile(r'[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+')
PERSONAL = ('dock_apps', 'columns')           # the person's own layout, kept across a change of look
TIMEOUTS = (60000, 300000, 900000, 1800000, 3600000, 2147483647)


# --- apps ------------------------------------------------------------------------------------

def app_details(tv, packages):
    """{package: {label, version, icon}} read by the helper that runs on the TV."""
    names = [tvops.check_package(p) for p in packages]
    if not names or not os.path.isfile(HELPER):
        return {}
    tv('--push', HELPER, HELPER_ON_TV)
    out = tv(f'CLASSPATH={HELPER_ON_TV} app_process /system/bin Info {" ".join(names)} 2>/dev/null')
    return parse_details(out)


def parse_details(out):
    found = {}
    for line in out.splitlines():
        parts = line.strip().split('\t')
        if len(parts) == 5 and parts[0] == 'CYT':
            try:
                found[parts[1]] = {'label': base64.b64decode(parts[2]).decode('utf-8'),
                                   'version': base64.b64decode(parts[3]).decode('utf-8'),
                                   'icon': parts[4]}
            except ValueError:
                continue
    return found


def usage(tv):
    """{package: {size, ram}} in bytes."""
    result = {}
    stats = tv('dumpsys diskstats')
    arrays = {}
    for key in ('Package Names', 'App Sizes', 'App Data Sizes', 'Cache Sizes'):
        found = re.search(rf'^{key}: (\[.*\])\s*$', stats, re.M)
        if found:
            try:
                arrays[key] = json.loads(found.group(1))
            except ValueError:
                pass
    for i, name in enumerate(arrays.get('Package Names', [])):
        total = sum(arrays[k][i] for k in ('App Sizes', 'App Data Sizes', 'Cache Sizes')
                    if i < len(arrays.get(k, [])))
        result[name] = {'size': total, 'ram': 0}
    in_list = False
    for line in tv('dumpsys meminfo').splitlines():
        if line.startswith('Total PSS by'):
            in_list = line.startswith('Total PSS by process')
            continue
        found = re.match(r'\s+([\d,]+)K: ([\w.]+)', line) if in_list else None
        if found:
            entry = result.setdefault(found.group(2), {'size': 0, 'ram': 0})
            entry['ram'] += int(found.group(1).replace(',', '')) * 1024
    return result


# --- TV settings -----------------------------------------------------------------------------

def settings(tv):
    out = tv('media volume --stream 3 --get 2>&1; echo CYT; settings get system screen_off_timeout; '
             'settings get global private_dns_mode; settings get global private_dns_specifier')
    volume = re.search(r'volume is (\d+) in range \[\d+\.\.(\d+)\]', out)
    lines = [line.strip() for line in out.split('CYT')[-1].strip().splitlines()] + ['', '', '']
    return {'volume': int(volume.group(1)) if volume else None,
            'max': int(volume.group(2)) if volume else None,
            'timeout': int(lines[0]) if lines[0].isdigit() else None,
            'dns_mode': lines[1], 'dns_host': '' if lines[2] == 'null' else lines[2]}


def set_volume(tv, value):
    if not str(value).isdigit() or int(value) > 100:
        raise Refused('Âm lượng không hợp lệ.')
    tv(f'media volume --stream 3 --set {int(value)}')


def set_timeout(tv, value):
    if not str(value).isdigit() or int(value) not in TIMEOUTS:
        raise Refused('Thời gian không hợp lệ.')
    tv(f'settings put system screen_off_timeout {int(value)}')


def set_dns(tv, mode, host=''):
    if mode in ('off', 'opportunistic'):
        tv(f'settings put global private_dns_mode {mode}')
    elif mode == 'hostname' and DNS_HOST.fullmatch(host or ''):
        tv(f'settings put global private_dns_specifier {host} && settings put global private_dns_mode hostname')
    else:
        raise Refused('Tên máy chủ DNS không hợp lệ, ví dụ dns.adguard-dns.com.')


# --- touch -----------------------------------------------------------------------------------

def tap(tv, screen, x, y, x2=None, y2=None):
    """Coordinates are fractions of the picture, so any preview size works."""
    size = re.fullmatch(r'(\d+)x(\d+)', screen or '')
    points = [x, y] if x2 is None else [x, y, x2, y2]
    if not size or not all(isinstance(v, (int, float)) and 0 <= v <= 1 for v in points):
        raise Refused('Vị trí chạm không hợp lệ.')
    width, height = int(size.group(1)), int(size.group(2))
    scaled = ' '.join(str(round(v * (width if i % 2 == 0 else height))) for i, v in enumerate(points))
    tv(f'input {"tap" if x2 is None else "swipe"} {scaled}')


# --- launcher themes and dock ----------------------------------------------------------------

def themes():
    if not os.path.isdir(THEMES):
        return []
    return [{'name': name, 'picture': os.path.isfile(os.path.join(THEMES, name, 'screenshot.jpg'))}
            for name in sorted(os.listdir(THEMES))
            if os.path.isfile(os.path.join(THEMES, name, 'config.json'))]


def theme_folder(name):
    if name not in [t['name'] for t in themes()]:
        raise Refused('Không có theme này.')
    return os.path.join(THEMES, name)


def read_config(tv):
    if f'package:{remote.LAUNCHER}' not in tv(f'pm list packages {remote.LAUNCHER}').split():
        raise Refused('TV này chưa cài launcher TV Home, nên không đổi được theme hay dock.')
    text = tv(f'cat {LAUNCHER_DIR}/config.json 2>/dev/null').strip()
    try:
        config = json.loads(text) if text else {}
    except ValueError:
        config = {}
    return config if isinstance(config, dict) else {}


def put(tv, local, name):
    """Write one file into the launcher's folder: through its provider where Android has `content write`,
    by copy where it does not (Android 8 and 9), and check the size either way."""
    staged = f'{STAGE}-{name.replace("/", "-")}'
    target = f'{LAUNCHER_DIR}/{name}'
    folder = target.rsplit('/', 1)[0]
    tv('--push', local, staged)
    size = os.path.getsize(local)
    out = tv(f'rm -f {target} 2>/dev/null; '
             f'o=$(content write --uri {LAUNCHER_URI}/{name} < {staged} 2>&1); '
             f'[ "$(wc -c < {target} 2>/dev/null)" = "{size}" ] || '
             f'{{ mkdir -p {folder} 2>/dev/null; cp {staged} {target} 2>/dev/null; }}; rm -f {staged}; '
             f'[ "$(wc -c < {target} 2>/dev/null)" = "{size}" ] && echo CYT-OK')
    if 'CYT-OK' not in out:
        raise Failed(f'TV không nhận tệp {name}.')


def drop(tv, name):
    tv(f'rm -f {LAUNCHER_DIR}/{name} 2>/dev/null; content delete --uri {LAUNCHER_URI}/{name} >/dev/null 2>&1')


def restart_launcher(tv):
    """Force-stop switches the launcher's key helpers off, so the list is written back afterwards."""
    app = remote.LAUNCHER
    tv('s=$(settings get secure enabled_accessibility_services); a=$(settings get secure accessibility_enabled); '
       f'am force-stop {app}; case "$s" in *{app}*) settings put secure enabled_accessibility_services ""; '
       'settings put secure enabled_accessibility_services "$s"; '
       'settings put secure accessibility_enabled "$a" ;; esac')
    tv('am start -a android.intent.action.MAIN -c android.intent.category.HOME')


def write_config(tv, config):
    with tempfile.TemporaryDirectory() as temp:
        path = os.path.join(temp, 'config.json')
        with open(path, 'w', encoding='utf-8') as f:
            json.dump(config, f, ensure_ascii=False, indent=2)
        if os.path.getsize(path) > 65536:
            raise Refused('config.json quá lớn, launcher sẽ bỏ qua.')
        put(tv, path, 'config.json')
        revision = os.path.join(temp, 'theme_revision')
        with open(revision, 'w', encoding='utf-8') as f:
            f.write(uuid.uuid4().hex)
        put(tv, revision, 'theme_revision')


WALLPAPERS = ' '.join(f'{LAUNCHER_DIR}/wallpapers/*.{ext}' for ext in ('jpg', 'jpeg', 'png', 'webp'))


def clear_wallpapers(tv):
    drop(tv, 'wallpaper.jpg')
    drop(tv, 'wallpapers/captions.txt')
    tv(f'rm -f {WALLPAPERS} 2>/dev/null; content delete --uri {LAUNCHER_URI}/wallpapers >/dev/null 2>&1')


def apply_theme(tv, name, step=lambda percent: None):
    folder = theme_folder(name)
    with open(os.path.join(folder, 'config.json'), encoding='utf-8') as f:
        config = json.load(f)
    old = read_config(tv)
    config = {**{k: old[k] for k in PERSONAL if k in old}, **config}     # a theme's own values win
    pictures = []
    if os.path.isfile(os.path.join(folder, 'wallpaper.jpg')):
        pictures.append('wallpaper.jpg')
    collection = os.path.join(folder, 'wallpapers')
    if os.path.isdir(collection):
        pictures += [f'wallpapers/{n}' for n in sorted(os.listdir(collection))
                     if re.fullmatch(r'[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)*\.(jpg|jpeg|png|webp|txt)', n)]
    clear_wallpapers(tv)
    for i, picture in enumerate(pictures):
        step(i * 100 // (len(pictures) + 1))
        put(tv, os.path.join(folder, *picture.split('/')), picture)
    write_config(tv, config)
    restart_launcher(tv)


def reset_theme(tv):
    old = read_config(tv)
    clear_wallpapers(tv)
    write_config(tv, {k: old[k] for k in PERSONAL if k in old})
    restart_launcher(tv)


def set_dock(tv, packages):
    if not isinstance(packages, list) or len(packages) > 8:
        raise Refused('Dock nhận tối đa 8 ứng dụng.')
    config = read_config(tv)
    config['dock_apps'] = [tvops.check_package(p) for p in packages]
    write_config(tv, config)
    restart_launcher(tv)


# --- an APK from a link ----------------------------------------------------------------------

def check_url(url):
    if not re.fullmatch(r'https?://[^\s]{1,2000}', url or ''):
        raise Refused('Hãy nhập liên kết bắt đầu bằng http:// hoặc https://')
    return url


def fetch_apk(url, path, step=lambda percent: None, limit=2 * 1024 ** 3):
    request = urllib.request.Request(check_url(url), headers={'User-Agent': 'QuanLyTV'})
    try:
        with urllib.request.urlopen(request, timeout=30) as answer, open(path, 'wb') as f:
            total, done = int(answer.headers.get('Content-Length') or 0), 0
            while True:
                chunk = answer.read(1 << 20)
                if not chunk:
                    break
                done += len(chunk)
                if done > limit:
                    raise Failed('Tệp lớn hơn 2 GB.')
                f.write(chunk)
                if total:
                    step(min(100, done * 100 // total))
    except (OSError, ValueError) as e:
        raise Failed(f'Không tải được liên kết ({type(e).__name__}).')
    with open(path, 'rb') as f:
        if f.read(2) != b'PK':
            raise Failed('Liên kết này không trả về tệp APK (có thể là trang web).')
    if total and done != total:
        raise Failed('Tải bị ngắt giữa chừng.')
