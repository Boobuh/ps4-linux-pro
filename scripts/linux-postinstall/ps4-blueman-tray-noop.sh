#!/bin/sh
# PS4-NO-DOCK-TRAY
# blueman-applet always launch()'s /usr/bin/blueman-tray (BIN_DIR) when BT is up.
# StatusIcon is __unloadable__=False so gsettings !StatusIcon cannot stop that.
# Our tray Bluetooth is the JWM TrayButton from ps4-tray.conf only.
# Keep blueman-applet for org.blueman.Applet DBus (manager / pairing).
exit 0
