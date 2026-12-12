import sys, xml.etree.ElementTree as ET, subprocess
import argparse
parser = argparse.ArgumentParser(description="Summarize compositor hitches from an attached trace.")
parser.add_argument("trace")
parser.add_argument("label", nargs="?")
parser.add_argument("--process", default="Notchda")
parser.add_argument("--seconds", type=float, help="actual recording duration; required for a comparable ms/s ratio")
parser.add_argument("--hist", action="store_true")
args = parser.parse_args()
if args.seconds is not None and args.seconds <= 0: parser.error("--seconds must be positive")
trace = args.trace
def table(schema):
    out = subprocess.run(['xcrun','xctrace','export','--input',trace,'--xpath',f'/trace-toc/run[@number="1"]/data/table[@schema="{schema}"]'],capture_output=True,text=True,check=True).stdout
    return ET.fromstring(out) if out.strip() else None
root = table('hitches')
ids = {}
rows = []
for row in root.iter('row') if root is not None else []:
    vals = []
    for el in row:
        if 'ref' in el.attrib: el2 = ids[el.attrib['ref']]
        else:
            el2 = el
            if 'id' in el.attrib: ids[el.attrib['id']] = el
        vals.append(el2)
    start = int(vals[0].text)/1e9; dur = int(vals[1].text)/1e6
    proc = vals[2].attrib.get('fmt','')
    issue = vals[7].attrib.get('fmt','') if len(vals) > 7 and vals[7].tag != 'sentinel' else ''
    rows.append((start, dur, proc, issue))
app = [r for r in rows if args.process in r[2]]
if not app: print('no hitches'); sys.exit()
span = max(r[0] for r in app) - min(r[0] for r in app) + 1e-9
total = sum(r[1] for r in app)
big = [r for r in app if r[1] > 33]
label = args.label or trace
ratio = f'{total / args.seconds:.2f}ms/s' if args.seconds else 'unavailable(use --seconds)'
print(f'{label}: hitches={len(app)} total={total:.0f}ms span={span:.1f}s ratio={ratio}  >33ms={len(big)} max={max(r[1] for r in app):.0f}ms')
for r in sorted(big, key=lambda r: -r[1])[:8]: print(f'   t={r[0]:.2f}s {r[1]:.0f}ms {r[3][:60]}')
if args.hist:
    import collections
    b = collections.Counter(round(r[1],1) for r in app); print('  dur hist:', sorted(b.items())[:12])
    t0 = min(r[0] for r in app); buckets = collections.defaultdict(float); counts = collections.Counter()
    for r in app: k = int((r[0]-t0)/0.5); buckets[k]+=r[1]; counts[k]+=1
    print('  per 0.5s (count/ms):', ' '.join(f'{k*0.5:.1f}:{counts[k]}/{buckets[k]:.0f}' for k in sorted(buckets)))
