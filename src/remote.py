#!/usr/bin/env python3
"""Find the TV on the home network, then install or remove apps on it over ADB.

    python src\\remote.py                 # menu   (run from the QuanLyTV folder, with .venv\\Scripts\\python)
    python src\\remote.py scan [192.168.1.]
    python src\\remote.py connect <tv ip>
    python src\\remote.py list | install <file.apk> | uninstall <package>

The TV needs network debugging on. Port 5555 is plaintext: use this on your home network only, and switch
debugging off when done. Only apps you installed can be removed; system apps, this launcher and the app
that owns Home are refused. The chosen TV is remembered in ~/.cleanyourtv/remote.json.
"""
import json
import os
import re
import socket
import sys
from concurrent.futures import ThreadPoolExecutor

import device

SAVED = os.path.join(os.path.expanduser('~'), '.cleanyourtv', 'remote.json')
PACKAGE = re.compile(r'[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+')
LAUNCHER = 'com.gathin.tvhome'
STAGED = '/data/local/tmp/remote-install.apk'


class Refused(Exception):
    """Nothing was changed on the TV."""


class Failed(Exception):
    """The TV was asked and did not do it."""


def adb(host):
    """A function that runs one command on the TV: ('--push', local, remote) or one shell line."""
    state = {}

    def run(*args):
        try:
            if 'device' not in state:
                state['device'] = device.open_device(host)
            if args[0] == '--push':
                state['device'].push(args[1], args[2], transport_timeout_s=300.0, read_timeout_s=300.0)
                return ''
            return state['device'].shell(args[0], transport_timeout_s=600.0, read_timeout_s=600.0)
        except Exception as e:
            raise Failed(f'Không nói chuyện được với TV ({type(e).__name__}).')
    return run


def port_open(ip, port=5555, timeout=1.0):
    try:
        with socket.create_connection((ip, port), timeout):
            return True
    except OSError:
        return False


def local_prefixes():
    """The /24 of each private IPv4 address of this computer, as '192.168.0.'."""
    try:
        addresses = socket.gethostbyname_ex(socket.gethostname())[2]
    except OSError:
        addresses = []
    private = re.compile(r'(10|192\.168|172\.(1[6-9]|2\d|3[01]))\.')
    return sorted({a.rsplit('.', 1)[0] + '.' for a in addresses if private.match(a)})


def scan(prefixes, probe=port_open):
    ips = [prefix + str(n) for prefix in prefixes for n in range(1, 255)]
    with ThreadPoolExecutor(max_workers=128) as pool:
        return [ip for ip, found in zip(ips, pool.map(probe, ips)) if found]


def packages(tv):
    out = tv('pm list packages -3')
    return sorted(line[len('package:'):].strip() for line in out.splitlines() if line.startswith('package:'))


def home_package(tv):
    out = tv('cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME')
    last = (out.strip().splitlines() or [''])[-1]
    return last.split('/')[0] if '/' in last else ''


def removable(tv):
    home = home_package(tv)
    if not home:
        raise Refused('Không đọc được ứng dụng nào đang là màn hình chính, nên không gỡ gì cả.')
    return [p for p in packages(tv) if p not in (LAUNCHER, home)]


def uninstall(tv, package):
    if not PACKAGE.fullmatch(package):
        raise Refused(f'"{package}" không phải tên gói.')
    if package not in removable(tv):
        raise Refused(f'Không gỡ {package}: chỉ gỡ được ứng dụng bạn đã cài, trừ launcher và màn hình chính.')
    out = tv(f'pm uninstall {package}')
    if 'Success' not in out:
        raise Failed(out.strip() or 'pm uninstall không trả lời')


def install(tv, path, check_suffix=True):
    if not os.path.isfile(path):
        raise Refused(f'Không có tệp {path}')
    if check_suffix and not path.lower().endswith('.apk'):
        raise Refused(f'{path} không phải tệp .apk')
    tv('--push', os.path.abspath(path), STAGED)
    out = tv(f'pm install -r {STAGED}; rm -f {STAGED}')
    if 'Success' not in out:
        raise Failed(out.strip() or 'pm install không trả lời')


def saved_host():
    if os.environ.get('TV_HOST'):
        return os.environ['TV_HOST']
    try:
        with open(SAVED, encoding='utf-8') as f:
            return json.load(f)['host']
    except (OSError, ValueError, KeyError):
        raise Refused('Chưa chọn TV. Chạy: remote.py scan, rồi remote.py connect <ip>')


def connect(host):
    print('Đang kết nối. Nếu TV hỏi cho phép gỡ lỗi, hãy chọn Cho phép.')
    model = adb(host)('getprop ro.product.model').strip()
    os.makedirs(os.path.dirname(SAVED), exist_ok=True)
    with open(SAVED, 'w', encoding='utf-8') as f:
        json.dump({'host': host}, f)
    print(f'Đã kết nối {model} ({host}).')


def confirm_uninstall(tv, package, ask=input):
    if ask(f'Gỡ {package}? Dữ liệu của ứng dụng sẽ mất. Gõ y để gỡ: ').strip().lower() != 'y':
        print('Đã hủy.')
        return
    uninstall(tv, package)
    print(f'Đã gỡ {package}.')


def command(args):
    name, rest = args[0], args[1:]
    if name == 'scan' and len(rest) <= 1:
        found = scan(rest or local_prefixes())
        print('\n'.join(found) if found else 'Không thấy thiết bị nào mở cổng 5555. TV đã bật và bật gỡ lỗi mạng chưa?')
    elif name == 'connect' and len(rest) == 1:
        connect(rest[0])
    elif name == 'list' and not rest:
        print('\n'.join(packages(adb(saved_host()))))
    elif name == 'install' and len(rest) == 1:
        install(adb(saved_host()), rest[0])
        print('Đã cài.')
    elif name == 'uninstall' and len(rest) == 1:
        confirm_uninstall(adb(saved_host()), rest[0])
    else:
        raise Refused(__doc__)


def menu():
    while True:
        print('\n1) Tìm TV   2) Kết nối   3) Xem ứng dụng   4) Cài APK   5) Gỡ ứng dụng   0) Thoát')
        choice = input('Chọn: ').strip()
        try:
            if choice == '0':
                return
            if choice == '1':
                command(['scan'])
            elif choice == '2':
                command(['connect', input('Địa chỉ IP của TV: ').strip()])
            elif choice == '3':
                command(['list'])
            elif choice == '4':
                command(['install', input('Đường dẫn tệp APK: ').strip().strip('"')])
            elif choice == '5':
                tv = adb(saved_host())
                apps = removable(tv)
                print('\n'.join(f'{n}) {p}' for n, p in enumerate(apps, 1)))
                number = input('Số của ứng dụng cần gỡ (Enter để quay lại): ').strip()
                if number.isdigit() and 0 < int(number) <= len(apps):
                    confirm_uninstall(tv, apps[int(number) - 1])
        except (Refused, Failed) as e:
            print(e)


def main(argv):
    for stream in (sys.stdout, sys.stderr):
        stream.reconfigure(encoding='utf-8', errors='replace')
    if argv[:1] in (['-h'], ['--help']):
        print(__doc__)
        return 0
    try:
        command(argv) if argv else menu()
    except Refused as e:
        print(e, file=sys.stderr)
        return 2
    except Failed as e:
        print(e, file=sys.stderr)
        return 1
    except (EOFError, KeyboardInterrupt):
        print()
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
