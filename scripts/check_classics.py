#!/usr/bin/env python3
"""Looks whether the works named in the app can still be fetched, and whether they begin with the words the app shows.

Usage: scripts/check_classics.py ja|en [every]
"ja" fetches the files of Aozora Bunko (a few kilobytes each), "en" only asks Standard Ebooks whether the pages of the books are there.
With `every` = 5 only every fifth work is looked at, starting with another one every day. One request at a time, with a pause after each.
"""
import io
import re
import sys
import time
import urllib.error
import urllib.request
import zipfile

AGENT = 'Mozilla/5.0 (link check)'


def begins(text, opening):
    """Whether the words stand in the file, whatever its ruby, notes, spaces and line breaks look like."""
    # Rare characters are described in a note, and the sign for "the same again" stands for two characters.
    text = re.sub(r'※［＃[^］]*］', '〓', text)
    text = re.sub(r'／″?＼', '〓〓', text)
    text = re.sub(r'［＃[^］]*］|《[^》]*》|[｜\s…―]', '', text)
    start = re.sub(r'[⏎\s…―]', '', opening)[:12]
    return re.search(''.join('[%s〓]' % re.escape(c) for c in start), text) is not None


def ask(url, method='GET'):
    for attempt in range(3):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, method=method, headers={'User-Agent': AGENT}), timeout=30) as r:
                return r.status, r.headers, r.read() if method == 'GET' else b''
        except urllib.error.HTTPError as e:
            if e.code < 500:
                return e.code, e.headers, b''
        except OSError as e:
            print('  again:', e)
        time.sleep(3)
    return 0, {}, b''


def aozora(path, opening):
    card, name = path.split('/')
    status, _, data = ask('https://www.aozora.gr.jp/cards/%06d/files/%s.zip' % (int(card), name))
    if status != 200:
        return 'status %d' % status
    try:
        files = zipfile.ZipFile(io.BytesIO(data))
        text = files.read(next(n for n in files.namelist() if n.lower().endswith('.txt'))).decode('cp932', 'replace')
    except (zipfile.BadZipFile, StopIteration) as e:
        return 'no text in it: %r' % e
    return None if begins(text, opening) else 'does not contain “%s”' % opening[:16]


def standard(path, _):
    status, _, _ = ask('https://standardebooks.org/ebooks/' + path, 'HEAD')
    return None if status == 200 else 'status %d' % status


which, every = sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 1
works = [line.split('\t') for line in open('ViewerDUO/Resources/openings_%s.tsv' % which, encoding='utf-8').read().split('\n') if line]
today = int(time.time() // 86400) % every
# Addresses with several names in one place are the ones that go wrong most easily.
works = [w for i, w in enumerate(works) if i % every == today or which == 'en' and '_' in w[1]]
wrong = 0
for w in works:
    trouble = (aozora if which == 'ja' else standard)(w[1], w[8])
    if trouble:
        wrong += 1
        print('::error::%s %s: %s' % (w[1], w[2], trouble))
    time.sleep(0.4)
print('%d works looked at, %d of them wrong' % (len(works), wrong))
sys.exit(1 if wrong else 0)
