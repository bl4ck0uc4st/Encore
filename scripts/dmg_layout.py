"""Builds Encore's disk image with its designed window. Called by make_dmg.sh.

    dmg_layout.py <Encore.app> <output.dmg> <background.png> <volume icon> <volume name>

The background comes in two sizes, name.png and name@2x.png. dmgbuild joins them into one file,
so it's sharp on every display.
"""
import shutil
import subprocess
import sys
from pathlib import Path

import dmgbuild
from dmgbuild import core

# The same places as in Design/disk_image.py.
WINDOW = (660, 420)
ENCORE = (172, 226)
APPLICATIONS = (488, 226)
TITLE_BAR = 28


class NoBookmark:
    """Since macOS 26.2, Finder shows no background when the layout also holds a bookmark to it.

    dmgbuild stopped writing one in version 1.6.7. The Python that comes with Apple's tools can
    only run 1.6.5, so this leaves the bookmark out there too.
    """

    @staticmethod
    def for_file(path):
        return None


def add_volume_icon(icon):
    """dmgbuild uses SetFile for this, which isn't on every Mac. One attribute does the same."""

    def hook(volume, options):
        shutil.copyfile(icon, Path(volume) / ".VolumeIcon.icns")
        has_custom_icon = "0" * 16 + "0400" + "0" * 44
        subprocess.run(["/usr/bin/xattr", "-wx", "com.apple.FinderInfo", has_custom_icon, volume], check=True)

    return hook


def main():
    app, output, background, icon, name = sys.argv[1:]
    core.Bookmark = NoBookmark
    dmgbuild.build_dmg(output, name, settings={
        "format": "ULFO",
        "filesystem": "HFS+",
        "files": [(str(Path(app).resolve()), "Encore.app")],
        "symlinks": {"Applications": "/Applications"},
        "background": str(Path(background).resolve()),
        "window_rect": ((220, 160), (WINDOW[0], WINDOW[1] + TITLE_BAR)),
        "default_view": "icon-view",
        "icon_size": 128,
        "text_size": 13,
        "arrange_by": None,
        "icon_locations": {
            "Encore.app": ENCORE,
            "Applications": APPLICATIONS,
            # Below the window, for people who have hidden files showing.
            ".background.tiff": (130, 640),
            ".VolumeIcon.icns": (330, 640),
            ".DS_Store": (530, 640),
        },
        "create_hook": add_volume_icon(icon),
    })


if __name__ == "__main__":
    main()
