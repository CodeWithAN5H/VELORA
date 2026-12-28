"""VELORA command line interface."""
from __future__ import annotations

import argparse
import json
import os
import sys
import time
from pathlib import Path
from typing import Any

from velora import ApiError, VeloraClient, VeloraError

EXIT_OK = 0
EXIT_ERROR = 1


def _client(args: argparse.Namespace) -> VeloraClient:
    return VeloraClient(getattr(args, "url", None), api_key=getattr(args, "api_key", None))


def _print(data: Any, as_json: bool = False) -> None:
    if as_json or isinstance(data, (dict, list)):
        print(json.dumps(data, indent=2, ensure_ascii=False, default=str))
    else:
        print(data)


def _human_size(num: float) -> str:
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if abs(num) < 1024 or unit == "TB":
            return f"{num:.1f} {unit}"
        num /= 1024
    return f"{num:.1f} TB"


def cmd_status(args: argparse.Namespace) -> int:
    client = _client(args)
    health = client.health()
    status = client.status()
    if args.json:
        _print({"health": health, "status": status}, True)
        return EXIT_OK
    models = status["models"]
    loaded = models.get("loaded_model")
    gpu = status["models"].get("gpu", {})
    print(f"VELORA {health['version']}  ·  API {client.base_url}")
    print(f"Health: {health['status']}  ·  Auth required: {health['auth_required']}")
    print(f"Loaded model: {loaded['name'] + ' (' + loaded['device'] + ')' if loaded else 'none'}")
    if gpu.get("available"):
        print(f"GPU: {gpu['name']}  ·  VRAM {gpu['vram_used_gb']} / {gpu['vram_total_gb']} GB")
    else:
        print("GPU: none detected")
    print(f"Voices: {status['voice_count']}  ·  Active jobs: {status['jobs']['active']}  ·  FFmpeg: {'yes' if status['ffmpeg_available'] else 'no'}")
    print(f"Storage: {status['home']}")
    return EXIT_OK


def cmd_models(args: argparse.Namespace) -> int:
    client = _client(args)
    if args.action == "list":
        items = client.models.list()
        if args.json:
            _print(items, True)
            return EXIT_OK
        print(f"{'ID':<30} {'STATUS':<15} {'INSTALLED':<10} {'ENV':<8} NAME")
        for m in items:
            print(f"{m['id']:<30} {m['status']:<15} {'yes' if m['installed'] else 'no':<10} {'ok' if m['environment_ready'] else 'missing':<8} {m['name']}")
        return EXIT_OK
    if args.action == "status":
        _print(client.models.status(), args.json)
    elif args.action == "load":
        _print(client.models.load(args.model_id, device=args.device), args.json)
    elif args.action == "unload":
        _print(client.models.unload(), args.json)
    elif args.action == "download":
        _print(client.models.download(args.model_id), args.json)
        if args.wait:
            deadline = time.monotonic() + args.timeout
            while time.monotonic() < deadline:
                info = client.models.get(args.model_id)
                dl = info.get("download") or {}
                print(f"\r{info['status']:<15} {dl.get('percent', 0):5.1f}%  {_human_size(dl.get('downloaded_bytes', 0))} / {_human_size(dl.get('total_bytes', 0))}   ", end="", file=sys.stderr)
                if info["status"] in ("installed", "error", "unavailable") or dl.get("state") in ("error", "cancelled"):
                    print(file=sys.stderr)
                    return EXIT_OK if info["installed"] else EXIT_ERROR
                time.sleep(1.0)
            print("\nTimed out waiting for download.", file=sys.stderr)
            return EXIT_ERROR
    elif args.action == "delete":
        _print(client.models.delete(args.model_id), args.json)
    return EXIT_OK


