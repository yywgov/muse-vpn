#!/usr/bin/env python3
"""穿云 1.35.2 #9 - 发版脚本：一条命令按现有门槛串起整套发版流程（只用 GitHub REST API，不需要本地 git）。

usage:
  GITHUB_TOKEN=... python3 tool/release.py [--version 1.35.2] [--branch rel-1.35.2] [--dry-run]
                                           [--reuse-e2e] [--self-test]

门槛（与 1.34–1.35.1 手工发版相同，任何一步不过就停，不做后面的步骤）：
  1. branch-ci   分支最新提交的「穿云 Android」「穿云 Windows」「穿云 macOS」（1.36.0 起）都已完成且成功
  2. windows-smoke  Windows 那次运行里每个「Smoke test」步骤都成功（含 recovery 冒烟）
  3. changelog   CHANGELOG.md 有「### <版本>」、应用内更新说明 changelog.dart 有 '<版本>'、pubspec 版本号一致
  4. e2e x2      手动「穿云 Android e2e」（完整构建、4096M）在该提交上连续 2 次全绿（并发组相同，必须一次跑完再触发下一次）
  5. main-ff     main 快进到分支提交（不能快进就停，绝不强推）
  6. tag         附注 tag v<版本> 指向该提交
  7. tag-ci      tag 触发的「穿云 Android」「穿云 Windows」「穿云 macOS」都成功
  8. sha256      发布页 6 个包（3 个 APK、Setup.exe、zip、1.36.0 起的 macOS DMG）逐个下载算 sha256，与同名 .sha256 文件、GitHub digest 三者一致
  9. publish     发布页由草稿改为正式并设为 Latest（说明非空）
 10. unlock      删除 main 上的 docs/LOCK-rel-<版本>

--dry-run：只读检查（1–3 照常检查；4–10 只打印将要做什么），不触发工作流、不改任何引用 / 发布页 / 文件。
--reuse-e2e：该提交上已有的 2 次成功的手动 e2e 也算数（默认重新触发 2 次）。
--self-test：用假的 GitHub 接口跑一遍逻辑（dry-run 不得发出任何写请求；真实流程按顺序执行全部 10 步）。
"""
import argparse
import base64
import hashlib
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request

REPO = os.environ.get("MUSE_RELEASE_REPO", "yywgov/muse-vpn")
ANDROID_WF = "穿云 Android"
WINDOWS_WF = "穿云 Windows"
MAC_WF = "穿云 macOS"  # 1.36.0
E2E_FILE = "muse-android-e2e.yml"
ASSETS = [
    "Chuanyun-Android-arm64.apk",
    "Chuanyun-Android-armeabi-v7a.apk",
    "Chuanyun-Android-x86_64.apk",
    "Chuanyun-Windows-x64-Setup.exe",
    "Chuanyun-Windows-x64.zip",
    "Chuanyun-macOS-universal.dmg",  # 1.36.0
]
STEPS = ["branch-ci", "windows-smoke", "changelog", "e2e", "main-ff", "tag", "tag-ci", "sha256", "publish", "unlock"]


class GateError(Exception):
    pass


class Api:
    """GitHub REST API（令牌来自 GITHUB_TOKEN / GH_TOKEN；沙箱里也可由网关注入）。"""

    def __init__(self, repo=REPO, token=None):
        self.base = f"https://api.github.com/repos/{repo}"
        self.token = token or os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
        self.writes = []

    def _req(self, method, path, body=None, raw=False, url=None):
        req = urllib.request.Request(url or (self.base + path), method=method,
                                     data=None if body is None else json.dumps(body).encode())
        req.add_header("Accept", "application/octet-stream" if raw else "application/vnd.github+json")
        if body is not None:
            req.add_header("Content-Type", "application/json")
        if self.token:
            req.add_header("Authorization", f"Bearer {self.token}")
        with urllib.request.urlopen(req, timeout=300) as r:
            data = r.read()
        if raw:
            return data
        return json.loads(data) if data else {}

    def get(self, path):
        return self._req("GET", path)

    def download(self, asset_id):
        return self._req("GET", f"/releases/assets/{asset_id}", raw=True)

    def write(self, method, path, body=None):
        self.writes.append((method, path))
        return self._req(method, path, body)


def log(msg):
    print(msg, flush=True)


def parse_version(pubspec_text):
    m = re.search(r"^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)\s*$", pubspec_text, re.M)
    if not m:
        raise GateError("pubspec.yaml 里没有 version: x.y.z+n")
    return m.group(1), int(m.group(2))


