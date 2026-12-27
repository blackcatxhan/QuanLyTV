"""src/app.py: the ADB session behind the window, and who the local page server answers."""
import http.client
import os
import shlex
import sys
import threading
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'src'))
import remote  # noqa: E402
import app  # noqa: E402
import extras  # noqa: E402
import tvops  # noqa: E402


class FakeDevice:
    def __init__(self):
        self.sent = []

    def shell(self, command, **kwargs):
        self.sent.append(command)
        if 'resolve-activity' in command:
            return 'com.gathin.tvhome/.MainActivity\n'
        if 'list packages' in command:
            return 'package:com.example.app\npackage:com.gathin.tvhome\n'
        return 'Success\n'

    def push(self, local, remote_path, progress_callback=None, **kwargs):
        self.sent.append('push')
        progress_callback(remote_path, 50, 100)
        progress_callback(remote_path, 50, 100)

    def exec_out(self, command, **kwargs):
        return b'open mma dev failed\n\x89PNG\r\n\x1a\nrest'

    def close(self):
        pass


def session(device=None):
    s = app.Session()
    s.device = device or FakeDevice()
    s.host = '10.0.0.2'
    return s


class SessionTest(unittest.TestCase):
    def test_install_reports_the_real_share_sent(self):
        s, seen = session(), []
        s.publish = lambda: seen.append((s.job or {}).get('percent'))
        s.install_file(__file__, 'app.apk', check_suffix=False)
        self.assertIn(50, seen)    # the library reports each block, not the running total
        self.assertIn(100, seen)
        self.assertEqual(s.job['state'], 'done')

    def test_warnings_before_the_picture_are_cut_off(self):
        self.assertTrue(session().screenshot().startswith(b'\x89PNG'))

    def test_a_refused_removal_is_reported_and_not_sent(self):
        device = FakeDevice()
        s = session(device)
        s.uninstall('com.gathin.tvhome')
        self.assertEqual(s.job['state'], 'error')
        self.assertFalse([c for c in device.sent if 'pm uninstall' in c])

    def test_the_app_list_marks_what_may_not_be_removed(self):
        s = session()
        s.refresh()
        apps = {a['package']: a['removable'] for a in s.apps}
        self.assertEqual(apps, {'com.example.app': True, 'com.gathin.tvhome': False})

    def test_an_address_that_is_not_on_the_home_network_is_refused(self):
        for host in ('8.8.8.8', 'example.com', '127.0.0.1; reboot'):
            with self.assertRaises(remote.Refused):
                app.Session().connect(host)


class ServerTest(unittest.TestCase):
    def setUp(self):
        self.server = app.serve(session(), token='secret')
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        # One kept-alive connection, as the browser holds.
        self.client = http.client.HTTPConnection('127.0.0.1', self.server.server_port, timeout=5)

    def tearDown(self):
        self.client.close()
        self.server.shutdown()
        self.server.server_close()

    def status(self, path, data=None, headers=None):
        self.client.request('POST' if data else 'GET', path, body=data, headers=headers or {})
        answer = self.client.getresponse()
        answer.read()
        return answer.status

    def test_only_the_page_that_holds_the_token_is_answered(self):
        self.assertEqual(self.status('/?t=secret'), 200)
        self.assertEqual(self.status('/'), 403)
        self.assertEqual(self.status('/api/uninstall', b'{}'), 403)
        self.assertEqual(self.status('/?t=secret', headers={'Host': 'evil.example'}), 403)

    def test_page_files_need_no_token_but_the_right_address(self):
        self.assertEqual(self.status('/app.js'), 200)
        self.assertEqual(self.status('/app.js', headers={'Host': 'evil.example'}), 403)
        self.assertEqual(self.status('/screen.png'), 403)


