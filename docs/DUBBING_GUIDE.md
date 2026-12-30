# Dubbing Guide

Dubbing Studio turns a video or audio file into speech in another language with
your chosen voices. Each step is a separate, correctable stage. The workflow is
built so you can review and fix each step before the next one.

> Important: TTS does not change lip movement. VELORA gives you matching timing
> and subtitles, but not visual lip sync. Lip sync needs separate models and is
> not part of this build.

## Before you start

| Step | Needs | Status on the dev machine |
| --- | --- | --- |
| Import, extract, preview | FFmpeg and FFprobe | Installed, verified on an MP4 |
| Transcribe | faster-whisper | Installed (1.2.1), verified with the `small` model |
| Diarize | pyannote + Hugging Face token, or manual speakers | pyannote not installed; single-speaker fallback used |
| Translate | Local LLM, Argos, or manual text | Manual editing; the other providers were not tested |
| Voice generation | An installed TTS model (Piper works) | Piper and VoxCPM2 installed |
| Mix, subtitles, export | FFmpeg and at least one generated segment | Ready, verified (MP4 with h264, AAC and mov_text subtitles) |

Tools for transcription and translation:

- **Transcription** — `faster-whisper` (verified with version 1.2.1 and the `small`
  model). Install it with `pip install -e ".[whisper]"`. Without it, transcription
  fails with an explicit error.
- **Diarization** — `pyannote.audio` with a Hugging Face token in `HF_TOKEN`.
  Without it, VELORA uses the single-speaker fallback and marks every segment
  `Speaker 1`. You can correct speakers by hand.
- **Translation** — three providers:
  - a local OpenAI-compatible LLM: set `VELORA_TRANSLATE_BASE_URL`,
    `VELORA_TRANSLATE_MODEL` and optionally `VELORA_TRANSLATE_API_KEY`;
  - Argos Translate, if installed;
  - manual: write the target text yourself in the segment editor.
  Choose a provider with `provider` in `POST /v1/dubbing/jobs/{id}/translate`, or
  set `VELORA_TRANSLATE_PROVIDER`.
- **Stem separation (Demucs)** — not installed and not part of the pipeline. The
  mix lowers the original audio by a gain in dB; it does not separate stems.

If a tool is missing, the step returns an error with a hint. VELORA never fakes
a transcript, translation or separation.

## The pipeline

### 1. Import

Formats: MP4, MKV, MOV, WebM, AVI and common audio files (WAV, MP3, FLAC, M4A,
OGG). VELORA reads duration, resolution, audio streams and codec with FFprobe,
and renders a preview frame (for video) with FFmpeg.

Desktop: **Dubbing Studio → Import**.
API: `POST /v1/dubbing/jobs` (multipart `file`, `target_language`, `title`).

### 2. Extract audio

Creates a 16 kHz mono WAV for analysis. API: `POST /v1/dubbing/jobs/{id}/extract`.

### 3. Transcribe

Starts a job. Options: source `language` (optional; auto-detect when empty),
`word_timestamps`, `model_size` (default `small`), `engine`. The result is a list
of segments with start, end and source text.

API: `POST /v1/dubbing/jobs/{id}/transcribe` → job. Poll with `GET /v1/jobs/{job_id}`.

Without faster-whisper the job fails and the job error names the missing
package. You can still add segments by hand.

### 4. Detect speakers

API: `POST /v1/dubbing/jobs/{id}/diarize`. Assigns a speaker label to each
segment. Diarization is not always right. Fix it in the segment editor by
changing the speaker or character name.

### 5. Translate and adapt

API: `POST /v1/dubbing/jobs/{id}/translate` with `target_language` and optional
`provider` → job. Translated text goes to `translated_text`. Edit any segment's
translation. Keep lines natural and short enough to fit their timing.

### 6. Map characters and voices

Assign a voice profile to every segment of a speaker:

```http
POST /v1/dubbing/jobs/{id}/assign-voice
{"speaker": "Speaker 1", "voice_id": "voice_...", "character_name": "Narrator"}
```

