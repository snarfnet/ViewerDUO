#!/usr/bin/env python3
"""Makes ViewerDUO/Resources/aozora.tsv, the catalogue behind the classics shelf.

usage: make_aozora.py <list_person_all_extended_utf8.zip> <texts> <out>

The list is the one Aozora Bunko publishes for this purpose (https://www.aozora.gr.jp/index_pages/person_all.html).
<texts> is a clone of https://github.com/aozorahack/aozorabunko_text and is only used to count characters.
Works still under copyright are left out. Of several versions of a work the one in modern spelling is kept.

Persons come first, one a line: number, name, reading, year of death. After an empty line follow the works:
card/file, title, subtitle, reading (if it differs), authors, translators, spelling (0 new characters and kana, 1 new and old,
2 old and new, 3 both old, 4 other), K for children's books, hundreds of characters.
"""
import csv, io, os, re, sys, unicodedata, zipfile
from multiprocessing import Pool

LEGEND = re.compile(r'^-{20,}\s*\n【テキスト中に現れる記号について】[\s\S]{0,3000}?\n-{20,}[ \t]*$', re.M)
NOTES = re.compile(r'《[^》]*》|［＃[^］]*］|｜|\s')
SPELLING = ['新字新仮名', '新字旧仮名', '旧字新仮名', '旧字旧仮名', 'その他']
KNOWN_AS = {'芥川竜之介': '芥川龍之介'}


def count(path):
    text = open(path, 'rb').read().decode('cp932', 'replace').replace('\r\n', '\n')
    legend = LEGEND.search(text[:5000])
    if legend:
        text = text[legend.end():]
    end = max(text.rfind('\n底本：'), text.rfind('\n底本:'))
    if end > 0 and text.count('\n', end) < 120:
        text = text[:end]
    return int(re.match(r'\d+', os.path.basename(path)).group()), len(NOTES.sub('', text))


def lengths(folder):
    paths = [os.path.join(d, f) for d, _, fs in os.walk(folder) for f in fs if re.match(r'\d+.*\.txt$', f)]
    out = {}
    with Pool() as pool:
        for work, n in pool.imap_unordered(count, paths, 64):
            out[work] = max(n, out.get(work, 0))
    return out


def name(row):
    family, given = row[15], row[16]
    if given and re.fullmatch(r'[ァ-ヶー・＝\s]+', family):
        return given + '・' + family
    return KNOWN_AS.get(family + given, family + given)


def plain(title):
    title = re.sub(r'^〔([^〕]+)〕$', r'\1', title.strip())
    return re.sub(r'^『([^』]+)』$', r'\1', title).replace('\t', ' ')


def main(source, texts, out):
    archive = zipfile.ZipFile(source)
    rows = list(csv.reader(io.StringIO(archive.read(archive.namelist()[0]).decode('utf-8-sig'))))[1:]
    works = {}
    for r in rows:
        if r[10] == 'なし' and r[26] == 'なし' and re.match(r'https?://www\.aozora\.gr\.jp/cards/\d+/files/\d+[^/]*\.zip$', r[45]):
            works.setdefault(r[0], []).append(r)
    size = lengths(texts)
    kept = {}
    for number, people in works.items():
        r = people[0]
        authors = [p for p in people if p[23] == '著者'] or [p for p in people if p[23] != '翻訳者'] or people
        translators = [p for p in people if p[23] == '翻訳者' and p not in authors]
        key = (plain(r[1]), r[4].strip(), tuple(p[14] for p in authors), tuple(p[14] for p in translators))
        spelling = SPELLING.index(r[9]) if r[9] in SPELLING else 4
        if key not in kept or spelling < kept[key][0]:
            kept[key] = (spelling, r, authors, translators)
    persons = {}
    for _, _, authors, translators in kept.values():
        for p in authors + translators:
            persons[p[14]] = p
    order = sorted(persons.values(), key=lambda p: (p[19], p[20], p[14]))
    index = {p[14]: i for i, p in enumerate(order)}
    lines = []
    for p in order:
        lines.append('\t'.join([str(int(p[14])), name(p), (p[17] + p[18]).strip(), p[25][:4]]))
    lines.append('')
    for (title, subtitle, _, _), (spelling, r, authors, translators) in sorted(kept.items(), key=lambda k: (k[1][1][3], k[0])):
        card, file = re.search(r'cards/0*(\d+)/files/(.+)\.zip$', r[45]).groups()
        n = size.get(int(r[0]), 0)
        reading = r[2].strip()
        if unicodedata.normalize('NFKC', reading) == unicodedata.normalize('NFKC', title):
            reading = ''
        lines.append('\t'.join([card + '/' + file, title, subtitle.replace('\t', ' '), reading,
                                ','.join(str(index[p[14]]) for p in authors), ','.join(str(index[p[14]]) for p in translators),
                                str(spelling), 'K' if 'K' in r[8] else '', str(max(1, round(n / 100))) if n else '']).rstrip('\t'))
    open(out, 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
    print(len(order), 'persons', len(kept), 'works of', len(works), sum(1 for l in lines), 'lines', os.path.getsize(out), 'bytes')


if __name__ == '__main__':
    main(*sys.argv[1:4])
