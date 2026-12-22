# How Kite.dmg looks when it opens: her icon, an arrow and the Applications folder. Read by dmgbuild, see release.sh.
import os

app = defines["app"]
here = defines["here"]
format = "UDZO"
files = [app]
symlinks = {"Applications": "/Applications"}
background = os.path.join(here, "background.tiff")
badge_icon = None
icon = os.path.join(app, "Contents/Resources/Kite.icns")
window_rect = ((240, 220), (640, 428))
default_view = "icon-view"
show_status_bar = show_tab_view = show_toolbar = show_pathbar = show_sidebar = False
icon_size = 128
text_size = 14
icon_locations = {"Kite.app": (160, 210), "Applications": (480, 210)}
