#!/usr/bin/env python3
"""Minimal zero-dependency GitHub CI controller for lmi-pmos-ci.
Reads token from ../.gh_token (outside git repo) or GITHUB_TOKEN env var.
"""
import argparse
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOKEN_PATHS = [
    ROOT.parent / ".gh_token",
    ROOT.parent / ".gh_token.txt",
    ROOT / ".gh_token",
    ROOT / ".gh_token.txt",
]
CONFIG_PATH = ROOT.parent / ".gh_repo.json"
API = "https://api.github.com"


def load_token() -> str:
    env_tok = os.environ.get("GITHUB_TOKEN", "").strip()
    if env_tok:
        return env_tok
    for p in TOKEN_PATHS:
        if p.exists():
            tok = p.read_text(encoding="utf-8").strip()
            if tok:
                return tok
    sys.exit("ERROR: No GitHub token found. Put your PAT in D:\\用户\\曹子恒\\Downloads\\lmi-pmos-ci\\.gh_token")


def api_req(method: str, path: str, token: str, payload=None):
    url = path if path.startswith("http") else f"{API}{path}"
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    headers = {
        "Authorization": f"Bearer {token}",
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "lmi-pmos-ci-helper",
    }
    if data is not None:
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            raw = resp.read()
            if not raw:
                return resp.status, {}
            ct = resp.headers.get("Content-Type", "")
            if "json" in ct:
                return resp.status, json.loads(raw.decode("utf-8"))
            return resp.status, raw
    except urllib.error.HTTPError as e:
        body = e.read().decode("utf-8", errors="replace")
        sys.exit(f"GitHub API {method} {path} failed ({e.code}): {body}")


def load_repo_cfg():
    if CONFIG_PATH.exists():
        return json.loads(CONFIG_PATH.read_text(encoding="utf-8"))
    return {}


def save_repo_cfg(owner: str, repo: str):
    CONFIG_PATH.write_text(json.dumps({"owner": owner, "repo": repo}, indent=2), encoding="utf-8")


def cmd_whoami(args):
    token = load_token()
    _, data = api_req("GET", "/user", token)
    print(f"Authenticated as: {data.get('login')} ({data.get('html_url')})")


def cmd_init_repo(args):
    token = load_token()
    _, user = api_req("GET", "/user", token)
    owner = args.owner or user["login"]
    repo = args.repo
    if args.create:
        try:
            api_req("POST", "/user/repos", token, {"name": repo, "private": args.private, "auto_init": False})
            print(f"Created repo: https://github.com/{owner}/{repo}")
        except SystemExit as e:
            if "already exists" in str(e) or "422" in str(e):
                print(f"Repo https://github.com/{owner}/{repo} already exists, continuing.")
            else:
                raise
    save_repo_cfg(owner, repo)
    print(f"Saved repo config -> https://github.com/{owner}/{repo}.git")


def cmd_push(args):
    token = load_token()
    cfg = load_repo_cfg()
    owner, repo = cfg["owner"], cfg["repo"]
    subprocess.run(["git", "-C", str(ROOT), "add", "-A"], check=True)
    status = subprocess.run(["git", "-C", str(ROOT), "status", "--porcelain"], capture_output=True, text=True, check=True)
    if status.stdout.strip():
        subprocess.run(
            ["git", "-C", str(ROOT), "-c", "user.name=lmi-pmos-builder", "-c", "user.email=builder@local", "commit", "-m", args.message],
            check=True,
        )
    push_url = f"https://x-access-token:{token}@github.com/{owner}/{repo}.git"
    res = subprocess.run(["git", "-C", str(ROOT), "push", push_url, "HEAD:refs/heads/main"], capture_output=True, text=True)
    if res.returncode != 0:
        sys.exit(f"git push failed:\n{res.stderr.replace(token, '***')}")
    print(f"Pushed main to https://github.com/{owner}/{repo}")


