#!/usr/bin/env python3
"""python3 test_focal_lite.py : build, run the logic self-test, then a headless launch against a scratch config.
Never shows the overlay and never touches your real config or LaunchAgents."""
import os, subprocess, tempfile
from pathlib import Path
H = Path(__file__).resolve().parent
subprocess.run([str(H / "build.sh")], check=True, capture_output=True)
r = subprocess.run([str(H / "build/focal-lite"), "--selftest"], capture_output=True, text=True)
assert "focal-lite tests ok" in r.stdout, r.stdout


def smoke(cfg=None):
    with tempfile.TemporaryDirectory() as home:
        d = Path(home) / "cfg"; d.mkdir(); a = Path(home) / "agents"
        if cfg: (d / "config.json").write_text(cfg)
        env = {**os.environ, "FOCAL_LITE_DIR": str(d), "FOCAL_LITE_AGENT_DIR": str(a)}
        s = subprocess.run([str(H / "build/focal-lite"), "--smoke"], capture_output=True, text=True, timeout=20, env=env)
        assert "smoke ok" in s.stdout, s.stdout + s.stderr
        assert not a.exists(), "a launch must not write a login item on its own"
        return s.stdout


BASE = '"workMin":45,"breakMin":5,"stageEveryMin":2,"holdSec":120,"easeAfterSec":120,"easeRate":2,"grantMin":15,"maxGrantsPerDay":2,"reasonMinChars":15,"cooldownSec":20,"pausedUntil":0'
assert "smoke ok: 50.0 min block" in smoke()                                              # no config yet: defaults
assert "card 00FF88 44pt bottom" in smoke('{' + BASE + ',"card":{"hex":"00ff88","size":44,"pos":"bottom"}}')   # saved message style is honored
assert "smoke ok: 45.0 min block" in smoke('{' + BASE + ',"breakSound":true}')            # your block length is what runs
assert "smoke ok: 45.0 min block" in smoke('{' + BASE + ',"someFutureKey":1}')              # unknown keys from another build are ignored
assert "smoke ok: 45.0 min block" in smoke('{"workMin":45}')                              # missing keys take the defaults, the saved value is kept
assert "smoke ok: 50.0 min block" in smoke('{"workMin":0}')                               # an unusable value falls back to a clean config
assert "smoke ok: 50.0 min block" in smoke("not json")                                    # a broken config falls back to defaults

# the shipped binary must open on macOS 13+ and on both chips
import re
archs = subprocess.run(["lipo", "-archs", str(H / "build/focal-lite")], capture_output=True, text=True).stdout.split()
assert set(archs) == {"arm64", "x86_64"}, archs
vt = subprocess.run(["vtool", "-show-build", str(H / "build/focal-lite")], capture_output=True, text=True).stdout
mins = re.findall(r"minos (\d+)\.", vt)
assert mins and all(int(m) <= 13 for m in mins), f"minos too new: {mins}"
# a state file left by an earlier run is read at launch without crashing, junk state is ignored
with tempfile.TemporaryDirectory() as home:
    d = Path(home) / "cfg"; d.mkdir(); (d / "state.json").write_text("junk")
    env = {**os.environ, "FOCAL_LITE_DIR": str(d), "FOCAL_LITE_AGENT_DIR": str(Path(home) / "a")}
    s = subprocess.run([str(H / "build/focal-lite"), "--smoke"], capture_output=True, text=True, timeout=20, env=env)
    assert "smoke ok" in s.stdout, s.stdout + s.stderr
print("focal-lite all ok")