Each segment can also have its own `voice_id`, `character_name`, `emotion` and
`instruction`. Use a voice profile from Voice Lab for a custom dub voice with
VoxCPM2 (or another cloning model). Without a voice profile, a segment is
spoken with the model's default voice on every model (VoxCPM2, Piper and
others); the timing record then has `voice_applied: false` and the note `No
voice profile is assigned. The model's default voice was used.` A non-cloning
model such as Piper also ignores an assigned profile. In the desktop app,
choose `Model default voice` in the speaker voice list (or send
`{"speaker": "Speaker 1", "voice_id": null}`) to clear the profile.

### 7. Generate speech

- One segment: `POST /v1/dubbing/segments/{segment_id}/generate` (query `model_id`,
  `auto_fit`).
- All segments: `POST /v1/dubbing/jobs/{id}/generate` with
  `{"model_id": "...", "auto_fit": false}`.

Each generated segment is stored with its audio asset, duration and timing
drift. A segment with no `voice_id` is generated with the model's default
voice on every model. The timing record shows `voice_applied: false` with a
`voice_note`.

### 8. Timing

For each segment VELORA compares the generated duration to the original slot:

- `auto_fit: true` applies FFmpeg tempo change in the range 0.75x–1.35x with
  pitch kept. Lines outside that range are reported, not forced.
- `auto_fit: false` keeps the natural speed and reports the drift.

You can change segment `start`/`end` with
`PATCH /v1/dubbing/segments/{segment_id}`, or set per-segment `emotion` and
`instruction`. Regenerate a segment after a change.

VELORA never blindly squeezes every line into its original slot.

### 9. Mix

API: `POST /v1/dubbing/jobs/{id}/mix?original_gain_db=-12&dialogue_gain_db=0`.

Places generated dialogue at each segment's start time on a 48 kHz timeline.
With a number for `original_gain_db`, the original audio is mixed in lowered by
that amount (default −12 dB). The original background music and ambience stay;
only the level is lowered. There is no stem separation in this build, so the
original audio also contains the original voice. Pass `original_gain_db=null`
to keep the dubbed dialogue only and leave the original audio out. In the
desktop app, `Keep original audio` is off by default and sends `null`.

### 10. Subtitles and export

- Subtitles: `GET /v1/dubbing/jobs/{id}/subtitles?fmt=srt|vtt&use_translation=true`.
- Edit and save: `PUT /v1/dubbing/jobs/{id}/subtitles` with `{"content": "...", "fmt": "srt"}`.
- Export: `POST /v1/dubbing/jobs/{id}/export` with
  `{"original_gain_db": null, "include_subtitles": true, "audio_format": "wav", "filename": "..."}`.
  `original_gain_db` defaults to −12 when the key is omitted; send `null` (or
  turn `Keep original audio` off in the desktop app) to export the dub only.

Export builds the mix, writes subtitles and muxes the result:

- For a video source, the output keeps the original video stream and replaces
  the audio with the mix. Subtitles are embedded as a soft subtitle track when
  `include_subtitles` is true.
- For an audio source, the output is the mixed audio file.
- Export before any segment is generated returns `audio_processing_error`
  (HTTP 422) with a hint to generate at least one segment first.

## Manual corrections

- Add a segment: `POST /v1/dubbing/jobs/{id}/segments` with `start`, `end`, `text`.
- Edit: `PATCH /v1/dubbing/segments/{id}` — `start`, `end`, `speaker`,
  `character_name`, `voice_id`, `source_text`, `translated_text`, `emotion`,
  `instruction`.
- Delete: `DELETE /v1/dubbing/segments/{id}`.
- Delete a job: `DELETE /v1/dubbing/jobs/{id}`.

## Checking the result

1. Play the exported file in a normal player.
2. Check that each line starts near its original time.
3. Listen for lines that sound rushed. Shorten the text or raise `auto_fit` headroom.
4. To check for a doubled voice (old voice under the new one), keep the export
   at `original_gain_db: null` (desktop: `Keep original audio` off). With a
   number for `original_gain_db`, the original voice is in the mix on purpose.
   Adjust `original_gain_db` and export again when you want the original bed.

## What was verified on the dev machine

An 8.17 s MP4 (640×360, h264 + AAC, one English speaker) was processed through
the API with faster-whisper `small` and Piper English (and again with VoxCPM2,
see below):

