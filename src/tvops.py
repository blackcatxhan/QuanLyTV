"""What the window can do on the TV. Each function takes `tv` (see remote.adb) and refuses bad input
before anything is sent: nothing typed by a person reaches the TV's shell unquoted."""
import posixpath
import re
import shlex

import remote
from remote import Failed, Refused

KEYS = {
    'up': 'DPAD_UP', 'down': 'DPAD_DOWN', 'left': 'DPAD_LEFT', 'right': 'DPAD_RIGHT', 'ok': 'DPAD_CENTER',
    'back': 'BACK', 'home': 'HOME', 'menu': 'MENU', 'settings': 'SETTINGS', 'search': 'SEARCH',
    'volup': 'VOLUME_UP', 'voldown': 'VOLUME_DOWN', 'mute': 'VOLUME_MUTE',
    'play': 'MEDIA_PLAY_PAUSE', 'stop': 'MEDIA_STOP', 'rewind': 'MEDIA_REWIND', 'forward': 'MEDIA_FAST_FORWARD',
    'previous': 'MEDIA_PREVIOUS', 'next': 'MEDIA_NEXT',
    'chup': 'CHANNEL_UP', 'chdown': 'CHANNEL_DOWN', 'input': 'TV_INPUT',
    'sleep': 'SLEEP', 'wake': 'WAKEUP', 'power': 'POWER', 'delete': 'DEL', 'enter': 'ENTER',
    **{str(n): str(n) for n in range(10)},
}
ROOT = '/sdcard'
PROTECTED_PATHS = ('/sdcard', '/sdcard/Android', '/sdcard/Android/data', '/sdcard/Android/obb')


def check_package(package):
    if not isinstance(package, str) or not remote.PACKAGE.fullmatch(package):
        raise Refused(f'"{package}" không phải tên gói.')
    return package


def key(tv, name):
    if name not in KEYS:
        raise Refused(f'Không có phím "{name}".')
    tv(f'input keyevent {KEYS[name] if KEYS[name].isdigit() else "KEYCODE_" + KEYS[name]}')


def type_text(tv, text):
    """`input text` types ASCII only; Vietnamese accents would arrive broken, so they are refused."""
    if not text or len(text) > 500 or not all(32 <= ord(c) < 127 for c in text):
        raise Refused('TV chỉ nhận chữ không dấu (tối đa 500 ký tự).')
    tv('input text ' + shlex.quote(text.replace(' ', '%s')))


def open_url(tv, url):
    if not re.fullmatch(r'https?://[^\s]{1,2000}', url or ''):
        raise Refused('Hãy nhập địa chỉ bắt đầu bằng http:// hoặc https://')
    out = tv('am start -a android.intent.action.VIEW -d ' + shlex.quote(url))
    if 'Error' in out:
        raise Failed('TV không có ứng dụng nào mở được liên kết này.')


def launch(tv, package):
    check_package(package)
    for category in ('LEANBACK_LAUNCHER', 'LAUNCHER'):
        out = tv(f'monkey -p {package} -c android.intent.category.{category} 1')
        if 'No activities found' not in out:
            return
    raise Failed('Ứng dụng này không có màn hình để mở.')


def force_stop(tv, package):
    check_package(package)
    if package == remote.LAUNCHER:
        raise Refused('Không buộc dừng launcher: nút bấm trên điều khiển sẽ ngừng hoạt động.')
    tv(f'am force-stop {package}')


def clear_data(tv, package):
    _own_app(tv, package)
    if 'Success' not in tv(f'pm clear {package}'):
        raise Failed('TV không xóa được dữ liệu.')


def disable(tv, package):
    """Only apps the person installed, so no core package can ever be switched off from here."""
    _own_app(tv, package)
    if 'disabled' not in tv(f'pm disable-user --user 0 {package}'):
        raise Failed('TV không cho tắt ứng dụng này.')


def enable(tv, package):
    check_package(package)
    if 'enabled' not in tv(f'pm enable --user 0 {package}'):
        raise Failed('TV không bật lại được ứng dụng này.')


def _own_app(tv, package):
    check_package(package)
    if package not in remote.removable(tv):
        raise Refused(f'{package} được bảo vệ: chỉ áp dụng cho ứng dụng bạn đã cài.')


def disabled(tv):
    return sorted(line[8:].strip() for line in tv('pm list packages -d').splitlines() if line.startswith('package:'))


def apk_paths(tv, package):
    check_package(package)
    found = [line[8:].strip() for line in tv(f'pm path {package}').splitlines() if line.startswith('package:')]
    if not found:
        raise Failed('TV không cho biết tệp APK của ứng dụng này.')
    return found


