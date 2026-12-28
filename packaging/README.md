# Packaging

This folder holds packaging notes for Windows release builds. No installer
script exists yet in 0.1.0.

## Current state

- The desktop app is a standard Flutter Windows project (`apps/desktop/windows`).
- The backend is the `velora-api` command from the Python package.
- Model weights are never bundled. The app downloads them on demand.
- The Windows release build was built on the development machine with Visual
  Studio Build Tools 2022 (17.14.47): `flutter build windows --release` took
  635.5 s and produced `apps/desktop/build/windows/x64/runner/Release/`
  (about 32 MB, with `velora_desktop.exe`). The final release build was checked
  screen by screen on a live window and also started from a fresh copy of the
  folder with a fresh empty home. A real clean Windows 11 test is still needed.
- `velora_desktop.exe` and its plugins import `MSVCP140.dll`, `VCRUNTIME140.dll`
  and `VCRUNTIME140_1.dll` from the Visual C++ 2015–2022 runtime. These three
  DLLs now sit next to `velora_desktop.exe` in the Release folder, and
  `collect-windows.ps1` copies them into the collected folder on every build.
  They come unmodified from the Visual Studio Build Tools 2022 folder
  `VC\Redist\MSVC\14.44.35112\x64\Microsoft.VC143.CRT` and all three have a
  valid Microsoft signature.

## Visual C++ runtime DLLs and the license

Microsoft's Visual C++ redistribution page for Visual Studio 2022
(https://learn.microsoft.com/en-us/visualstudio/releases/2022/redistribution)
says: if you have a validly licensed copy of Visual Studio 2022 (or the matching
Build Tools license), you may copy and distribute the unmodified files in
`[VisualStudioFolder]\VC\redist` with your program, subject to the license
terms. Do not copy files from `debug_nonredist`, and do not modify the DLLs.
The app has no installer yet, so the DLLs are placed in the app folder (local
deployment). Microsoft recommends the runtime installer package for servicing
reasons: a later Windows update or runtime fix reaches users only when the app
ships new DLLs. A future installer should run `VC_redist.x64.exe` instead.

## Build the desktop app

On a Windows machine with Visual Studio Build Tools ("Desktop development with
C++"):

```powershell
cd apps\desktop
flutter pub get
flutter build windows --release
```

Result: `apps\desktop\build\windows\x64\runner\Release\`.

Collect a folder ready for another Windows PC (app plus runtime DLLs):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File packaging\collect-windows.ps1
```

Result: `dist\VELORA-windows-x64\` with `velora_desktop.exe`, its folders and
`msvcp140.dll`, `vcruntime140.dll`, `vcruntime140_1.dll`. Pass `-VSRoot` if the
Visual Studio / Build Tools folder is not found.

Check on a clean Windows 11 machine:

1. Copy the collected folder (or the `Release` folder).
2. Start `velora-api` (from the Python env or a bundled sidecar).
3. Start the app.
4. Confirm the launch intro finishes and Generate can list models.

## Planned installer contents

When an installer is added, it should contain:

- the Flutter `Release` folder, including the Visual C++ runtime DLLs (or the
  Visual C++ 2015–2022 Redistributable package that installs them);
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
