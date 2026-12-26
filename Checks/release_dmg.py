"""Verify an already published universal DMG on a clean macOS runner."""
import hashlib
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile


def release(tag, digest):
    match = re.fullmatch(r"v(\d+\.\d+\.\d+)(?:-preview\.\d+)?", tag, flags=re.ASCII)
    if not match or not re.fullmatch(r"[a-fA-F0-9]{64}", digest):
        raise ValueError("Supply the release tag and the independently recorded DMG SHA-256")
    version = match[1]
    return version, f"https://github.com/Geeprox/Dockit/releases/download/{tag}/Dockit-{version}-universal.dmg"


def check_image(image, digest):
    actual = hashlib.sha256(image.read_bytes()).hexdigest()
    if actual != digest.lower():
        raise ValueError(f"Unexpected DMG digest {actual}")
    print("Verified public DMG", actual, flush=True)


def run(*args, **kwargs):
    subprocess.run(args, check=True, timeout=90, **kwargs)


def verify(tag, digest):
    version, url = release(tag, digest)
    if sys.platform != "darwin" or os.getenv("GITHUB_ACTIONS") != "true":
        raise SystemExit("Run this check on a disposable Mac in GitHub Actions")
    with tempfile.TemporaryDirectory() as folder:
        root = Path(folder)
        image, volume, app = root/"public.dmg", root/"volume", root/"Applications"/"Dockit.app"
        run("curl", "--proto", "=https", "--proto-redir", "=https", "--retry", "2",
            "--max-time", "25", "-fsSL", "-o", image, url)
        check_image(image, digest)
        run("hdiutil", "verify", image)
        volume.mkdir()
        app.parent.mkdir()
        run("hdiutil", "attach", "-readonly", "-nobrowse", "-mountpoint", volume, image)
        try:
            original = volume/"Dockit.app"
            if original.is_symlink() or not original.is_dir():
                raise ValueError("Expected Dockit.app in the disk image")
            run("ditto", original, app)
        finally:
            run("hdiutil", "detach", volume)
        contents = app/"Contents"
        info = plistlib.loads((contents/"Info.plist").read_bytes())
        if info["CFBundleIdentifier"] != "app.dockit.dock" or info["CFBundleShortVersionString"] != version:
            raise ValueError("Unexpected app or version")
        run("codesign", "--verify", "--deep", "--strict", "--verbose=2", app)
        for executable in ["MacOS/Dockit", "Helpers/DockitTabs", "Helpers/DockitHook"]:
            run("lipo", contents/executable, "-verify_arch", "arm64", "x86_64")
        run(contents/"MacOS/Dockit", "--verify-layout", cwd=root)
        print("Launched the public release after detaching the DMG", tag, os.uname().machine)


if __name__ == "__main__":
    verify(os.environ["RELEASE_TAG"], os.environ["DMG_SHA256"])
