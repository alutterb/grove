#!/usr/bin/env python3
"""Audit the original audio and timing sidecars bundled in three English examples."""
import argparse
import hashlib
import json
from pathlib import Path
import platform
import re
import statistics
import struct
import subprocess
import sys
import tempfile

import voice_timing as timing

HERE = Path(__file__).resolve()
ROOT = HERE.parents[2]
VOICES = ROOT / 'voice'
# Reconstruct the keys from the source text and the profiles in these briefs.
# Fail on missing, renamed or unexpected lines rather than quietly skipping.
EXAMPLES = {
    "sun_archive": {"Welcome": ("slt", .94), "Hint": ("rms", 1.), "Clue": ("slt", .94)},
    "signal_atlas": {"Crossing": ("kal16", 1.), "Farewell": ("kal16", 1.)},
    "night_signal": {"Signal": ("slt", 1.), "Reply": ("rms", 1.),
                     "Home": ("slt", 1.), "Morning": ("slt", 1.)},
}
PHONES = ("pau aa ae ah ao aw ax ay b ch d dh eh er ey f g hh ih iy jh k l m n ng "
          "ow oy p r s sh t th uh uw v w y z zh").split()


def tracks():
    for name, profiles in EXAMPLES.items():
        brief = ROOT / 'examples' / (name + '.brief.txt')
        lines = re.findall(r'^Add (?:a line named|variant) (\w+) [^\n]*?: "([^"\n]+)"',
                           brief.read_text(encoding='utf-8'), re.MULTILINE)
        timing.require([label for label, _ in lines] == list(profiles), "Check source lines")
        for label, text in lines:
            voice, speed = profiles[label]
            descriptor = ["GROVEV01", voice, 16000, "%.7f" % speed, text]
            key = hashlib.sha256(json.dumps(descriptor, separators=(',', ':')).encode()).hexdigest()
            clip = (VOICES / (key + '.gvoice')).read_bytes()
            pcm = clip[72:]
            cue = (VOICES / (key + '.gphones')).read_bytes()
            identity = bytes.fromhex(key) + hashlib.sha256(pcm).digest()
            timing.require(clip[:72] == b'GROVEV01' + identity and len(pcm) % 2 == 0, "Invalid audio")
            timing.require(cue[:72] == b'GROVEP01' + identity and
                           hashlib.sha256(cue[:-32]).digest() == cue[-32:], "Invalid timing sidecar")
            events = [(end, PHONES[phone]) for end, phone in struct.iter_unpack('<IB', cue[72:-32])]
            timing.require(0 < events[0][0] and events[-1][0]*2 == len(pcm) and
                           all(a[0] < b[0] for a, b in zip(events, events[1:])), "Invalid timeline")
            record = dict(example=name, line=label, key=key, voice=voice, speed=speed, pitch=1.,
                          samples=len(pcm)//2, events=len(events), brief_sha256=timing.sha(brief),
                          clip_sha256=hashlib.sha256(clip).hexdigest(), cue_sha256=hashlib.sha256(cue).hexdigest())
            yield record, text, events, pcm


def observe(info, text, events, pcm):
    import numpy as np
    import align
    phones, _, _ = align.synthesize(info['voice'], text.encode())
    timing.require([n for _, n in phones] == [n for _, n in events], "Native label mismatch")
    # Only the pre-tempo waveform is synthesized. The recording and events
    # under test come directly from the distributed files.
    with tempfile.TemporaryDirectory() as td:
        (Path(td)/'script.txt').write_text(text, encoding='utf-8')
        raw = subprocess.check_output(
            ['ffmpeg', '-v', 'error', '-nostdin', '-f', 'lavfi', '-i',
             'flite=textfile=script.txt:voice='+info['voice'], '-af',
             'aresample=16000,asetrate=16000,aresample=16000', '-ar', '16000',
             '-ac', '1', '-f', 's16le', '-'], cwd=td, timeout=30)
    reference = np.frombuffer(raw, '<i2').astype(float)
    output = np.frombuffer(pcm, '<i2').astype(float)
    matches = []
    for i, ((t, phone), (end, _)) in enumerate(zip(phones[:-1], events[:-1])):
        nominal = round(t*16000/info['speed'])
        witness = timing.witness(reference, output, round(t*16000), nominal)
        if witness is not None:
            matches.append([i, phone, nominal, witness, end])
    return dict(**info, matches=matches)


def summary(rows):
    observed = []
    baseline = []
    count = 0
    for row in rows:
        count += row['events']
        observed.extend(abs(end-pos)/16 for _, _, _, pos, end in row['matches'])
        baseline.extend(abs(nom-pos)/16 for _, _, nom, pos, _ in row['matches'])
    p95 = lambda x: round(statistics.quantiles(x, n=100, method='inclusive')[94], 4)
    return dict(clips=len(rows), events=count, boundaries=count-len(rows), matched=len(observed),
                median_ms=statistics.median(observed), p95_ms=p95(observed), worst_ms=max(observed),
                nominal_p95_ms=p95(baseline), nominal_median_ms=statistics.median(baseline))


def summarize(rows):
    result = summary(rows)
    for name in EXAMPLES:
        result[name] = summary([r for r in rows if r["example"] == name])
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument('--report', type=Path)
    group.add_argument('--check', type=Path)
    args = parser.parse_args()
    hashes = dict(probe_sha256=timing.sha(HERE), matcher_sha256=timing.sha(timing.PROBE),
                  align_sha256=timing.sha(timing.ALIGN))
    if args.check:
        report = json.loads(args.check.read_bytes())
        rows = report['rows']
        timing.require(all(report[k] == v for k, v in hashes.items()), "Source changed")
        timing.require(len(rows) == sum(map(len, EXAMPLES.values())), "Missing a line")
        for row, (info, _, events, _) in zip(rows, tracks()):
            timing.require(all(row[k] == v for k, v in info.items()), "Recording changed")
            last = -1
            for i, phone, nominal, pos, end in row['matches']:
                timing.require(last < i < len(events)-1 and (end, phone) == events[i] and
                               0 < pos < row['samples'] and abs(pos-nominal) <= 2400, "Invalid witness")
                last = i
        timing.require(summarize(rows) == report['result'], "Summary changed")
    else:
        sys.path.insert(0, str(timing.ALIGN.parent))
        import numpy as np
        rows = [observe(*entry) for entry in tracks()]
        report = dict(**hashes, rows=rows, result=summarize(rows), numpy=np.__version__,
                      python=platform.python_version(), platform=platform.system(),
                      ffmpeg=subprocess.check_output(['ffmpeg', '-version'], text=True).splitlines()[0],
                      columns=['index', 'phone', 'nominal', 'witness', 'cue'])
        with args.report.open('x', encoding='utf-8') as f:
            f.write(json.dumps(report, separators=(',', ':'))+'\n')
    print(json.dumps(report['result'], sort_keys=True))


if __name__ == '__main__':
    main()