class OpsTest(unittest.TestCase):
    def setUp(self):
        self.sent = []

    def tv(self, line):
        self.sent.append(line)
        if 'list packages -3' in line:
            return 'package:com.example.app\n'
        if 'resolve-activity' in line:
            return 'com.gathin.tvhome/.MainActivity\n'
        return ''

    def test_typed_text_cannot_run_a_second_command(self):
        tvops.type_text(self.tv, "a b'; reboot")
        self.assertEqual(self.sent, ['input text ' + shlex.quote("a%sb';%sreboot")])

    def test_accented_text_and_unknown_keys_are_refused(self):
        for call in (lambda: tvops.type_text(self.tv, 'tiếng'), lambda: tvops.key(self.tv, 'x; reboot'),
                     lambda: tvops.open_url(self.tv, 'file:///x'), lambda: tvops.launch(self.tv, 'a; reboot')):
            with self.assertRaises(remote.Refused):
                call()
        self.assertEqual(self.sent, [])

    def test_files_stay_inside_sdcard_and_system_folders_stay(self):
        for path in ('/system', '/sdcard/../data', '/sdcard', '/sdcard/Android', '/sdcard/Android/data'):
            with self.assertRaises(remote.Refused):
                tvops.delete(self.tv, path)
        self.assertEqual(self.sent, [])

    def test_only_own_apps_can_be_disabled_or_cleared(self):
        for package in ('com.android.systemui', 'com.gathin.tvhome'):
            for action in (tvops.disable, tvops.clear_data):
                with self.assertRaises(remote.Refused):
                    action(self.tv, package)
        self.assertFalse([c for c in self.sent if 'pm disable' in c or 'pm clear' in c])

    def test_a_listing_is_read_folders_first(self):
        out = ('total 8\n-rw-rw---- 1 root sdcard_rw 12 2026-01-02 10:00 b\\ file.txt\n'
               'drwxrwx--x 2 root sdcard_rw 4096 2026-01-02 10:00 Movies\n')
        self.assertEqual([(e['name'], e['folder']) for e in tvops.parse_listing(out)],
                         [('Movies', True), ('b file.txt', False)])


class ExtrasTest(unittest.TestCase):
    def setUp(self):
        self.sent = []

    def tv(self, *args):
        self.sent.append(' '.join(args))
        return ''

    def test_bad_values_are_refused_before_anything_is_sent(self):
        for call in (lambda: extras.set_dns(self.tv, 'hostname', 'a.com; reboot'),
                     lambda: extras.set_volume(self.tv, '500'), lambda: extras.set_timeout(self.tv, '1'),
                     lambda: extras.tap(self.tv, '1920x1080', 2, 0), lambda: extras.check_url('file:///c:/x'),
                     lambda: extras.apply_theme(self.tv, '../x'), lambda: extras.app_details(self.tv, ['a;b'])):
            with self.assertRaises(remote.Refused):
                call()
        self.assertEqual(self.sent, [])

    def test_a_tap_is_scaled_to_the_screen_of_the_tv(self):
        extras.tap(self.tv, '1920x1080', 0.5, 0.25)
        self.assertEqual(self.sent, ['input tap 960 270'])

    def test_sizes_and_memory_are_read(self):
        def tv(line):
            if 'diskstats' in line:
                return ('Package Names: ["a.b"]\nApp Sizes: [10]\nApp Data Sizes: [5]\nCache Sizes: [1]\n')
            return ('Total PSS by process:\n      1,000K: a.b (pid 1)\n          2K: a.b:service (pid 2)\n'
                    'Total PSS by OOM adjustment:\n      9,000K: a.b (pid 1)\n')
        self.assertEqual(extras.usage(tv), {'a.b': {'size': 16, 'ram': 1002 * 1024}})

    def test_resetting_the_theme_keeps_the_dock_and_its_columns(self):
        written = []
        old = {'dock_apps': ['a.b'], 'columns': 5, 'wallpaper': True}
        keep = (extras.read_config, extras.write_config, extras.restart_launcher)
        extras.read_config, extras.write_config, extras.restart_launcher = (
            lambda tv: old, lambda tv, c: written.append(c), lambda tv: None)
        try:
            extras.reset_theme(self.tv)
        finally:
            extras.read_config, extras.write_config, extras.restart_launcher = keep
        self.assertEqual(written, [{'dock_apps': ['a.b'], 'columns': 5}])

    def test_the_launcher_must_be_there_before_its_files_are_touched(self):
        with self.assertRaises(remote.Refused):
            extras.set_dock(self.tv, ['a.b'])
        self.assertEqual(len(self.sent), 1)


if __name__ == '__main__':
    unittest.main()