def safe_path(path):
    """A path inside /sdcard, with no way out through '..'."""
    if not isinstance(path, str) or any(ord(c) < 32 for c in path):
        raise Refused('Đường dẫn không hợp lệ.')
    clean = posixpath.normpath(path)
    if '..' in path.split('/') or not (clean == ROOT or clean.startswith(ROOT + '/')):
        raise Refused('Chỉ làm việc trong bộ nhớ /sdcard của TV.')
    return clean


def safe_child(folder, name):
    if not name or '/' in name or name in ('.', '..'):
        raise Refused('Tên không hợp lệ.')
    return safe_path(safe_path(folder) + '/' + name)


LISTING = re.compile(r'^([-dl])\S{9,}\s+\d+\s+\S+\s+\S+\s+(\d+)\s+(\d{4}-\d\d-\d\d \d\d:\d\d)\s+(.+)$')


def parse_listing(out):
    entries = []
    for line in out.splitlines():
        found = LISTING.match(line.rstrip('\r'))
        if found:
            kind, size, when, name = found.groups()
            name = re.sub(r'\\(.)', r'\1', name.split(' -> ')[0])     # Android 9 writes a space as '\ '
            entries.append({'name': name, 'folder': kind != '-', 'size': int(size), 'time': when})
    return sorted(entries, key=lambda e: (not e['folder'], e['name'].lower()))


def list_dir(tv, path):
    path = safe_path(path)
    out = tv(f'ls -lA {shlex.quote(path + "/")} 2>&1')
    entries = parse_listing(out)
    if not entries and re.search(r'No such file|Permission denied|Not a directory', out):
        raise Failed('Không mở được thư mục này.')
    return {'path': path, 'entries': entries}


def make_dir(tv, folder, name):
    out = tv(f'mkdir {shlex.quote(safe_child(folder, name))} 2>&1')
    if out.strip():
        raise Failed('Không tạo được thư mục.')


def delete(tv, path):
    path = safe_path(path)
    if path in PROTECTED_PATHS:
        raise Refused('Thư mục hệ thống này được bảo vệ.')
    out = tv(f'rm -rf {shlex.quote(path)} 2>&1')
    if out.strip():
        raise Failed('TV không xóa được.')


def reboot(tv):
    tv('reboot')


def free_memory(tv):
    tv('am kill-all')


OPEN_SCREENS = {'settings': 'android.settings.SETTINGS', 'wifi': 'android.settings.WIFI_SETTINGS',
                'apps': 'android.settings.APPLICATION_SETTINGS', 'storage': 'android.settings.INTERNAL_STORAGE_SETTINGS',
                'developer': 'android.settings.APPLICATION_DEVELOPMENT_SETTINGS'}


def open_screen(tv, name):
    if name not in OPEN_SCREENS:
        raise Refused('Không có màn hình này.')
    tv(f'am start -a {OPEN_SCREENS[name]}')


def log(tv):
    return tv('logcat -d -t 300 -v time *:W')


STATUS = ('getprop ro.product.model; getprop ro.build.version.release; getprop ro.build.version.sdk; '
          'getprop ro.product.board; wm size; cat /proc/uptime; df /data | tail -n 1; '
          "grep -E '^(MemTotal|MemAvailable):' /proc/meminfo; "
          'dumpsys activity activities | grep -m1 mResumedActivity')


def status(tv):
    lines = [line.strip() for line in tv(STATUS).splitlines()] + [''] * 6
    info = {'model': lines[0], 'android': lines[1], 'sdk': lines[2], 'board': lines[3]}
    for line in lines[4:]:
        words = line.split()
        if line.startswith('Physical size:'):
            info['screen'] = words[-1]
        elif len(words) == 2 and re.fullmatch(r'\d+\.\d+', words[0]):
            info['uptime'] = int(float(words[0]))
        elif line.startswith('MemTotal:'):
            info['ram_total'] = int(words[1]) * 1024
        elif line.startswith('MemAvailable:'):
            info['ram_free'] = int(words[1]) * 1024
        elif len(words) >= 6 and words[1].isdigit() and words[3].isdigit():
            info['total'], info['free'] = int(words[1]) * 1024, int(words[3]) * 1024
        elif 'mResumedActivity' in line:
            front = re.search(r' ([\w.]+)/', line)
            info['front'] = front.group(1) if front else ''
    return info


def apps(tv):
    try:
        own = set(remote.removable(tv))
    except Refused:
        own = set()
    off = set(disabled(tv))
    return [{'package': p, 'removable': p in own, 'disabled': p in off} for p in remote.packages(tv)]
