"""Build the installable CIA and both filenames for the same CCI cartridge."""
from pathlib import Path
from tempfile import TemporaryDirectory
import os
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]


def card_settings(rsf):
    # CARD2 stores saves on the cartridge. Keep the image trimmed to used space.
    for field, value in (("MediaSize", "1GB"), ("MediaType", "Card2"),
                         ("CardDevice", "None"), ("UseOnSD", "false")):
        rsf, count = re.subn(rf"(?m)^([ \t]*{field}[ \t]*:[ \t]*)\S+",
                             rf"\g<1>{value}", rsf)
        if count != 1:
            raise ValueError(f"Expected one {field} field in the RSF")
    return rsf


def package(name, engine, rsf, icon):
    config = (ROOT / "config.lua").read_text(encoding="utf-8")
    match = re.search(r'(?m)^CONFIG\.Version\s*=\s*"([0-9]+(?:\.[0-9]+)*)"', config)
    if not match:
        raise ValueError("Missing numeric CONFIG.Version in config.lua")
    version = "v" + match.group(1)
    release = ROOT / "build" / version
    release.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=release) as temp:
        work = Path(temp)
        for fmt, settings in (("cia", rsf), ("cci", card_settings(rsf))):
            spec = work / f"{fmt}.rsf"
            spec.write_text(settings, encoding="utf-8")
            subprocess.run([os.environ.get("MAKEROM", "makerom"), "-f", fmt,
                            "-o", work / f"{name}.{fmt}", "-elf", engine, "-rsf", spec,
                            "-icon", icon, "-banner", ROOT / "meta/banner.bin",
                            "-exefslogo", "-target", "t"], cwd=ROOT, check=True)
        shutil.copyfile(work / f"{name}.cci", work / f"{name}.3ds")
        # Stage all outputs before replacing any previous build.
        for ext in ("cia", "3ds", "cci"):
            shutil.copyfile(work / f"{name}.{ext}", work / f"{name}-{version}.{ext}")
        for ext in ("cia", "3ds", "cci"):
            (work / f"{name}.{ext}").replace(ROOT / f"{name}.{ext}")
            output = release / f"{name}-{version}.{ext}"
            (work / output.name).replace(output)
            print(f"Built {output.relative_to(ROOT)}")


if __name__ == "__main__":
    package("jinyong-legend-3ds", Path(sys.argv[1]).resolve(),
            (ROOT / "meta/jy.rsf").read_text(), ROOT / "meta/logo.bin")
