"""Boot both release images on the Azahar core (ID 2, shared with ZETA 3DS Pro)."""
from array import array
import os
from pathlib import Path
import subprocess
import tempfile
import time

import story_dump

ROOT = Path(__file__).resolve().parents[1]
RATE = 32728  # Stereo signed 16-bit samples from azahar_dump.


def check(exe, core, image, home):
    (home / "Library/Application Support").mkdir(parents=True)
    env = dict(os.environ, HOME=str(home), CFFIXED_USER_HOME=str(home),
               XDG_DATA_HOME=str(home), XDG_CONFIG_HOME=str(home), XDG_CACHE_HOME=str(home))
    pcm = home / "audio.pcm"
    with (home / "core.log").open("wb") as log, subprocess.Popen(
        [exe, core, image], cwd=home, env=env, stdout=subprocess.DEVNULL, stderr=log
    ) as proc:
        try:
            deadline = time.monotonic() + 60
            while proc.poll() is None:
                if pcm.exists() and pcm.stat().st_size >= RATE * 4 * 10:
                    (home / "stop").touch()
                    proc.wait(timeout=10)
                    break
                if time.monotonic() >= deadline:
                    raise TimeoutError(image)
                time.sleep(0.1)
        finally:
            if proc.poll() is None:
                proc.kill()
    game = next(home.rglob("game.log"), None)
    lines = game.read_text().splitlines() if game else []
    audio = [line for line in lines if "[AUDIO]" in line]
    # Azahar can play CSND while ZETA silently accepts it. Require both the
    # intended backend and sustained, non-constant PCM from the title screen.
    if not any(line.endswith(" NDSP") for line in audio):
        raise RuntimeError(f"{image.name}: expected NDSP on emulator ID 2, got {audio}")
    if proc.returncode or any(home.rglob("crash.log")):
        raise RuntimeError(f"{image.name}: Azahar exited with {proc.returncode}, {audio}")
    with pcm.open("rb") as stream:
        stream.seek(6 * RATE * 4)
        for second in range(6, 10):
            samples = array("h", stream.read(RATE * 4))[::2]
            if len(samples) != RATE or max(samples) - min(samples) < 64:
                raise RuntimeError(f"{image.name}: no title audio at {second}s")
    print(f"PASS {image.name}: NDSP, title audio at 6–10s")


if __name__ == "__main__":
    core = Path(os.getenv("AZAHAR_CORE", ROOT / "build/mac-test/azahar_libretro.dylib")).resolve()
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp).resolve()
        exe = story_dump.build(work)
        for name in ("jinyong-legend-3ds", "canglong-zhuri-3ds"):
            check(exe, core, ROOT / (name + ".3ds"), work / name)
