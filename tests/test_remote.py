"""src/remote.py: what it sends to the TV, and what it refuses to remove."""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'src'))
import remote  # noqa: E402


class FakeTv:
    """Answers each command by the first key it contains, and records what was sent."""

    def __init__(self, answers=None):
        self.answers = answers or {}
        self.sent = []

    def __call__(self, *args):
        line = ' '.join(args)
        self.sent.append(line)
        for key, answer in self.answers.items():
            if key in line:
                return answer
        return ''


HOME = 'priority=0 isDefault=true\ncom.other.home/.Main\n'


def tv(**extra):
    answers = {
        'resolve-activity': HOME,
        'pm list packages -3': 'package:com.example.app\npackage:com.gathin.tvhome\npackage:com.other.home\n',
    }
    answers.update(extra)
    return FakeTv(answers)


class Uninstall(unittest.TestCase):
    def test_removes_a_user_app(self):
        fake = tv(**{'pm uninstall': 'Success\n'})
        remote.uninstall(fake, 'com.example.app')
        self.assertIn('pm uninstall com.example.app', fake.sent)

    def test_refuses_system_app_launcher_and_current_home(self):
        for package in ('com.android.systemui', 'com.gathin.tvhome', 'com.other.home'):
            fake = tv()
            with self.assertRaises(remote.Refused):
                remote.uninstall(fake, package)
            self.assertFalse([s for s in fake.sent if 'pm uninstall' in s], package)

    def test_refuses_text_that_is_not_a_package_name(self):
        fake = tv()
        with self.assertRaises(remote.Refused):
            remote.uninstall(fake, 'com.example.app; reboot')
        self.assertEqual(fake.sent, [])

    def test_reports_a_failed_removal(self):
        with self.assertRaises(remote.Failed):
            remote.uninstall(tv(**{'pm uninstall': 'Failure [DELETE_FAILED_INTERNAL_ERROR]\n'}), 'com.example.app')

    def test_refuses_when_home_cannot_be_read(self):
        fake = tv(**{'resolve-activity': ''})
        with self.assertRaises(remote.Refused):
            remote.uninstall(fake, 'com.example.app')


class Install(unittest.TestCase):
    def test_pushes_installs_and_removes_the_copy(self):
        fake = FakeTv({'pm install': 'Success\n'})
        remote.install(fake, __file__, check_suffix=False)
        self.assertTrue(fake.sent[0].startswith('--push '))
        self.assertIn('pm install -r', fake.sent[1])
        self.assertIn('rm -f', fake.sent[1])

    def test_missing_or_wrong_file_sends_nothing(self):
        for path in ('no-such-file.apk', __file__):
            fake = FakeTv()
            with self.assertRaises(remote.Refused):
                remote.install(fake, path)
            self.assertEqual(fake.sent, [])

    def test_reports_why_the_tv_refused(self):
        fake = FakeTv({'pm install': 'Failure [INSTALL_FAILED_UPDATE_INCOMPATIBLE]\n'})
        with self.assertRaisesRegex(remote.Failed, 'UPDATE_INCOMPATIBLE'):
            remote.install(fake, __file__, check_suffix=False)


class Scan(unittest.TestCase):
    def test_returns_the_addresses_with_the_port_open_in_order(self):
        found = remote.scan(['10.0.0.'], probe=lambda ip: ip in ('10.0.0.20', '10.0.0.3'))
        self.assertEqual(found, ['10.0.0.3', '10.0.0.20'])


if __name__ == '__main__':
    unittest.main()
