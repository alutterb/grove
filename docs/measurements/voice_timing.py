#!/usr/bin/env python3
"""Measure Grove's time mapping on held-out waveform windows.

Run with --report path.json to collect data (requires NumPy and FFmpeg).
Use --check path.json to verify the event counts, statistics and source
hashes of a saved report using Python alone. See ../ALIGNMENT.md.
"""
import argparse
import hashlib
import json
from pathlib import Path
import platform
import statistics
import subprocess
import sys
import tempfile

PROBE = Path(__file__).resolve()
ALIGN = PROBE.parents[2] / 'tools/voice/align.py'
TEXTS = ["What? Milk is my favorite. May I have another?",
         "Blue paper, bright moon. Follow me home.",
         "Please move the big yellow box."]
PROFILES = ["slt", "rms", "awb", "kal", "kal16"]
CONTROLS = [(1., 1.), (.65, .75), (1.5, 1.35), (.65, 1.35), (1.5, .75)]
RATE = 16000


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def require(ok, message):
    if not ok:
        raise ValueError(message)


def witness(reference, output, source_idx, nominal):
    """Local normalized cross-correlation without access to predicted cues."""
    import numpy as np
    half = 160
    if source_idx < half or source_idx+half > len(reference):
        return None
    ref = reference[source_idx-half:source_idx+half]
    if np.mean(ref*ref) < 32**2:
        return None
    ref = ref - ref.mean()
    start = max(0, nominal-2400-half)
    end = min(len(output), nominal+2400+half)
    line = output[start:end]
    if len(line) < 2*half or ref @ ref < 1:
        return None

    def sums(x):
        total = np.cumsum(np.r_[0., x])
        return total[2*half:] - total[:-2*half]

    var = sums(line**2)-sums(line)**2/(2*half)
    coef = np.correlate(line, ref) / np.sqrt((ref @ ref) * np.maximum(1, var))
    pos = np.argmax(coef)
    best = coef[pos]
    if best < .80:
        return None
    competitors = coef[np.abs(np.arange(len(coef))-pos) > 240]
    if competitors.size and best-competitors.max() < .08:
        return None
    return int(start + pos + half)


def run(voice, speed, pitch, phrase):
    import numpy as np
    import align
    text = TEXTS[phrase]
    phones, _, _ = align.synthesize(voice, text.encode())
    tempo = (speed/pitch)**.5
    first = 'aresample=16000,asetrate=%d,aresample=16000' % (pitch*RATE)
    post = 'atempo=%.8f,atempo=%.8f,loudnorm=I=-18:TP=-1.5:LRA=11' % (tempo, tempo)
    with tempfile.TemporaryDirectory() as td:
        root = Path(td)
        (root/'script.txt').write_text(text, encoding='utf-8')

        def render(filters):
            return subprocess.check_output(
                ['ffmpeg', '-loglevel', 'error', '-nostdin', '-f', 'lavfi',
                 '-i', 'flite=textfile=script.txt:voice=' + voice, '-af', filters,
                 '-ar', str(RATE), '-ac', '1', '-f', 's16le', '-'], cwd=root, timeout=30)

        reference = np.frombuffer(render(first), '<i2').astype(float)
        actual = render(first+','+post)
        (root/'clip.pcm').write_bytes(actual)
        subprocess.run([sys.executable, '-I', str(ALIGN), '--voice', voice,
                        '--speed', str(speed), '--pitch', str(pitch), '--text', 'script.txt',
                        '--pcm', 'clip.pcm', '--out', 'events.json'], cwd=root, check=True, timeout=30)
        events = json.loads((root/'events.json').read_bytes())
        output = np.frombuffer(actual, '<i2').astype(float)

    require(len(events) == len(phones) and events[-1][0] == len(output), "Incomplete cue track")
    require(all(0 < r[0] <= len(output) and r[1] == p[1] for r, p in zip(events, phones)),
            "Phone mismatch")
    require(all(a[0] < b[0] for a, b in zip(events, events[1:])), "Nonmonotonic cue track")
    matches = []
    for i, ((t, phone), (e, _)) in enumerate(zip(phones[:-1], events[:-1])):
        nominal = round(t*RATE/speed)
        pos = witness(reference, output, round(t*RATE/pitch), nominal)
        if pos is not None:
            matches.append([i, phone, nominal, pos, e])
    return dict(phrase=phrase, voice=voice, speed=speed, pitch=pitch, samples=len(output),
                events=len(events), matches=matches)


def summary(rows):
    cases = [(i, v, s, p) for i in range(len(TEXTS)) for v in PROFILES for s, p in CONTROLS]
    require([(r['phrase'], r['voice'], r['speed'], r['pitch']) for r in rows] == cases, "Incomplete matrix")
    measured = []
    baseline = []
    events = 0
    for r in rows:
        events += r['events']
        prev = -1
        for i, _, nominal, pos, e in r['matches']:
            require(prev < i < r['events']-1 and 0 < pos < r['samples'] and
                    0 < e < r['samples'] and abs(pos-nominal) <= 2400, "Invalid landmark")
            prev = i
            measured.append(abs(pos-e)/16)
            baseline.append(abs(pos-nominal)/16)
    require(len(measured) > 0, "No waveform landmarks")

    def p95(x):
        return round(statistics.quantiles(x, n=100, method="inclusive")[94], 4)

    return dict(clips=len(rows), events=events, boundaries=events-len(rows), matched=len(measured),
                median_ms=statistics.median(measured), p95_ms=p95(measured), worst_ms=max(measured),
                nominal_p95_ms=p95(baseline), nominal_median_ms=statistics.median(baseline))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument('--report', type=Path)
    group.add_argument('--check', type=Path)
    args = parser.parse_args()
    if args.check:
        report = json.loads(args.check.read_bytes())
        require(report["align_sha256"] == sha(ALIGN) and report["probe_sha256"] == sha(PROBE),
                "Source mismatch")
        require(report['texts'] == TEXTS and report['result'] == summary(report['rows']),
                "Timing summary mismatch")
    else:
        sys.path.insert(0, str(ALIGN.parent))
        import numpy as np
        rows = [run(v, s, p, i) for i in range(len(TEXTS)) for v in PROFILES for s, p in CONTROLS]
        report = dict(align_sha256=sha(ALIGN), probe_sha256=sha(PROBE), platform=platform.system(),
                      python=platform.python_version(), numpy=np.__version__, texts=TEXTS,
                      ffmpeg=subprocess.check_output(['ffmpeg', '-version'], text=True).splitlines()[0],
                      result=summary(rows), columns=['index', 'phone', 'nominal', 'witness', 'cue'], rows=rows)
        with args.report.open('x', encoding='utf-8') as f:
            f.write(json.dumps(report, separators=(',', ':'))+'\n')
    print(json.dumps(report['result'], sort_keys=True))


if __name__ == '__main__':
    main()