def cmd_voices(args: argparse.Namespace) -> int:
    client = _client(args)
    if args.action == "list":
        voices = client.voices.list()
        if args.json:
            _print(voices, True)
            return EXIT_OK
        if not voices:
            print("No voices yet. Import a clean 10–30 s recording with: velora voices import clip.wav --name 'My Voice'")
            return EXIT_OK
        print(f"{'ID':<24} {'KIND':<10} {'LANG':<6} {'DUR':>7}  NAME")
        for v in voices:
            print(f"{v['id']:<24} {v['kind']:<10} {v.get('language', ''):<6} {v.get('reference_duration', 0):>6.1f}s  {v['name']}")
    elif args.action == "import":
        if args.clone:
            voice = client.voices.clone(args.file, args.name or Path(args.file).stem, language=args.language)
        else:
            voice = client.voices.import_reference(args.file, args.name or Path(args.file).stem, language=args.language)
        _print(voice, args.json)
    elif args.action == "get":
        _print(client.voices.get(args.voice_id), args.json)
    elif args.action == "delete":
        _print(client.voices.delete(args.voice_id), args.json)
    elif args.action == "preview":
        job = client.voices.preview(args.voice_id, text=args.text or "", model_id=args.model)
        result = client.jobs.wait(job["id"], timeout=args.timeout)
        if result["status"] != "completed":
            _print({"error": result.get("error") or result["status"]}, True)
            return EXIT_ERROR
        asset_id = result["result"]["id"]
        out = client.assets.download(asset_id, args.output)
        print(f"Saved preview to {out}")
    return EXIT_OK


def cmd_generate(args: argparse.Namespace) -> int:
    client = _client(args)
    job = client.speech.generate(
        text=args.text,
        voice_id=args.voice,
        model_id=args.model,
        language=args.language,
        emotion=args.emotion,
        intensity=args.intensity,
        instruction=args.instruction,
        pace=args.pace,
        builtin_voice=args.builtin_voice,
    )
    if args.no_wait:
        _print(job, args.json)
        return EXIT_OK
    result = client.jobs.wait(job["id"], timeout=args.timeout)
    if result["status"] != "completed":
        _print({"status": result["status"], "error": result.get("error")}, True)
        return EXIT_ERROR
    asset = result["result"]
    out = Path(args.output or f"velora_{asset['id']}.{args.format}")
    if args.format != "wav":
        exported = client.assets.export(asset["id"], fmt=args.format, filename=out.name)
        client.assets.download(exported["id"], out)
    else:
        client.assets.download(asset["id"], out)
    if args.json:
        _print({"output": str(out), "asset_id": asset["id"], "duration": asset["duration"], "rtf": asset.get("rtf")}, True)
    else:
        print(f"Saved {out}  ({asset['duration']:.2f}s · {asset['sample_rate']} Hz · RTF {asset.get('rtf')})")
    return EXIT_OK


def cmd_jobs(args: argparse.Namespace) -> int:
    client = _client(args)
    if args.action == "list":
        jobs = client.jobs.list(kind=args.kind, state=args.state)
        if args.json:
            _print(jobs, True)
            return EXIT_OK
        print(f"{'ID':<24} {'KIND':<18} {'STATUS':<11} {'PROGRESS':>8}  MESSAGE")
        for job in jobs:
            print(f"{job['id']:<24} {job['kind']:<18} {job['status']:<11} {job['progress']:>7.0f}%  {job.get('message', '')}")
    elif args.action == "get":
        _print(client.jobs.get(args.job_id), args.json)
    elif args.action == "cancel":
        _print(client.jobs.cancel(args.job_id), args.json)
    elif args.action == "wait":
        _print(client.jobs.wait(args.job_id, timeout=args.timeout), args.json)
    return EXIT_OK


def cmd_projects(args: argparse.Namespace) -> int:
    client = _client(args)
    if args.action == "list":
        projects = client.projects.list()
        if args.json:
            _print(projects, True)
            return EXIT_OK
        for p in projects:
            print(f"{p['id']:<24} {p['kind']:<10} {p['name']}")
    elif args.action == "create":
        _print(client.projects.create(args.name, kind=args.kind), args.json)
    elif args.action == "get":
        _print(client.projects.get(args.project_id), args.json)
    elif args.action == "delete":
        _print(client.projects.delete(args.project_id), args.json)
    return EXIT_OK


