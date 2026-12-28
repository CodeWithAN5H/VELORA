"""Installation smoke test: starts the VELORA app in-process and generates a real audio clip.

Usage:
  python scripts/smoke_test.py [--home PATH] [--model MODEL_ID] [--no-download]

Exit code 0 means the full path worked: model download/load -> synthesis -> audio file.
"""
from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "core"))
sys.path.insert(0, str(ROOT / "services" / "api"))


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--home", default=str(ROOT / ".smoke-home"))
    parser.add_argument("--model", default="piper-en-us-lessac-medium")
    parser.add_argument("--no-download", action="store_true")
    parser.add_argument("--text", default="Welcome to VELORA. Voice, reimagined, locally.")
    args = parser.parse_args()

    from velora_core.config import AppSettings
    from velora_core.context import VeloraApp
    from velora_core.generation.service import SpeechRequest

    app = VeloraApp(AppSettings(home=args.home))
    print(f"Home: {app.home}")
    model = app.models.get_model(args.model)
    print(f"Model: {model['name']}  status={model['status']}  env_ready={model['environment_ready']} ({model['environment_reason']})")
    if not model["installed"]:
        if args.no_download:
            print("Model is not installed and --no-download was given.")
            return 1
        print("Downloading model weights…")
        app.models.start_download(args.model)
        deadline = time.time() + 1800
        while time.time() < deadline:
            info = app.models.get_model(args.model)
            dl = info.get("download") or {}
            print(f"  {info['status']} {dl.get('percent', 0)}%  {dl.get('message', '')}")
            if info["installed"] or info["status"] == "error" or dl.get("state") in ("completed", "error", "cancelled"):
                break
            time.sleep(3)
        if not app.models.is_installed(args.model):
            print("Download failed.")
            return 1
    print("Loading model…")
    loaded = app.models.load(args.model)
    print(json.dumps(loaded, indent=2))
    print("Generating speech…")
    result = app.generation.synthesize(SpeechRequest(text=args.text, model_id=args.model, language="en"))
    out = app.generation.asset_path(app.generation.get_asset(result["id"]))
    print(f"OK: {out}  duration={result['duration']}s  rate={result['sample_rate']}  rtf={result['rtf']}  lufs={result['lufs']}")
    app.shutdown()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
