# Speech timing in Grove

When a voice is prepared, Grove converts the actual rendered speech into a sequence of mouth cues. The same text spoken at different speeds can have different cue times. A volume-only edit reuses the track. A quiet **M** needs closed lips, while an **OO** needs rounding even when both sounds are equally loud.

## What runs where

**During authoring** the existing voice renderer uses FFmpeg with the Flite filter. The [timing helper](../tools/voice/align.py) uses Python 3 and the system Flite shared libraries through Python’s standard library. It was tested on Linux with Flite 2.2. The clear and warm voices also use FFmpeg to render their timing references. The interpreter must be available as `python3`, and the shared libraries for Flite, US English, the CMU lexicon and the selected voice must be discoverable. Some FFmpeg installations include a built-in synthesizer without exposing its shared libraries. In that case Grove may prepare audio without obtaining a timing track. The preparation report identifies missing timings. Newly generated tracks cover the five English voices shipped with the Flite setup. Edited subtitles alone do not change the voice being aligned.

**During play** Godot reads the precomputed `.gphones` sidecar paired with the `.gvoice` recording. It checks the synthesis key, waveform digest, record structure and integrity digest before using any event. A valid track already in the game needs no synthesizer, Python, network or account. When a track is missing or rejected, available speech can still drive the jaw by volume. This fallback cannot distinguish consonants and rounded vowels.

## How timing is calculated

1. Flite provides its own ordered Segment relation for the spoken text and the selected voice. It includes the phonetic labels and target end times, including pauses. The helper obtains a corresponding unprocessed waveform from the utterance. For the two diphone voices, clear and warm, standalone Flite and FFmpeg can select different resynthesis settings. The helper retains Flite’s target times and renders the reference waveform with FFmpeg’s Flite filter for those voices. This is the same backend that produces the playable recording.
2. Speed determines an initial mapping into the final audio. Pitch correction and the two tempo filters in [the voice renderer](../addons/grove/bake.gd) can move individual sounds relative to that estimate.
3. The helper samples energy and a measure of high-frequency content every 5 ms, using a 15 ms neighborhood. It compares the source with the actual rendered recording inside a ±120 ms band. A dynamic program finds a monotone mapping and penalizes abrupt timing changes. This prevents a later phoneme from moving ahead of an earlier one.
4. Each cue has a lowercase CMU phone label and an exclusive end sample in the final 16 kHz mono waveform. The end of the last cue exactly matches the audio length. Grove’s [phoneme player](../runtime/phonemes.gd) maps those labels to mouth shapes. It can find the current shape from a playback time without advancing one event per rendered frame.

The helper expects the same Flite voice and original transcript that generated the clip. It does not transcribe recordings or provide forced alignment for arbitrary actors, foreign-language recordings or other speech engines.

## Independent waveform comparison

The [saved report](measurements/05H-voice-timing.json) covers three original phrases, five voices and five combinations of speed and pitch. The combinations were (1, 1), (0.65, 0.75), (1.5, 1.35), (0.65, 1.35) and (1.5, 0.75). Each recording was produced by FFmpeg. The probe ran the real command-line helper in a fresh isolated Python process for each one.

All 75 tracks preserved the phone order, with 2,025 strictly ordered events in total and the final end sample correct on every track. The [test](measurements/voice_timing.py) also compared the proposed cue times with independent waveform landmarks.

| Measure | Speed-only estimate | Grove aligned track |
| --- | ---: | ---: |
| Median absolute difference | 15.56 ms | 2.34 ms |
| 95th percentile | 57.27 ms | 13.67 ms |

**Coverage and exceptions.** The waveform test found a distinct acoustic match for 1,128 of 1,950 internal phone boundaries. The remaining 822 were unscored. One match differed by over 40 ms. It occurred in the warm voice at 1.5× speed and 0.75× pitch, with a 110.25 ms difference. The independent matcher placed this IH landmark at sample 16,739, before its preceding ER landmark at 17,839. Grove placed them in order at 17,981 and 18,503. The report retains the outlier, but the reversal makes its interpretation uncertain.

