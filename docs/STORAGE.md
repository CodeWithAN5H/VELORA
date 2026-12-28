# Storage

VELORA is local-first. All data stays on your machine under one storage root.

## Default root

| OS | Default root |
| --- | --- |
| Windows | `%LOCALAPPDATA%\VELORA` |
| macOS | `~/Library/Application Support/VELORA` |
| Linux | `$XDG_DATA_HOME/velora` or `~/.local/share/velora` |

Set `VELORA_HOME` to use another root. The root is resolved on startup.

## Categories

Inside the root there are folders for each category:

| Category | Default path | Contents |
| --- | --- | --- |
| `database` | `database/` | `velora.db` — SQLite database |
| `models` | `models/` | Downloaded model weights, one folder per model id |
| `voices` | `voices/` | Reference recordings and voice files |
| `projects` | `projects/` | Project files and imported media (the `media` category defaults here) |
| `generated` | `generated/` | Generated and exported audio assets |
| `cache` | `cache/` | Temporary cache files |
| `logs` | `logs/` | Log files |
| `backups` | `backups/` | Backup ZIP files |
| `media` | same as `projects` | Imported video and audio for dubbing |

Every category except `database` can have its own location. The `database`
folder holds the SQLite file that records the overrides, so it cannot move from
inside the app.

## Change a storage location

In the desktop app: **Settings → Storage**. In the API:

```bash
curl -X PUT http://127.0.0.1:8765/v1/storage \
  -H "Content-Type: application/json" \
  -d '{"storage": {"models": "D:/VELORA/models"}}'
```

Send `null` or an empty string for a category to return it to the default. The
`database` category is ignored in overrides.

How moving works:

- Database rows store file names relative to their category folder.
- Changing a category path changes where new and existing files are looked up.
- Existing files are **not** copied automatically. Move the folder contents to
  the new location yourself, then change the path. Records then still resolve.
- A startup or settings change re-creates missing category folders.
- Project media is stored under its own file name and resolved through storage,
  so projects keep working as long as their files are in the category folder.

## Database

SQLite file: `<database>/velora.db`. Tables include:

- `settings` — preferences (`pref.*`) and storage overrides (`storage.<category>`)
- `models` — model records and status
- `voices`, `voice_references` — voice profiles and reference clips
- `projects`, `scenes`, `characters`, `lines` — Dialogue Studio
- `jobs` — generation, preview, line and dubbing jobs
- `assets` — audio assets with metadata
- `dubbing_jobs`, `dubbing_segments` — Dubbing Studio
- `workshop_clips` — Audio Workshop clips (stored as assets)
- `api_keys` — key id, name, prefix, PBKDF2-SHA256 hash, created/last-used/revoked
- `request_logs` — recent API requests
- `migrations` — schema version

Secrets are never stored in plain text. API keys are stored as PBKDF2-SHA256
hashes with a salt; the secret is shown once when created. Request logs store
method, path, status, latency and client only.

## Backups

A backup is a ZIP file in the `backups` folder. It contains the SQLite database
and the small metadata needed to restore app state. Generated audio and models
are not included by default (the API has `include_generated=false`).

```bash
# create
curl -X POST "http://127.0.0.1:8765/v1/backups?label=manual"

# list
curl http://127.0.0.1:8765/v1/backups

# restore (takes a pre-restore safety copy first)
curl -X POST http://127.0.0.1:8765/v1/backups/velora-backup-....zip/restore
```

In the desktop app: **Settings → Backups**.

Backup list items include `filename`, `size_bytes`, `modified` and `created_at`.
Restore first writes a `pre-restore` safety backup, then replaces the database
from the chosen ZIP. Restart the server after a restore if the UI shows old data.

## What is never stored or committed

- Model weights are downloaded to the `models` folder, never into the repo.
- User recordings, generated audio and videos stay in your storage folders.
- `.gitignore` excludes `.venv/`, `.smoke-home/`, `.pytest-velora/`,
  `.velora-home/`, `*.wav`, `*.mp3`, `*.mp4`, `*.onnx`, `*.db`, `*.zip`, `*.log`
  (design assets are exempt).
- No telemetry is sent anywhere.

## Clearing data

- Delete an audio asset: **Generate → history** delete, or `DELETE /v1/assets/{id}`.
- Delete a voice profile: **Voice Lab**, or `DELETE /v1/voices/{id}`.
- Delete a model's weights: `velora models delete <id>` (the catalog entry stays).
- Full reset: stop VELORA and delete the storage root folder. This cannot be
  undone; create a backup first if you need one.
