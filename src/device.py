"""The ADB connection to the TV. The key lives in ~/.cleanyourtv/, never beside the program."""
import os

HOME_DIR = os.path.join(os.path.expanduser('~'), '.cleanyourtv')


def signers():
    from adb_shell.auth.keygen import keygen
    from adb_shell.auth.sign_pythonrsa import PythonRSASigner
    os.makedirs(HOME_DIR, exist_ok=True)
    own = os.path.join(HOME_DIR, 'adbkey')
    if not os.path.exists(own):
        keygen(own)
    found = []
    for path in (own, os.path.join(os.path.expanduser('~'), '.android', 'adbkey')):
        if os.path.exists(path) and os.path.exists(path + '.pub'):
            with open(path, encoding='utf-8') as private, open(path + '.pub', 'rb') as public:
                found.append(PythonRSASigner(public.read().decode('utf-8', 'replace'), private.read()))
    return found


def open_device(host):
    from adb_shell.adb_device import AdbDeviceTcp
    device = AdbDeviceTcp(host, 5555, default_transport_timeout_s=30.0)
    device.connect(rsa_keys=signers(), auth_timeout_s=60.0)
    return device
