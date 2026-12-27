"""Gathers the tested lists of the cleanyourtv project into assets/tvs.json, which the app carries.

    python tool/tv_lists.py <cleanyourtv folder> [--show]

A list is free text, so this keeps what the app needs to recognise a TV (the opening words of the list), and
the packages it turns off. "safe" holds what may be offered on a TV nobody has tested.
"""
import json
import re
import sys
from collections import Counter
from pathlib import Path

PACKAGE = re.compile(r'[A-Za-z_]\w*(?:\.\w+)+')
WARNING = re.compile(r"\b(never|not|don't|do not|keep|leave|left)\b", re.I)
# The TV may need these, or the person may use them, so many lists agreeing is not enough.
NEEDED = re.compile(
    r'launcher(?!\.(recommendations|partnercustomizer|customizer))|tvhome|initializer|whisperjoin|provision|livedevice|\.test|producttest|setup|input|remote|updat|upgrade|ota\b|key|'
    r'bluetooth|setting|webview|provider|wifi|hdmi|cec|service\.tv|\.gms|vending|install(?!s\.config)|network|'
    r'cast|miracast|assist|alexa|katniss|talkback|tts|speech|youtube|netflix|amazonvideo|music|video|gallery|'
    r'media(?!tek)|browser|guard|player|store|audio|sound|picture|sync|account|user|lock|permission|health', re.I)
KINDS = [
    ('data', r'analytic|statistic|telemetr|track|\blogs?\b|logger|logkit|logging|report|feedback|usage|\bacr\b|samba|anoki|'
             r'metrics|diagnos|perfcollect|\.bi$|idd\.agent'),
    ('ads', r'recommend|promo|advert|\bads?\b|adservice|partner|sponsor|esticker|sticker|autoinstall|auto.?install|banner|'
            r'waterfall|exhibit|messagebox|notif|preload|leanbacklauncher\.'),
    ('shop', r'demo|retail|store.?mode|shop display|hotel|b2b'),
]


# Neither spying nor advertising, and still missed by nobody.
HARMLESS = re.compile(r'printspooler|manual|handbook|tutorial|instructions|\.help$|smarthelp|customersupport|ctsshim|shop', re.I)


def kind(package, notes):
    def of(text):
        return next((name for name, words in KINDS if re.search(words, text, re.I)), 'other')

    if of(package) != 'other':
        return of(package)
    # One list's remark is not enough: what most of them say counts.
    (name, times), = Counter(of(note) for note in notes).most_common(1)
    return name if times * 2 > len(notes) else 'other'


def main():
    root = Path(sys.argv[1]) / 'examples'
    lists, off, kept, notes, danger = [], Counter(), Counter(), {}, set()
    for file in sorted(root.glob('*/debloat.txt')):
        text = file.read_text(encoding='utf-8-sig', errors='replace')
        opening, packages, warned, before = [], [], set(), True
        for line in text.splitlines():
            line = line.strip()
            if line.startswith('#'):
                words = line.lstrip('# ').strip()
                if packages == [] and before:
                    before = bool(words) and not re.match(r'(apply|undo|everything is)', words, re.I)
                    if before:
                        opening.append(words)
                if re.search(r"\b(never|do not|don't|not)\b.{0,40}\b(disable|disabling|turn)", words, re.I):
                    # Only names after the warning, in the same sentence.
                    at = re.search(r"\b(never|do not|don't|not)\b", words, re.I).start()
                    warned |= {p for p in PACKAGE.findall(re.split(r'\.\s|;', words[at:])[0]) if p.count('.') > 1}
                off_line = re.match(r'([a-z]\w*(?:\.\w+){2,})(\s*#|\s{2,}|$)', words)
                if off_line:
                    kept[off_line[1]] += 1
            elif line:
                name, _, note = line.partition('#')
                name = name.split()[0]
                if not PACKAGE.fullmatch(name):
                    raise SystemExit(f'{file}: {name!r} is not a package')
                if name not in packages:
                    packages.append(name)
                    notes.setdefault(name, []).append(note.strip())
        danger |= warned
        off.update(packages)
        about = file.with_name('tv.json')
        about = json.loads(about.read_text(encoding='utf-8')) if about.exists() else {}
        head = ' '.join(opening)[:700]
        version = re.search(r'\d+', re.sub(r'^\D*', '', about.get('os', ''))) or re.search(r'Android(?: TV)?(?: OS)? (\d+)', head)
        lists.append({'id': file.parent.name, 'tv': about.get('tv') or re.split(r',|\(', opening[0])[0].strip(),
                      'head': head, 'android': int(re.search(r'\d+', version[0])[0]) if version else 0,
                      'off': [p for p in packages if p not in warned]})
    safe = {p for p, n in off.items() if n >= 8 and kept[p] * 10 <= n and p not in danger and not NEEDED.search(p)
            and (kind(p, notes[p]) != 'other' or HARMLESS.search(p))}
    names = sorted(off)
    at = {p: i for i, p in enumerate(names)}
    order = [k for k, _ in KINDS] + ['other']
    kinds = [order.index(kind(p, notes[p])) for p in names]
    for entry in lists:
        entry['off'] = [at[p] for p in entry['off']]
    out = Path(__file__).resolve().parents[1] / 'assets' / 'tvs.json'
    out.write_text(json.dumps({'packages': names, 'kinds': ''.join(map(str, kinds)), 'safe': sorted(at[p] for p in safe),
                               'lists': lists}, ensure_ascii=False, separators=(',', ':')) + '\n', encoding='utf-8', newline='\n')
    print(len(lists), 'lists,', len(names), 'packages,', len(safe), 'safe,', len(danger), 'warned about,', out.stat().st_size, 'bytes')
    if '--show' in sys.argv:
        for p in sorted(safe, key=lambda p: -off[p]):
            print(off[p], kept[p], order[kinds[at[p]]], p, '|', max(notes[p], key=len)[:60])


main()