def file_text(api, path, ref):
    c = api.get(f"/contents/{path}?ref={ref}")
    return base64.b64decode(c["content"]).decode("utf-8"), c["sha"]


def check_changelog(version, changelog_md, changelog_dart, pubspec_text):
    problems = []
    if not re.search(rf"^### {re.escape(version)}\b", changelog_md, re.M):
        problems.append(f"CHANGELOG.md 没有「### {version}」")
    m = re.search(rf"'{re.escape(version)}':\s*\[(.*?)\]", changelog_dart, re.S)
    if not m or not re.search(r"'[^']+'", m.group(1)):
        problems.append(f"应用内更新说明（changelog.dart）没有 '{version}' 或为空")
    if parse_version(pubspec_text)[0] != version:
        problems.append(f"pubspec 版本 {parse_version(pubspec_text)[0]} ≠ {version}")
    return problems


def latest_runs(api, sha, event=None, branch=None):
    q = f"/actions/runs?head_sha={sha}&per_page=50"
    runs = api.get(q).get("workflow_runs", [])
    if event:
        runs = [r for r in runs if r.get("event") == event]
    if branch:
        runs = [r for r in runs if r.get("head_branch") == branch]
    by_name = {}
    for r in sorted(runs, key=lambda r: r["created_at"]):
        by_name[r["name"]] = r  # 每个工作流取最新一次
    return by_name


def require_green(runs, names, what):
    for n in names:
        r = runs.get(n)
        if r is None:
            raise GateError(f"{what}：没有找到「{n}」的运行")
        if r["status"] != "completed":
            raise GateError(f"{what}：「{n}」#{r['run_number']} 还没跑完（{r['status']}）")
        if r["conclusion"] != "success":
            raise GateError(f"{what}：「{n}」#{r['run_number']} 结论 {r['conclusion']}")
        log(f"  ✓ {n} #{r['run_number']} success")


def check_windows_smoke(api, run):
    jobs = api.get(f"/actions/runs/{run['id']}/jobs?per_page=50").get("jobs", [])
    smoke = [(j["name"], s["name"], s.get("conclusion")) for j in jobs for s in j.get("steps", []) if "Smoke test" in s["name"]]
    if not smoke:
        raise GateError("Windows 运行里没有 Smoke test 步骤")
    bad = [f"{s}={c}" for _, s, c in smoke if c != "success"]
    if bad:
        raise GateError("Windows 冒烟未全过：" + "，".join(bad))
    if not any("recovery" in s for _, s, _ in smoke):
        raise GateError("Windows 冒烟里没有 recovery")
    log(f"  ✓ Windows 冒烟 {len(smoke)} 步全部成功（含 recovery）")


def wait_run(api, find, what, timeout_s, poll_s):
    """等 find() 返回的运行完成；find 返回 None 表示还没出现。"""
    t0 = time.time()
    while time.time() - t0 < timeout_s:
        r = find()
        if r and r["status"] == "completed":
            return r
        time.sleep(poll_s)
    raise GateError(f"{what}：等待超时")


def e2e_runs(api, sha):
    runs = api.get(f"/actions/workflows/{E2E_FILE}/runs?head_sha={sha}&event=workflow_dispatch&per_page=20").get("workflow_runs", [])
    return sorted(runs, key=lambda r: r["created_at"])


def run_e2e_twice(api, branch, sha, dry, reuse, poll_s, timeout_s):
    if reuse:
        done = [r for r in e2e_runs(api, sha) if r["status"] == "completed"]
        tail = done[-2:]
        if len(tail) == 2 and all(r["conclusion"] == "success" for r in tail):
            log(f"  ✓ 复用已有 e2e #{tail[0]['run_number']} / #{tail[1]['run_number']}（都成功）")
            return
        log("  已有 e2e 不满足连续 2 次成功，重新触发")
    for i in (1, 2):
        if dry:
            log(f"  [dry-run] 将触发 e2e 第 {i} 次（{branch}，lite=false，ram=4096M），等完成")
            continue
        before = {r["id"] for r in e2e_runs(api, sha)}
        api.write("POST", f"/actions/workflows/{E2E_FILE}/dispatches",
                  {"ref": branch, "inputs": {"lite": "false", "ram": "4096M", "weak_net": "true"}})

        def find():
            new = [r for r in e2e_runs(api, sha) if r["id"] not in before]
            return new[-1] if new else None

        r = wait_run(api, find, f"e2e 第 {i} 次", timeout_s, poll_s)
        if r["conclusion"] != "success":
            raise GateError(f"e2e 第 {i} 次 #{r['run_number']} 结论 {r['conclusion']}")
        log(f"  ✓ e2e 第 {i} 次 #{r['run_number']} success")


