# The disk image of the Mac: the app beside Applications (dmgbuild; bundle.sh calls it with -D app=… -D here=…).
app = defines['app']
files = [app]
symlinks = {'Applications': '/Applications'}
icon = app + '/Contents/Resources/AppIcon.icns'
background = defines['here'] + '/mac.png'
format = 'UDZO'
window_rect = ((240, 200), (640, 520))
default_view = 'icon-view'
show_toolbar = show_sidebar = show_status_bar = show_tab_view = show_pathbar = False
icon_size = 112
text_size = 13
icon_locations = {'OWO Splitter.app': (170, 190), 'Applications': (470, 190)}
