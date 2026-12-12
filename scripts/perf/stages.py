import sys, subprocess, xml.etree.ElementTree as ET
import argparse
parser = argparse.ArgumentParser(description="Summarize app-update, render, GPU, and frame-wait costs.")
parser.add_argument("trace")
parser.add_argument("--process", default="Notchda")
args = parser.parse_args()
trace = args.trace
def durations(schema, proc_filter=None):
    out = subprocess.run(['xcrun','xctrace','export','--input',trace,'--xpath',f'/trace-toc/run[@number="1"]/data/table[@schema="{schema}"]'],capture_output=True,text=True,check=True).stdout
    if not out.strip(): return []
    root = ET.fromstring(out); ids = {}; res = []
    for row in root.iter('row'):
        vals = []
        for el in row:
            if 'ref' in el.attrib: el = ids[el.attrib['ref']]
            elif 'id' in el.attrib: ids[el.attrib['id']] = el
            vals.append(el)
        if proc_filter and not any(args.process in (v.attrib.get('fmt','')) for v in vals): continue
        res.append(int(vals[1].text)/1e6)
    return sorted(res)
for schema, pf in [('hitches-updates', True), ('hitches-renders', False), ('hitches-gpu', False), ('hitches-framewait', False)]:
    d = durations(schema, pf)
    if not d: print(schema, 'none'); continue
    q = lambda p: d[min(len(d)-1, int(len(d)*p))]
    print(f'{schema:18s} n={len(d):4d} p50={q(.5):6.2f} p90={q(.9):6.2f} p99={q(.99):7.2f} max={d[-1]:7.1f} >8.3ms={sum(x>8.3 for x in d)}')