- import 4.35 s, extract 2.26 s, preview frame 25 KB;
- transcription 29.9 s → 3 segments, language `en` (probability 1.0);
- diarization 1.98 s → single-speaker fallback (`Speaker 1`);
- translation: manual (text kept as source);
- generation with Piper 47.9 s → 3 segments (`voice_applied: false`, drift
  +0.35 s, −0.46 s, +0.02 s without auto-fit);
- mix 3.33 s, subtitles 246 characters, export 7.31 s → 371 KB MP4, 8.08 s,
  streams: h264 video, AAC 48 kHz mono audio, mov_text subtitle track.

The same MP4 with VoxCPM2 (`voxcpm2`, CUDA) as the generation model and the
same 8.17 s voice profile:

- VoxCPM2 load 134.8 s; transcription 28.9 s → 3 segments; diarization 1.79 s
  (single-speaker fallback); voice profile imported in 6.37 s;
- generation 66.9 s for all 3 segments, 0 errors, `voice_applied: true` on every
  segment; drift −0.228 s, −0.367 s, −0.044 s with `auto_fit: false` (segment 2
  is outside the 0.25 s sync threshold);
- mix 0.75 s, subtitles 246 characters, export 1.25 s → 380,586-byte MP4,
  8.08 s, streams: h264 video, AAC 48 kHz mono audio, mov_text subtitle track;
  total run 250.8 s. The clone similarity was not judged by ear.

  A separate check of the exported MP4 (not by ear): transcribing the mix with
  faster-whisper returns the three lines in full; each line starts at its target
  time with gaps of 0.23 s and 0.37 s before the next line; a speaker-embedding
  model (FunASR CAM++, cosine similarity to the reference) scored 0.905, 0.844
  and 0.723 for the three segments; median pitch was 195 / 176 / 167 Hz against
  205 Hz in the reference. This suggests a similar voice, but it is not a
  listening test.

And again on 2026-12-30 from the desktop release build, with VoxCPM2 and the
`Model default voice` choice (no voice profile; the earlier `Dubbing Test
Voice` reference was a copy of the source voice and was not used):

- Generate All Segments: 3 of 3 segments, `voice_applied: false` with the
  default-voice note, drift +0.08 s, +0.011 s, +0.12 s (`on_sync: true` for
  all three); no retries.
- Export MP4 from the UI with `Keep original audio` off: request sent
  `original_gain_db: null`; `POST /export` returned 201 and the Save As dialog
  wrote `sample_dub_en.mp4` (353,009 bytes).
- The exported MP4 has h264 video and AAC 48 kHz mono audio, 8.16 s. The
exported audio has peak 0.945 and RMS −20.8 dBFS. Its correlation with the
original source audio is 0.030 (1.0 would mean the original voice is still in
the mix).
- faster-whisper on the exported audio returns all three lines: "Hello and
welcome to Velora this is a short test clip for the dubbing studio the quick
brown fox jumps over the lazy dog" (0.00–6.84 s) and "Thank you for watching"
(6.84–7.92 s).
- Audio quality and voice character were not judged by ear.

## Limits in this build

- Diarization (pyannote.audio), Argos translation and local LLM translation were
  not tested on the dev machine because those tools are not installed. The
  adapters and error paths are covered by tests with missing tools.
- Dubbing with VoxCPM2 was verified for timing, drift and export; the cloned
  voice similarity and audio quality were not judged by ear. An exported MP4
  with `original_gain_db: null` contains only the dubbed voice; the original
  voice is absent (correlation with the source audio 0.030).
- No stem separation (Demucs).
- No lip sync.
- The desktop Dubbing Studio uses the same API. The scripted end-to-end test
  used the Python engine/API directly; the same flow (import, transcribe, voice
  assign, manual translate, generate all) was later run from the Dubbing Studio
  screen with VoxCPM2 as the generation model. No video fixture is committed.

## Known issues

- Dubbing voice cuts off at the end (reported 2026-12-30, not fixed). The user
  reported that the last moments of a voice line are cut before the line is
  complete. This is not reproduced or measured yet. Possible causes are the
  generated clip length, silence trimming, or the segment timing limit.