def fast_forward_main(api, sha, dry):
    main = api.get("/git/ref/heads/main")["object"]["sha"]
    if main == sha:
        log("  ✓ main 已在该提交")
        return
    cmp = api.get(f"/compare/{main}...{sha}")
    if cmp.get("status") != "ahead":
        raise GateError(f"main 不能快进到 {sha[:8]}（compare 状态 {cmp.get('status')}），停止，不强推")
    if dry:
        log(f"  [dry-run] 将把 main 从 {main[:8]} 快进到 {sha[:8]}（ahead {cmp.get('ahead_by')}）")
        return
    api.write("PATCH", "/git/refs/heads/main", {"sha": sha, "force": False})
    log(f"  ✓ main 快进 {main[:8]} → {sha[:8]}")


def create_tag(api, tag, sha, version, dry):
    try:
        ref = api.get(f"/git/ref/tags/{tag}")
        obj = ref["object"]
        target = api.get(f"/git/tags/{obj['sha']}")["object"]["sha"] if obj["type"] == "tag" else obj["sha"]
        if target != sha:
            raise GateError(f"{tag} 已存在但指向 {target[:8]}，不是 {sha[:8]}")
        if obj["type"] != "tag":
            raise GateError(f"{tag} 已存在但不是附注 tag")
        log(f"  ✓ 附注 tag {tag} 已存在并指向 {sha[:8]}")
        return
    except urllib.error.HTTPError as e:
        if e.code != 404:
            raise
    if dry:
        log(f"  [dry-run] 将建附注 tag {tag} → {sha[:8]}")
        return
    t = api.write("POST", "/git/tags", {"tag": tag, "message": f"穿云 {version}", "object": sha, "type": "commit"})
    api.write("POST", "/git/refs", {"ref": f"refs/tags/{tag}", "sha": t["sha"]})
    log(f"  ✓ 附注 tag {tag}（对象 {t['sha'][:8]}）→ {sha[:8]}")


def find_release(api, tag):
    for r in api.get("/releases?per_page=30"):
        if r.get("tag_name") == tag:
            return r
    return None


def check_sha256(api, release):
    assets = {a["name"]: a for a in release.get("assets", [])}
    for name in ASSETS:
        a, s = assets.get(name), assets.get(name + ".sha256")
        if a is None or s is None:
            raise GateError(f"发布页缺 {name} 或 {name}.sha256")
        real = hashlib.sha256(api.download(a["id"])).hexdigest()
        listed = api.download(s["id"]).decode().split()[0].lower()
        digest = (a.get("digest") or "").replace("sha256:", "").lower()
        if real != listed:
            raise GateError(f"{name}：实际 sha256 {real[:12]} ≠ .sha256 文件 {listed[:12]}")
        if digest and digest != real:
            raise GateError(f"{name}：GitHub digest {digest[:12]} ≠ 实际 {real[:12]}")
        log(f"  ✓ {name} sha256 {real[:12]}… 一致" + ("（含 GitHub digest）" if digest else ""))