def cmd_dubbing(args: argparse.Namespace) -> int:
    client = _client(args)
    if args.action == "create":
        _print(client.dubbing.create_job(args.file, target_language=args.target_language, title=args.title), args.json)
    elif args.action == "list":
        _print(client.dubbing.list_jobs(), args.json)
    elif args.action == "get":
        _print(client.dubbing.get_job(args.dubbing_id), args.json)
    return EXIT_OK


def cmd_keys(args: argparse.Namespace) -> int:
    client = _client(args)
    if args.action == "list":
        _print(client._request("GET", "/keys"), args.json)
    elif args.action == "create":
        _print(client._request("POST", "/keys", json={"name": args.name}), args.json)
    elif args.action == "revoke":
        _print(client._request("POST", f"/keys/{args.key_id}/revoke"), args.json)
    return EXIT_OK


def cmd_serve(args: argparse.Namespace) -> int:
    os.environ["VELORA_HOST"] = args.host
    os.environ["VELORA_PORT"] = str(args.port)
    from velora_api.__main__ import main as api_main

    argv_backup = sys.argv
    sys.argv = ["velora-api", "--host", args.host, "--port", str(args.port)]
    try:
        api_main()
    finally:
        sys.argv = argv_backup
    return EXIT_OK


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="velora", description="VELORA — Voice, Reimagined. Local AI voice studio CLI.")
    parser.add_argument("--url", default=None, help="VELORA API URL (default http://127.0.0.1:8765)")
    parser.add_argument("--api-key", default=None, help="API key (default VELORA_API_KEY)")
    parser.add_argument("--json", action="store_true", help="Print machine-readable JSON")
    sub = parser.add_subparsers(dest="command", required=True)

    p = sub.add_parser("status", help="Show server, model and GPU status")
    p.set_defaults(func=cmd_status)

    p = sub.add_parser("serve", help="Start the local VELORA API server")
    p.add_argument("--host", default="127.0.0.1")
    p.add_argument("--port", type=int, default=8765)
    p.set_defaults(func=cmd_serve)

    p = sub.add_parser("models", help="Model management")
    msub = p.add_subparsers(dest="action", required=True)
    msub.add_parser("list")
    msub.add_parser("status")
    ml = msub.add_parser("load")
    ml.add_argument("model_id")
    ml.add_argument("--device", default="auto", choices=["auto", "cpu", "cuda"])
    msub.add_parser("unload")
    md = msub.add_parser("download")
    md.add_argument("model_id")
    md.add_argument("--wait", action="store_true")
    md.add_argument("--timeout", type=float, default=3600)
    mdel = msub.add_parser("delete")
    mdel.add_argument("model_id")
    p.set_defaults(func=cmd_models)

    p = sub.add_parser("voices", help="Voice library")
    vsub = p.add_subparsers(dest="action", required=True)
    vsub.add_parser("list")
    vi = vsub.add_parser("import")
    vi.add_argument("file")
    vi.add_argument("--name")
    vi.add_argument("--language", default="en")
    vi.add_argument("--clone", action="store_true", help="Create a zero-shot cloned profile (default: reference import)")
    vg = vsub.add_parser("get")
    vg.add_argument("voice_id")
    vd = vsub.add_parser("delete")
    vd.add_argument("voice_id")
    vp = vsub.add_parser("preview")
    vp.add_argument("voice_id")
    vp.add_argument("--text", default="")
    vp.add_argument("--model", default=None)
    vp.add_argument("--output", default="preview.wav")
    vp.add_argument("--timeout", type=float, default=600)
    p.set_defaults(func=cmd_voices)

    p = sub.add_parser("generate", help="Generate speech")
    p.add_argument("--text", required=True)
    p.add_argument("--voice", default=None, help="Voice profile id")
    p.add_argument("--builtin-voice", default=None, help="Built-in voice name (e.g. Maya voice)")
    p.add_argument("--model", default=None, help="Model id (default: loaded or first installed)")
    p.add_argument("--language", default="en")
    p.add_argument("--emotion", default="neutral")
    p.add_argument("--intensity", type=float, default=0.7)
    p.add_argument("--instruction", default=None)
    p.add_argument("--pace", type=float, default=1.0)
    p.add_argument("--format", default="wav", choices=["wav", "mp3", "flac", "ogg"])
    p.add_argument("--output", "-o", default=None)
    p.add_argument("--no-wait", action="store_true")
    p.add_argument("--timeout", type=float, default=1800)
    p.set_defaults(func=cmd_generate)

    p = sub.add_parser("jobs", help="Job monitoring")
    jsub = p.add_subparsers(dest="action", required=True)
    jl = jsub.add_parser("list")
    jl.add_argument("--kind", default=None)
    jl.add_argument("--state", default=None)
    jg = jsub.add_parser("get")
    jg.add_argument("job_id")
    jc = jsub.add_parser("cancel")
    jc.add_argument("job_id")
    jw = jsub.add_parser("wait")
    jw.add_argument("job_id")
    jw.add_argument("--timeout", type=float, default=1800)
    p.set_defaults(func=cmd_jobs)

    p = sub.add_parser("projects", help="Dialogue projects")
    psub = p.add_subparsers(dest="action", required=True)
    psub.add_parser("list")
    pc = psub.add_parser("create")
    pc.add_argument("name")
    pc.add_argument("--kind", default="dialogue")
    pg = psub.add_parser("get")
    pg.add_argument("project_id")
    pd = psub.add_parser("delete")
    pd.add_argument("project_id")
    p.set_defaults(func=cmd_projects)

    p = sub.add_parser("dubbing", help="Dubbing jobs")
    dsub = p.add_subparsers(dest="action", required=True)
    dc = dsub.add_parser("create")
    dc.add_argument("file")
    dc.add_argument("--target-language", default="es")
    dc.add_argument("--title", default=None)
    dsub.add_parser("list")
    dg = dsub.add_parser("get")
    dg.add_argument("dubbing_id")
    p.set_defaults(func=cmd_dubbing)

    p = sub.add_parser("keys", help="API keys")
    ksub = p.add_subparsers(dest="action", required=True)
    ksub.add_parser("list")
    kc = ksub.add_parser("create")
    kc.add_argument("--name", default="CLI key")
    kr = ksub.add_parser("revoke")
    kr.add_argument("key_id")
    p.set_defaults(func=cmd_keys)
    return parser


def main(argv: list[str] | None = None) -> None:
    argv = list(sys.argv[1:] if argv is None else argv)
    # "velora speak ..." behaves like "velora generate ...".
    if argv and argv[0] == "speak":
        argv[0] = "generate"
    parser = build_parser()
    args = parser.parse_args(argv)
    if getattr(args, "func", None) is None:
        parser.parse_args(["generate", "--help"])
        return
    try:
        code = args.func(args)
    except ApiError as exc:
        print(json.dumps({"error": {"code": exc.code, "message": str(exc), "hint": exc.hint, "details": exc.payload}}, indent=2), file=sys.stderr)
        code = EXIT_ERROR
    except VeloraError as exc:
        print(f"Error: {exc}", file=sys.stderr)
        code = EXIT_ERROR
    except KeyboardInterrupt:
        code = 130
    except Exception as exc:  # noqa: BLE001
        print(f"Error: {type(exc).__name__}: {exc}", file=sys.stderr)
        code = EXIT_ERROR
    sys.exit(code)


if __name__ == "__main__":
    main()
