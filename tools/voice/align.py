#!/usr/bin/env python3
"""Create sample-indexed CMU phone cues for a Grove Flite recording.

This helper runs in its own authoring process. It requires the system Flite
shared libraries but no Python packages. The exported game never runs it.
"""
from array import array
import argparse
import ctypes as ct
from ctypes.util import find_library
import json
import math
import os
from pathlib import Path
import sys
import subprocess
import tempfile
import wave

VOICES = ("slt", "rms", "awb", "kal", "kal16")
PHONES = frozenset(("aa ae ah ao aw ay b ch d dh eh er ey f g hh ih iy jh k "
                    "l m n ng ow oy p r s sh t th uh uw v w y z zh ax pau").split())
ALIASES = {"h#": "pau", "sil": "pau", "emph_sil": "pau", "axr": "er",
           "dx": "d", "em": "m", "en": "n", "el": "l", "hv": "hh",
           "nx": "n", "eng": "ng", "ux": "uw", "ix": "ih", "q": "t"}
RATE = 16000
MAX_SAMPLES = 120 * RATE
MAX_PHONES = 8192


def require(ok, message):
    if not ok:
        raise ValueError(message)


def samples(data):
    a = array("h")
    a.frombytes(data)
    if sys.byteorder != "little":
        a.byteswap()
    return a


def shared(name):
    # Names come only from the built-in allowlist. Resolve Flite using the
    # platform's library search path, never a path taken from dialogue.
    lib = find_library(name)
    if not lib:
        raise OSError("Missing shared library " + name)
    return ct.CDLL(lib, mode=ct.RTLD_GLOBAL)


def bind(lib, name, result, *args):
    fn = getattr(lib, name)
    fn.restype, fn.argtypes = result, args
    return fn


def synthesize(voice, text):
    """Get Segment targets and a reference waveform from the same utterance."""
    require(voice in VOICES, "Unknown Flite voice")
    require(text.strip() and len(text) <= 16384 and b"\0" not in text, "Invalid speech text")
    text.decode("utf-8")
    core = shared("flite")
    languages = [shared("flite_usenglish"), shared("flite_cmulex")]
    model = shared("flite_cmu_us_" + voice)
    ptr, string = ct.c_void_p, ct.c_char_p
    bind(core, "flite_init", ct.c_int)()
    register = bind(model, "register_cmu_us_" + voice, ptr, string)
    release = bind(model, "unregister_cmu_us_" + voice, None, ptr)
    destroy = bind(core, "delete_utterance", None, ptr)
    speak = bind(core, "flite_synth_text", ptr, string, ptr)
    relation = bind(core, "utt_relation", ptr, ptr, string)
    head = bind(core, "relation_head", ptr, ptr)
    label = bind(core, "item_feat_string", string, ptr, string)
    end = bind(core, "item_feat_float", ct.c_float, ptr, string)
    advance = bind(core, "item_next", ptr, ptr)
    audio = bind(core, "utt_wave", ptr, ptr)
    save = bind(core, "cst_wave_save_riff", ct.c_int, ptr, string)
    handle = register(None)
    require(handle, "Cannot register voice")
    utt = None
    try:
        utt = speak(text, handle)
        require(utt, "Cannot synthesize utterance")
        rel = relation(utt, b"Segment")
        require(rel, "No Segment relation")
        item = head(rel)
        phones = []
        while item:
            name = (label(item, b"name") or b"").decode("ascii").lower().rstrip("012")
            name = ALIASES.get(name, name)
            t = end(item, b"end")
            require(name in PHONES and math.isfinite(t) and 0 < t <= 200, "Invalid segment")
            require(len(phones) < MAX_PHONES and (not phones or t > phones[-1][0]),
                    "Invalid segment order or count")
            phones.append((t, name))
            item = advance(item)
        wav = audio(utt)
        require(phones and wav, "Empty recording")
        with tempfile.TemporaryDirectory(prefix="grove-flite-") as directory:
            filename = os.path.join(directory, "ref.wav")
            save(wav, os.fsencode(filename))
            with wave.open(filename, "rb") as f:
                rate, n = f.getframerate(), f.getnframes()
                require(f.getnchannels() == 1 and f.getsampwidth() == 2 and
                        rate in (8000, 16000) and 0 < n <= 200*rate, "Invalid waveform")
                reference = samples(f.readframes(n))
                require(len(reference) == n, "Truncated waveform")
            # FFmpeg and standalone Flite can use different diphone
            # resynthesis settings. Keep the Segment targets, but align the
            # actual backend's native waveform before tempo processing.
            if voice in ("kal", "kal16"):
                (Path(directory) / "script.txt").write_bytes(text)
                raw = subprocess.check_output(
                    ["ffmpeg", "-nostdin", "-loglevel", "error", "-f", "lavfi",
                     "-i", "flite=textfile=script.txt:voice=" + voice,
                     "-t", "200", "-f", "s16le", "-"], cwd=directory, timeout=20)
                require(0 < len(raw) <= 2*rate*200, "Invalid reference waveform")
                reference = samples(raw)
        return phones, reference, rate
    finally:
        if utt:
            destroy(utt)
        release(handle)


