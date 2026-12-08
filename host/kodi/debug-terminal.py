# Run by Kodi (keymap: Ctrl+Alt+T). Switches the screen to the normal text console (a login prompt) on VT2.
# Kodi keeps running behind it; press Ctrl+Alt+F7 to come back. The kodi user may run exactly this one sudo command.
import subprocess
subprocess.Popen(["sudo", "-n", "/usr/bin/chvt", "2"])
