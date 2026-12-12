import sys, subprocess, xml.etree.ElementTree as ET
# Event offsets are seconds from trace start, not from the first reported hitch.
import argparse
parser = argparse.ArgumentParser(description="Summarize compositor hitches in specified transition windows (not display-link frames).")
parser.add_argument("trace")
parser.add_argument("label")
parser.add_argument("events", type=float, nargs="+")
parser.add_argument("--process", default="Notchda")
parser.add_argument("--window", type=float, default=0.8)
args = parser.parse_args()
trace, label, events = args.trace, args.label, args.events
out = subprocess.run(['xcrun','xctrace','export','--input',trace,'--xpath','/trace-toc/run[@number="1"]/data/table[@schema="hitches"]'],capture_output=True,text=True,check=True).stdout
root = ET.fromstring(out); ids = {}; rows = []
for row in root.iter('row'):
    vals = []
    for el in row:
        if 'ref' in el.attrib: el = ids[el.attrib['ref']]
        elif 'id' in el.attrib: ids[el.attrib['id']] = el
        vals.append(el)
    if args.process not in vals[2].attrib.get('fmt',''): continue
    rows.append((int(vals[0].text)/1e9, int(vals[1].text)/1e6))
res = []
for e in events:
    w = [d for t, d in rows if e <= t < e + args.window]
    res.append(f'{e:4.1f}s:{sum(d>16.7 for d in w)}/{sum(d>33 for d in w)}/max{max(w) if w else 0:.0f}')
print(label, 'hitches>16.7ms/>33ms/max(ms)', ' '.join(res))
