"""Validate the ru catalog against pinned Deluxe-Sync sources."""
import sys,json,re,pathlib,collections
source=pathlib.Path(sys.argv[1])
root=pathlib.Path(__file__).resolve().parents[1]
folder=root/'localization/deluxe-sync-0.2.0.7'
english=json.loads((source/'i18n/en.json').read_text())
keys=set()
for f in source.glob('*.lua'):
    for m in re.finditer(r'\b_\(\s*("(?:\\.|[^"\\])*"|\x27(?:\\.|[^\x27\\])*\x27|\[\[.*?\]\])\s*\)',f.read_text(),re.S):
        t=m[1]
        try:k=json.loads(t) if t.startswith('"') else t[2:-2] if t.startswith('[[') else t[1:-1]
        except ValueError:continue
        keys.add(k)
target=folder/'deluxe-sync.koplugin/i18n/ru.json'
out=json.loads(target.read_text())
assert len(out)==407
assert english.keys()<=out.keys()
assert keys<=out.keys()
for k,v in out.items():
    assert collections.Counter(re.findall(r'%\d+',k))==collections.Counter(re.findall(r'%\d+',v)),(k,v)
    assert v.strip(),k
print(f'PASS {len(out)} translated entries; all {len(keys)} literal I18N calls covered; placeholders preserved')
