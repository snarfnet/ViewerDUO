#!/usr/bin/env python3
"""Looks whether the works named in the app can still be fetched, and whether they begin with the words the app shows.

Usage: scripts/check_classics.py ja|en [every]
"ja" fetches the files of Aozora Bunko (a few kilobytes each), "en" only asks Standard Ebooks whether the books are there.
With `every` = 5 only every fifth work is looked at. One request at a time, with a pause after each.
"""
import io
import re
import sys
import time
import urllib.error
import urllib.request
import zipfile

AGENT = 'Mozilla/5.0 (link check)'
which, every = sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 1


def plain(text):
    """Without ruby and notes; only what is read, so that spaces and line breaks make no difference."""
    text = re.sub(r'※?［＃[^］]*］|《[^》]*》|｜', '', text)
    return re.sub(r'[\s　※…―]', '', text)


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
    start = plain(opening.replace('⏎', ''))[:12]
    return None if start in plain(text) else 'does not contain “%s”' % start


def standard(path, _):
    status, headers, _ = ask('https://standardebooks.org/ebooks/%s/downloads/%s.epub?source=download' % (path, path.replace('/', '_')), 'HEAD')
    size, kind = int(headers.get('Content-Length') or 0), headers.get('Content-Type', '')
    print('  %-90s %d %s %.1f MB' % (path, status, kind, size / 1e6))
    return None if status == 200 and 'epub' in kind else 'status %d, %s' % (status, kind)


works = [line.split('\t') for line in open('ViewerDUO/Resources/openings_%s.tsv' % which, encoding='utf-8').read().split('\n') if line]
wrong = 0
for w in works[::every]:
    trouble = (aozora if which == 'ja' else standard)(w[1], w[8])
    if trouble:
        wrong += 1
        print('::error::%s %s: %s' % (w[1], w[2], trouble))
    time.sleep(0.4)
print('%d works looked at, %d of them wrong' % (len(works[::every]), wrong))
sys.exit(1 if wrong else 0)