def release(args, api=None, sleep_poll=30):
    api = api or Api()
    version, branch, dry = args.version, args.branch, args.dry_run
    tag = f"v{version}"
    log(f"穿云 {version} 发版{'（dry-run，只读）' if dry else ''}：分支 {branch}")
    sha = api.get(f"/git/ref/heads/{branch}")["object"]["sha"]
    log(f"分支提交 {sha[:8]}")
    done = []

    log("1. 分支 CI")
    runs = latest_runs(api, sha, event="push", branch=branch)
    require_green(runs, [ANDROID_WF, WINDOWS_WF, MAC_WF], "分支 CI")
    done.append("branch-ci")

    log("2. Windows 冒烟")
    check_windows_smoke(api, runs[WINDOWS_WF])
    done.append("windows-smoke")

    log("3. 更新说明")
    pub, _ = file_text(api, "pubspec.yaml", sha)
    md, _ = file_text(api, "CHANGELOG.md", sha)
    dart, _ = file_text(api, "lib/features/muse/data/changelog.dart", sha)
    problems = check_changelog(version, md, dart, pub)
    if problems:
        raise GateError("；".join(problems))
    log("  ✓ CHANGELOG.md、应用内更新说明、pubspec 版本一致")
    done.append("changelog")

    log("4. 手动 e2e 连续 2 次")
    run_e2e_twice(api, branch, sha, dry, args.reuse_e2e, sleep_poll, 100 * 60)
    done.append("e2e")

    log("5. main 快进")
    fast_forward_main(api, sha, dry)
    done.append("main-ff")

    log("6. 附注 tag")
    create_tag(api, tag, sha, version, dry)
    done.append("tag")

    log("7. tag CI")
    if dry:
        log(f"  [dry-run] 将等 {tag} 的「{ANDROID_WF}」「{WINDOWS_WF}」「{MAC_WF}」都成功")
    else:
        def tag_runs():
            rs = latest_runs(api, sha, event="push", branch=tag)
            if all(n in rs and rs[n]["status"] == "completed" for n in (ANDROID_WF, WINDOWS_WF, MAC_WF)):
                return {"status": "completed", "runs": rs}
            return None
        got = wait_run(api, tag_runs, "tag CI", 120 * 60, sleep_poll)
        require_green(got["runs"], [ANDROID_WF, WINDOWS_WF, MAC_WF], "tag CI")
    done.append("tag-ci")

    log("8. 发布包 sha256")
    rel = find_release(api, tag)
    if dry:
        log(f"  [dry-run] 将核对 {len(ASSETS)} 个包（发布页{'已有' if rel else '尚未生成'}）")
    else:
        if rel is None:
            raise GateError(f"没有找到 {tag} 的发布页")
        check_sha256(api, rel)
    done.append("sha256")

    log("9. 发布页")
    if dry:
        log("  [dry-run] 将把草稿改为正式发布并设为 Latest")
    else:
        if not (rel.get("body") or "").strip():
            raise GateError("发布说明为空")
        if rel.get("draft") or rel.get("prerelease"):
            api.write("PATCH", f"/releases/{rel['id']}", {"draft": False, "prerelease": False, "make_latest": "true"})
        log(f"  ✓ 已发布 {tag}（Latest）")
    done.append("publish")

    log("10. 删锁")
    lock = f"docs/LOCK-rel-{version}"
    try:
        _, lock_sha = file_text(api, lock, "main")
    except urllib.error.HTTPError as e:
        if e.code != 404:
            raise
        lock_sha = None
    if lock_sha is None:
        log(f"  ✓ main 上没有 {lock}")
    elif dry:
        log(f"  [dry-run] 将删除 main 上的 {lock}")
    else:
        api.write("DELETE", f"/contents/{lock}", {"message": f"穿云 {version} 已发布，删除锁文件", "sha": lock_sha, "branch": "main"})
        log(f"  ✓ 已删除 {lock}")
    done.append("unlock")
    log("完成：" + " → ".join(done))
    return done


# ---------------------------------------------------------------- self-test（假接口，无网络）

