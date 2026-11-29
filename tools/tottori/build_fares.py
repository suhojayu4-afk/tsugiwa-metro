"""Fares for the Tottori map (assets/cities/tottori/fares.json) from the
researched tables in tools/data/tottori_fares_src.json (JR West fare and
express tables, operating km of each line, 若桜鉄道 and 智頭急行 fares, where
ICOCA works; sources listed in that file).

  python -X utf8 tools/tottori/build_fares.py
"""
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = json.load(open(os.path.join(ROOT, 'tools', 'data', 'tottori_fares_src.json'), encoding='utf-8'))
CITY = os.path.join(ROOT, 'assets', 'cities', 'tottori')
stations = json.load(open(os.path.join(CITY, 'stations.json'), encoding='utf-8'))
by_name = {s['name']['ja']: s['id'] for s in stations}
# The sources write ケ where the station list has ヶ (弓ヶ浜).
by_name.update({k.replace('ヶ', 'ケ'): v for k, v in list(by_name.items())})

# Our lines over the researched ones (the expresses run over these).
PHYSICAL = {'tottori.sanin': '山陰本線', 'tottori.sakai': '境線', 'tottori.inbi': '因美線', 'tottori.hakubi': '伯備線'}


def km_of(src_line):
    out = {}
    for name, km in SRC['km'][src_line].items():
        if name.startswith('_'):
            continue
        sid = by_name.get(name)
        if sid:
            out[sid] = km
    return out


lines = {}
for lid, src in PHYSICAL.items():
    lines[lid] = {'kind': SRC['kind'][src], 'km': km_of(src)}
# 伯備線 trains run on to 米子 over 山陰本線 (伯耆大山–米子, which is on the 山陰本線 table already).


def pairs(table):
    out = {}
    for key, yen in table.items():
        a, b = key.split('-')
        ia, ib = by_name.get(a), by_name.get(b)
        if ia and ib:
            out[f'{ia}|{ib}'] = yen
            out[f'{ib}|{ia}'] = yen
    return out


wakasa = pairs(SRC['wakasa']['pairs'])
chizu = by_name['智頭']
chizukyu = {}
for name, yen in SRC['chizukyu']['fromChizu'].items():
    sid = by_name.get(name)
    if sid:
        chizukyu[f'{chizu}|{sid}'] = yen
        chizukyu[f'{sid}|{chizu}'] = yen
# Between two stations both past 智頭 on the map (恋山形–山郷): the nearer one's fare from 智頭 is not right;
# use the larger of the two fares from 智頭 as a cautious guess is wrong too, so leave it out.

ic_src = SRC['ic']
ic = {
    'tottori.sakai': 'yes',
    'tottori.sanin': 'partly',
    'tottori.inbi': 'no',
    'tottori.hakubi': 'no',
    'tottori.wakasa': 'no',
    'tottori.chizukyu': 'no',
    'tottori.matsukaze': 'partly',
    'tottori.hakuto': 'partly',
    'tottori.yakumo': 'no',
}
ex = SRC['expressFee']
out = {
    'asOf': SRC['asOf'],
    'currency': 'JPY',
    'jr': {'trunk': SRC['jrFare']['trunk'], 'local': SRC['jrFare']['local'], 'kanzan': 1.1},
    'express': {
        'lines': ['tottori.matsukaze', 'tottori.hakuto', 'tottori.yakumo'],
        'unreserved': ex['unreserved'],
        'reservedExtra': ex['reservedExtra'],
    },
    'lines': lines,
    'junctions': [by_name[n] for n in ('米子', '伯耆大山', '鳥取', '郡家', '智頭') if n in by_name],
    'pairs': {'tottori.wakasa': wakasa, 'tottori.chizukyu': chizukyu},
    'ic': ic,
    'sources': SRC['sources'],
}
json.dump(out, open(os.path.join(CITY, 'fares.json'), 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))
print('fares.json', {k: len(v['km']) for k, v in lines.items()}, 'wakasa', len(wakasa) // 2, 'chizukyu', len(chizukyu) // 2)
missing = [s['name']['ja'] for s in stations if not any(s['id'] in v['km'] for v in lines.values())
           and not any(k.startswith(s['id'] + '|') for k in list(wakasa) + list(chizukyu))]
print('stations with no fare data:', missing)