def cmd_trigger(args):
    token = load_token()
    cfg = load_repo_cfg()
    owner, repo = cfg["owner"], cfg["repo"]
    payload = {
        "ref": "main",
        "inputs": {
            "build_mode": args.mode,
            "user_password": args.password,
            "publish_release": args.release,
        },
    }
    api_req("POST", f"/repos/{owner}/{repo}/actions/workflows/{args.workflow}/dispatches", token, payload)
    print(f"Triggered {args.workflow} (mode={args.mode}, release={args.release})")


def cmd_status(args):
    token = load_token()
    cfg = load_repo_cfg()
    owner, repo = cfg["owner"], cfg["repo"]
    _, data = api_req("GET", f"/repos/{owner}/{repo}/actions/runs?per_page=5", token)
    for r in data.get("workflow_runs", []):
        print(f"#{r['run_number']} id={r['id']} status={r['status']} conclusion={r['conclusion']} url={r['html_url']}")
        if args.jobs and r == data["workflow_runs"][0]:
            _, jdata = api_req("GET", f"/repos/{owner}/{repo}/actions/runs/{r['id']}/jobs", token)
            for j in jdata.get("jobs", []):
                print(f"  Job: {j['name']} -> {j['status']} ({j['conclusion']})")
                for s in j.get("steps", []):
                    print(f"    [{s['status']}/{s['conclusion']}] {s['name']}")


def cmd_download(args):
    token = load_token()
    cfg = load_repo_cfg()
    owner, repo = cfg["owner"], cfg["repo"]
    _, runs = api_req("GET", f"/repos/{owner}/{repo}/actions/runs?per_page=1", token)
    run_id = args.run_id or runs["workflow_runs"][0]["id"]
    _, arts = api_req("GET", f"/repos/{owner}/{repo}/actions/runs/{run_id}/artifacts", token)
    out_dir = ROOT.parent / "out"
    out_dir.mkdir(parents=True, exist_ok=True)
    for a in arts.get("artifacts", []):
        if a.get("expired"):
            continue
        dest = out_dir / f"{a['name']}.zip"
        print(f"Downloading {a['name']} -> {dest} ...")
        req = urllib.request.Request(
            a["archive_download_url"],
            headers={"Authorization": f"Bearer {token}", "User-Agent": "lmi-pmos-ci-helper"},
        )
        with urllib.request.urlopen(req, timeout=300) as resp, open(dest, "wb") as f:
            while True:
                chunk = resp.read(1024 * 1024)
                if not chunk:
                    break
                f.write(chunk)
        print(f"Saved {dest} ({dest.stat().st_size / (1024*1024):.1f} MiB)")


def main():
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest="cmd", required=True)
    sub.add_parser("whoami").set_defaults(func=cmd_whoami)

    p_init = sub.add_parser("init-repo")
    p_init.add_argument("--owner", default="")
    p_init.add_argument("--repo", default="lmi-pmos-ci")
    p_init.add_argument("--create", action="store_true")
    p_init.add_argument("--private", action="store_true")
    p_init.set_defaults(func=cmd_init_repo)

    p_push = sub.add_parser("push")
    p_push.add_argument("-m", "--message", default="Update lmi postmarketOS CI")
    p_push.set_defaults(func=cmd_push)

    p_trig = sub.add_parser("trigger")
    p_trig.add_argument("--workflow", default="build-pmos-lmi.yml")
    p_trig.add_argument("--mode", choices=["full", "fast"], default="full")
    p_trig.add_argument("--password", default="147147")
    p_trig.add_argument("--release", action="store_true")
    p_trig.set_defaults(func=cmd_trigger)

    p_st = sub.add_parser("status")
    p_st.add_argument("--jobs", action="store_true")
    p_st.set_defaults(func=cmd_status)

    p_dl = sub.add_parser("download")
    p_dl.add_argument("--run-id", type=int, default=0)
    p_dl.set_defaults(func=cmd_download)

    args = p.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
