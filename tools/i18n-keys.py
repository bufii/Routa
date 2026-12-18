#!/usr/bin/env python3
"""Llista tots els textos de l'app que cal traduir (claus de Resources/translations.json).
   Ús: python3 tools/i18n-keys.py            → escriu les claus, una per línia
       python3 tools/i18n-keys.py --check    → diu quines claus falten a cada idioma"""
import re, glob, json, sys

def tr_keys(src):
    keys = []
    i = 0
    while True:
        i = src.find('tr("', i)
        if i < 0: break
        if i > 0 and (src[i-1].isalnum() or src[i-1] == '_'): i += 1; continue
        j = i + 4; key = ''
        while src[j] != '"':
            if src.startswith('\\(', j):           # interpolació: busca el parèntesi que la tanca
                depth = 1; j += 2
                while depth:
                    if src[j] == '(': depth += 1
                    elif src[j] == ')': depth -= 1
                    elif src[j] == '"':               # text dins la interpolació
                        j = src.index('"', j + 1)
                    j += 1
                key += '%@'; continue
            if src[j] == '\\':
                key += {'n': '\n', '"': '"', '\\': '\\'}.get(src[j+1], src[j+1]); j += 2; continue
            key += src[j]; j += 1
        keys.append(key); i = j
    return keys

keys = []
for f in sorted(glob.glob('Sources/*.swift')):
    keys += tr_keys(open(f).read())
# Textos que arriben com a variables i es tradueixen amb loc().
for m in json.load(open('Resources/headphones.json')):
    keys.append(m['name'])
    for p in m.get('presets', []): keys += [p['name'], p['detail']]
lit = re.compile(r'(?:name|detail): "([^"]+)"|\("([^"\\]+)", [\[{.]')
for f in ['Sources/Presets.swift', 'Sources/Apps.swift', 'Sources/Theme.swift']:
    for a, b in lit.findall(open(f).read()): keys.append(a or b)
keys += ['So', 'Apps i sortides', 'Avançat', 'Importat']
seen = []; [seen.append(k) for k in keys if k not in seen and re.search(r'[A-Za-zÀ-ú]', k)]

if '--check' in sys.argv:
    t = json.load(open('Resources/translations.json'))
    for lang, table in t.items():
        miss = [k for k in seen if k not in table and re.search(r'[a-zà-ú]{3}', k) and not k.startswith(('Sony', 'Apple', 'Bose', 'Samsung', 'Ultimate'))]
        extra = [k for k in table if k not in seen]
        print(lang, len(table), 'falten', len(miss), 'sobren', len(extra))
        for k in miss[:20]: print('   falta:', repr(k))
else:
    for k in seen: print(json.dumps(k, ensure_ascii=False))