# Acoustic frames every five milliseconds. Envelope and spectral tilt over
# three frames distinguish vowels, noisy consonants and quiet intervals.
STEP = RATE // 200
RADIUS = 24  # local search window of +/- 120 ms around nominal speed


def features(pcm, rate, speed, pitch):
    period = rate * speed / 200
    frames = []
    previous = 0
    for i in range(math.ceil(len(pcm) / period)):
        a, b = round(i*period), min(round((i+1)*period), len(pcm))
        if b <= a:
            break
        power = tilt = 0
        for val in pcm[a:b]:
            power += val * val
            tilt += (val - previous) ** 2
            previous = val
        frames.append((power / (b-a), tilt / (b-a)))
    ref = max(1, sorted(x for x, _ in frames)[int(0.9*len(frames))])
    result = []
    for i in range(len(frames)):
        window = frames[max(0, i-1):i+2]
        power = sum(x for x, _ in window) / len(window)
        tilt = sum(y for _, y in window) / len(window)
        intensity = max(-8, math.log(max(1, power) / ref))
        color = min(1., max(-5., math.log(max(1, tilt)/max(1, power)) +
                             2*math.log(rate*pitch/RATE)))
        result.append((intensity, color))
    return result


def time_map(source, target):
    """Minimum-cost monotone correspondence, with constrained local drift."""
    width = 2*RADIUS+1
    # Estimate one offset per 15 ms of input. Changing the offset by at
    # most 10 ms per step keeps the map strictly increasing. No n-by-n table.
    costs = [0.0] * width
    history = []
    choices = [[(k, .35*abs(k-j)**1.5) for k in range(max(0,j-2), min(width,j+3))]
               for j in range(width)]
    for i in range(0, len(source), 3):
        a, tilt = source[i]
        back = bytearray(width)
        current = []
        for j, candidates in enumerate(choices):
            offset = j - RADIUS
            index = i + offset
            if 0 <= index < len(target):
                b, other = target[index]
                match = min(3., abs(a-b)) + .45*min(2., abs(tilt-other)) if min(a,b)>-7 else min(3.,abs(a-b))
            else:
                match = .05 if a < -6 else 2.
            best = math.inf
            for k, penalty in candidates:
                value = costs[k] + penalty
                if value < best:
                    best = value
                    back[j] = k
            current.append(best + match + .006 * abs(offset))
        costs = current
        history.append(back)
    j = costs.index(min(costs))
    offsets = []
    for row in reversed(history):
        offsets.append(j - RADIUS)
        j = row[j]
    return offsets[::-1]


def align(phones, source, rate, pcm, speed, pitch):
    require(.65 <= speed <= 1.5 and .75 <= pitch <= 1.35, "Invalid voice controls")
    require(len(phones) <= len(pcm) <= MAX_SAMPLES, "Invalid duration")
    expected = len(source) / rate / speed
    require(abs(len(pcm)/RATE - expected) < .20, "Unexpected recording duration")
    offsets = time_map(features(source, rate, speed, pitch), features(pcm, RATE, 1, 1))
    result = []
    previous = 0
    for i, (end, phone) in enumerate(phones):
        # Never force nominal Flite time to fill the whole recording. Diphone
        # voices can cut the final pause short. Only that final end is pinned.
        frame = end * 200 / speed
        j = min(len(offsets)-1, int(frame/3))
        delta = offsets[j]
        if j+1 < len(offsets):
            delta += (offsets[j+1] - offsets[j]) * (frame/3 - j)
        remaining = len(phones)-1-i
        endpoint = round((frame + delta)*STEP) if remaining else len(pcm)
        previous = max(previous+1, min(len(pcm)-remaining, endpoint))
        result.append([previous, phone])
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--voice", choices=VOICES, required=True)
    for name in ("text", "pcm", "out"):
        parser.add_argument("--" + name, type=Path, required=True)
    parser.add_argument("--speed", type=float, required=True)
    parser.add_argument("--pitch", type=float, required=True)
    args = parser.parse_args()
    with args.pcm.open("rb") as f:
        pcm = samples(f.read(2*MAX_SAMPLES+2))
    require(0 < len(pcm) <= MAX_SAMPLES, "Invalid audio length")
    with args.text.open("rb") as f:
        text = f.read(16385)
    result = align(*synthesize(args.voice, text), pcm, args.speed, args.pitch)
    with args.out.open("x", encoding="utf-8") as f:
        json.dump(result, f, separators=(",", ":"))


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, AttributeError, wave.Error, EOFError, subprocess.SubprocessError) as exc:
        print("Flite timing unavailable:", exc, file=sys.stderr)
        sys.exit(1)
