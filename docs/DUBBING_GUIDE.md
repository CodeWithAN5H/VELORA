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
| Import, extract, preview | FFmpeg and FFprobe | Installed |
| Transcript and translation | A speech-to-text or translation tool | See below |
| Diarization | pyannote + Hugging Face token, or manual speakers | Not installed |
| Voice generation | An installed TTS model (Piper works) | Piper installed |
| Mix, subtitles, export | FFmpeg and at least one generated segment | Ready |

Tools for transcription and translation:

- **Transcription** — `faster-whisper` (not installed in this build). Install it
  with `pip install -e ".[whisper]"`. Without it, transcription fails with an
  explicit error.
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
`instruction`. Use a voice profile from Voice Lab. Piper has no cloning, so use
a model that supports cloning for a custom dub voice.

### 7. Generate speech

- One segment: `POST /v1/dubbing/segments/{segment_id}/generate` (query `model_id`,
  `auto_fit`).
- All segments: `POST /v1/dubbing/jobs/{id}/generate` with
  `{"model_id": "...", "auto_fit": false}`.

Each generated segment is stored with its audio asset, duration and timing
drift. A segment with no `voice_id` on a model without built-in voices fails
with a clear `capability_error` or `validation_error`.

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

Places generated dialogue at each segment's start time on a 48 kHz timeline and
mixes the original audio lowered by `original_gain_db` (default −12 dB). The
original background music and ambience stay; only the level is lowered. There
is no stem separation in this build.

### 10. Subtitles and export

- Subtitles: `GET /v1/dubbing/jobs/{id}/subtitles?fmt=srt|vtt&use_translation=true`.
- Edit and save: `PUT /v1/dubbing/jobs/{id}/subtitles` with `{"content": "...", "fmt": "srt"}`.
- Export: `POST /v1/dubbing/jobs/{id}/export` with
  `{"original_gain_db": -12, "include_subtitles": true, "audio_format": "wav", "filename": "..."}`.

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
4. Check the original audio level. Adjust `original_gain_db` and export again.

## Limits in this build

- Speech-to-text, diarization, Argos translation and local LLM translation were
  not tested on the dev machine because those tools are not installed. The
  adapters and error paths are covered by tests with missing tools.
- No stem separation (Demucs).
- No lip sync.
- The desktop Dubbing Studio uses the same API; the test suite covers the API
  with WAV files and has no video fixture.
