# Packaging

This folder holds packaging notes for Windows release builds. No installer
script exists yet in 0.1.0.

## Current state

- The desktop app is a standard Flutter Windows project (`apps/desktop/windows`).
- The backend is the `velora-api` command from the Python package.
- Model weights are never bundled. The app downloads them on demand.
- A Windows `.exe` was **not built** on the development machine because Visual
  Studio C++ Build Tools are missing.

## Build the desktop app

On a Windows machine with Visual Studio Build Tools ("Desktop development with
C++"):

```powershell
cd apps\desktop
flutter pub get
flutter build windows --release
```

Result: `apps\desktop\build\windows\x64\runner\Release\`.

Check on a clean Windows 11 machine:

1. Copy the `Release` folder.
2. Start `velora-api` (from the Python env or a bundled sidecar).
3. Start the app.
4. Confirm the launch intro finishes and Generate can list models.

## Planned installer contents

When an installer is added, it should contain:

- the Flutter `Release` folder;
- a Python sidecar for `velora-api` (embedded Python with the package, or a
  frozen build), started with the app or by a shortcut;
- FFmpeg and FFprobe, with `VELORA_FFMPEG` and `VELORA_FFPROBE` set to them;
- `LICENSE`, `NOTICE`, `THIRD_PARTY_LICENSES.md` and `MODEL_LICENSES.md`;
- a first-run step that offers `piper-en-us-lessac-medium` download.

It must not contain:

- model weights (licenses do not clearly allow redistribution);
- user voices, projects, audio or databases;
- API keys or secrets.

## Uninstall

An uninstaller should remove the app files. It should ask before deleting user
data in `%LOCALAPPDATA%\VELORA` (models, voices, projects, generated audio,
backups).

See [docs/RELEASE.md](../docs/RELEASE.md) for the release checklist.
