"""dmgbuild settings for Selenotch (Selenotch.app + YouTube Music.app + Applications + licenses)."""

import os

out_dir = os.environ["DMG_SOURCE_DIR"]

volume_name = os.environ.get("DMG_VOLUME_NAME", "Selenotch")
format = "UDZO"
compression_level = 9

files = [
    os.path.join(out_dir, "Selenotch.app"),
    os.path.join(out_dir, "YouTube Music.app"),
    os.path.join(out_dir, "licenses"),
]
symlinks = {"Applications": "/Applications"}

# Clean two-column layout: both apps on the left, Applications & licenses on the right
window_rect = ((120, 120), (680, 420))
icon_size = 112
icon_locations = {
    "Selenotch.app": (170, 140),
    "YouTube Music.app": (170, 300),
    "Applications": (510, 180),
    "licenses": (510, 320),
}

show_statusbar = False
show_tabview = False
show_toolbar = False
