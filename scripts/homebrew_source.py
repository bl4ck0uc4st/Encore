"""Package the source for Homebrew. Run with --update to refresh the cask before release."""
import argparse
import hashlib
from pathlib import Path
import plistlib
import re
import subprocess
import zipfile


ROOT = Path(__file__).resolve().parents[1]
CASK = ROOT / "Casks/encore.rb"
ARCHIVE = ROOT / "build/Encore-source.zip"


def package():
    # Only versioned build inputs belong in the ZIP. Excluding the cask itself means
    # its digest can be committed before the release exists.
    inputs = ["Package.swift", "Sources", "Tests", "Resources", "LICENSE", "build.sh", "scripts/check_app.sh"]
    files = subprocess.check_output(["git", "ls-files", "-z", "--", *inputs], cwd=ROOT)
    ARCHIVE.parent.mkdir(exist_ok=True)
    with zipfile.ZipFile(ARCHIVE, "w") as archive:
        for name in sorted(files.decode().rstrip("\0").split("\0")):
            path = ROOT / name
            if path.is_symlink() or not path.is_file():
                raise SystemExit(f"Expected a regular file at {name}")
            # Fixed dates and permissions, with no compression differences between builders.
            entry = zipfile.ZipInfo("Encore/" + name)
            entry.create_system = 3
            entry.external_attr = (0o100755 if name.endswith(".sh") else 0o100644) << 16
            archive.writestr(entry, path.read_bytes())
    return hashlib.sha256(ARCHIVE.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--update", action="store_true", help="write the version and digest into the cask")
    args = parser.parse_args()
    version = plistlib.loads((ROOT / "Resources/Info.plist").read_bytes())["CFBundleShortVersionString"]
    digest = package()
    original = CASK.read_text()
    cask = original
    for key, value in [("version", version), ("sha256", digest)]:
        cask, count = re.subn(f'^  {key} "[^"]+"$', f'  {key} "{value}"', cask, flags=re.MULTILINE)
        if count != 1:
            raise SystemExit(f"Expected one {key} in {CASK.name}")
    if cask != original:
        if not args.update:
            raise SystemExit("Homebrew source changed. Run python3 scripts/homebrew_source.py --update and commit the cask.")
        CASK.write_text(cask)
    print(f"Encore {version}  {ARCHIVE.name}  {digest}")


if __name__ == "__main__":
    main()