At default speed and pitch, 254 of 390 internal boundaries matched, the median difference was 1.25 ms and the maximum was 14.69 ms. These differences can include both actual timing error and ambiguity in waveform matching.

| Voice | Matched boundaries | Median | 95th percentile | Maximum |
| --- | ---: | ---: | ---: | ---: |
| Bright · slt | 137 | 2.63 ms | 18.10 ms | 33.06 ms |
| Deep · rms | 214 | 2.47 ms | 12.69 ms | 27.94 ms |
| Calm · awb | 256 | 2.66 ms | 9.27 ms | 25.31 ms |
| Clear · kal | 266 | 2.16 ms | 14.73 ms | 38.63 ms |
| Warm · kal16 | 255 | 2.00 ms | 13.49 ms | 110.25 ms |

### What the comparison can establish

A second FFmpeg render stops after the pitch and resampling stages. At each nonfinal native phone boundary the probe extracts a 20 ms window from this intermediate waveform, accounting for pitch. It searches the final audio within ±150 ms of the nominal speed-based prediction. The search has no access to the aligned cue times. It uses sample-level normalized cross-correlation, whereas Grove uses smoothed acoustic features. Windows below 32 RMS units in 16-bit audio, with correlation below 0.80, or with a competing peak more than 15 ms away and within 0.08 of the best score, are excluded. Both timing methods are compared on exactly the same retained boundaries.

This comparison measures how well the engine follows time shifts introduced by audio processing. Both methods start from the same Flite phone sequence. The experiment cannot validate Flite’s pronunciation or its native segmentation against human annotations. It also does not measure a device’s speaker-to-screen latency, visual naturalness or subtitle translation accuracy.

### Reproduce the comparison

Run these commands in the project folder. The first checks hashes, the test matrix and summary statistics using only Python. The second creates a new report and also requires NumPy for the independent correlation probe, FFmpeg and the native voice libraries. Choose an unused filename. Only the second command synthesizes audio.

```sh
python3 docs/measurements/voice_timing.py --check docs/measurements/05H-voice-timing.json
python3 docs/measurements/voice_timing.py --report local-voice-timing.json
```

The report records the exact input phrases and includes every matched event index, phone, nominal sample, waveform match sample and aligned cue sample. Divide sample differences by 16 to obtain milliseconds. Library versions and platforms can affect the generated waveform.

## Timing of the shipped examples

The [bundled clip audit](measurements/05H-shipped-timing.json) reads the actual audio files and their paired timing sidecars. For each original English line and alternate it verifies the recipe identity, payload digests, label sequence, event order and last sample. The [probe](measurements/shipped_timing.py) synthesizes an independent reference only to locate sound landmarks. It never replaces the distributed clip or cue data.

| Example | Spoken tracks | Matched boundaries | Median | 95th percentile | Maximum |
| --- | ---: | ---: | ---: | ---: | ---: |
| Night Signal | 4 | 46 / 115 | 1.38 ms | 6.00 ms | 6.94 ms |
| Sun Archive | 3 | 75 / 144 | 1.38 ms | 5.71 ms | 12.81 ms |
| Signal Atlas | 2 | 65 / 79 | 1.38 ms | 3.19 ms | 7.25 ms |
| All examples | 9 | 186 / 338 | 1.38 ms | 4.78 ms | 12.81 ms |

These nine recordings contain 347 cues. The comparison could not resolve 152 of the internal boundaries. Signal Atlas uses both warm-voice tracks. On their 65 matching boundaries, the speed-only comparison measured 21.75 ms at the 95th percentile. Replacing the standalone reference waveform with the matching FFmpeg reference reduced the aligned discrepancy from 38.76 ms to 3.19 ms at that percentile. The change left every recorded audio file and the other seven cue tracks byte-identical.

To verify these particular files with Python or remeasure using the same audio dependencies as above, run the corresponding command.

```sh
python3 docs/measurements/shipped_timing.py --check docs/measurements/05H-shipped-timing.json
python3 docs/measurements/shipped_timing.py --report local-shipped-timing.json
```