class FakeApi(Api):
    def __init__(self):
        super().__init__(token="x")
        self.sha = "c" * 40
        self.main = "a" * 40
        self.tags = {}
        self.e2e = []
        self.release = {"id": 7, "tag_name": "v9.9.9", "draft": True, "prerelease": False, "body": "- 改动", "assets": []}
        self.blobs = {}
        aid = 100
        for n in ASSETS:
            data = n.encode() * 3
            h = hashlib.sha256(data).hexdigest()
            self.blobs[aid] = data
            self.blobs[aid + 1] = f"{h}  {n}\n".encode()
            self.release["assets"] += [{"id": aid, "name": n, "digest": "sha256:" + h}, {"id": aid + 1, "name": n + ".sha256"}]
            aid += 2
        self.files = {
            "pubspec.yaml": "name: x\nversion: 9.9.9+1\n",
            "CHANGELOG.md": "# Changelog\n\n### 9.9.9 - 2026-12-18\n\n- x\n",
            "lib/features/muse/data/changelog.dart": "const museChangelog = {\n  '9.9.9': [\n    '改动',\n  ],\n};\n",
            "docs/LOCK-rel-9.9.9": "lock",
        }

    def _run(self, i, name, event, branch, conclusion="success"):
        return {"id": i, "run_number": i, "name": name, "event": event, "head_branch": branch, "status": "completed",
                "conclusion": conclusion, "created_at": f"2026-12-18T00:00:{i:02d}Z"}

    def get(self, path):
        if path.startswith("/git/ref/heads/"):
            return {"object": {"sha": self.main if path.endswith("/main") else self.sha}}
        if path.startswith("/actions/runs?head_sha="):
            rs = [self._run(1, ANDROID_WF, "push", "rel-9.9.9"), self._run(2, WINDOWS_WF, "push", "rel-9.9.9"),
                  self._run(5, MAC_WF, "push", "rel-9.9.9")]
            if "v9.9.9" in self.tags:
                rs += [self._run(3, ANDROID_WF, "push", "v9.9.9"), self._run(4, WINDOWS_WF, "push", "v9.9.9"),
                       self._run(6, MAC_WF, "push", "v9.9.9")]
            return {"workflow_runs": rs}
        if path.startswith("/actions/runs/2/jobs"):
            return {"jobs": [{"name": "windows", "steps": [{"name": "Smoke test - app", "conclusion": "success"},
                                                           {"name": "Smoke test - recovery (never leave the PC offline)", "conclusion": "success"}]}]}
        if path.startswith("/contents/"):
            p = path[len("/contents/"):].split("?")[0]
            if p not in self.files:
                raise urllib.error.HTTPError(path, 404, "nf", None, None)
            return {"content": base64.b64encode(self.files[p].encode()).decode(), "sha": "f" * 40}
        if path.startswith(f"/actions/workflows/{E2E_FILE}/runs"):
            return {"workflow_runs": list(self.e2e)}
        if path.startswith("/compare/"):
            return {"status": "ahead", "ahead_by": 3}
        if path.startswith("/git/ref/tags/"):
            t = path.rsplit("/", 1)[1]
            if t not in self.tags:
                raise urllib.error.HTTPError(path, 404, "nf", None, None)
            return {"object": {"sha": "t" * 40, "type": "tag"}}
        if path.startswith("/git/tags/"):
            return {"object": {"sha": self.sha}}
        if path.startswith("/releases?"):
            return [self.release]
        raise AssertionError("unexpected GET " + path)

    def download(self, asset_id):
        return self.blobs[asset_id]

    def write(self, method, path, body=None):
        self.writes.append((method, path))
        if path.endswith("/dispatches"):
            n = len(self.e2e) + 10
            self.e2e.append({"id": n, "run_number": n, "status": "completed", "conclusion": "success", "created_at": f"2026-12-18T01:00:{n:02d}Z"})
            return {}
        if path == "/git/tags":
            return {"sha": "t" * 40}
        if path == "/git/refs":
            self.tags["v9.9.9"] = True
            return {}
        if path.startswith("/releases/"):
            self.release["draft"] = False
            return {}
        return {}


def self_test():
    ns = argparse.Namespace(version="9.9.9", branch="rel-9.9.9", dry_run=True, reuse_e2e=False)
    dry = FakeApi()
    assert release(ns, dry, sleep_poll=0) == STEPS, "dry-run 应走完全部步骤"
    assert dry.writes == [], f"dry-run 不得写：{dry.writes}"
    ns.dry_run = False
    real = FakeApi()
    assert release(ns, real, sleep_poll=0) == STEPS
    kinds = [m + " " + p.split("?")[0] for m, p in real.writes]
    want = [
        f"POST /actions/workflows/{E2E_FILE}/dispatches",
        f"POST /actions/workflows/{E2E_FILE}/dispatches",
        "PATCH /git/refs/heads/main",
        "POST /git/tags",
        "POST /git/refs",
        "PATCH /releases/7",
        "DELETE /contents/docs/LOCK-rel-9.9.9",
    ]
    assert kinds == want, kinds
    # 门槛不过就停：更新说明缺版本
    bad = FakeApi()
    bad.files["CHANGELOG.md"] = "# Changelog\n"
    try:
        release(ns, bad, sleep_poll=0)
        raise AssertionError("缺更新说明应停止")
    except GateError:
        pass
    assert bad.writes == [], "门槛不过时不得写"
    # sha256 不一致就停，且不发布
    tamper = FakeApi()
    tamper.blobs[100] = b"changed"
    try:
        release(ns, tamper, sleep_poll=0)
        raise AssertionError("sha256 不一致应停止")
    except GateError:
        pass
    assert not any(p.startswith("/releases/") for _, p in tamper.writes), "sha256 不过不得发布"
    print("self-test ok")


def main():
    ap = argparse.ArgumentParser(description="穿云发版（按现有门槛串起）")
    ap.add_argument("--version")
    ap.add_argument("--branch")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--reuse-e2e", action="store_true")
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args()
    if args.self_test:
        self_test()
        return
    if not args.version:
        here = os.path.dirname(os.path.abspath(__file__))
        with open(os.path.join(here, "..", "pubspec.yaml"), encoding="utf-8") as f:
            args.version = parse_version(f.read())[0]
    args.branch = args.branch or f"rel-{args.version}"
    try:
        release(args)
    except GateError as e:
        log(f"✗ 门槛未过，停止：{e}")
        sys.exit(1)


if __name__ == "__main__":
    main()
