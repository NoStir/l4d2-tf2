"""
Build build/tf2c_for_players.zip: what a friend needs to join the server.

    python tools/make_player_zip.py

Contents: "Install TF2 Classes.bat" + install.ps1 (tools/player_installer), the add-on
(build/tf2c_assets.vpk) and the sounds (assets/tf2c_sounds/sound/tf2c), laid out as a
left4dead2 folder so it can also be copied by hand.
"""
import os
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "build", "tf2c_for_players.zip")

README = r"""TF2 Classes for L4D2 - player files

EASY WAY
1. Right-click this zip and choose "Extract All...", then open the extracted folder.
2. Double-click "Install TF2 Classes.bat".
   (If Windows says "Windows protected your PC", click "More info", then "Run anyway".)
3. Follow what it says. It finds Left 4 Dead 2 by itself and copies everything in.
4. First time only: start L4D2, open the console (~ key), type
       snd_rebuildaudiocache
   press Enter, then restart the game. (L4D2 only plays new sounds after this.)
5. Join the server from the console with:  connect <host's IP>:27015

BY HAND (if the installer doesn't work)
1. Close Left 4 Dead 2.
2. In Steam: right-click Left 4 Dead 2 > Manage > Browse local files.
3. Copy the "left4dead2" folder from this zip into that folder, so it merges with the
   "left4dead2" folder already there. You should end up with:
     left4dead2\addons\tf2c_assets.vpk
     left4dead2\sound\tf2c\  (25 .wav files)
4. Start L4D2. Under Add-ons in the main menu, make sure
   "TF2 Classes: Engineer Buildings" is ticked.
5. Then steps 4 and 5 above.
"""


def main():
    vpk = os.path.join(ROOT, "build", "tf2c_assets.vpk")
    sounds = os.path.join(ROOT, "assets", "tf2c_sounds", "sound", "tf2c")
    installer = os.path.join(ROOT, "tools", "player_installer")
    tmp = OUT + ".tmp"
    with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as z:
        for name in ("Install TF2 Classes.bat", "install.ps1"):
            z.write(os.path.join(installer, name), name)
        z.writestr("READ ME - how to install.txt", README.replace("\n", "\r\n"))
        z.write(vpk, "left4dead2/addons/tf2c_assets.vpk")
        for fn in sorted(os.listdir(sounds)):
            if fn.endswith(".wav"):
                z.write(os.path.join(sounds, fn), f"left4dead2/sound/tf2c/{fn}")
    os.replace(tmp, OUT)
    with zipfile.ZipFile(OUT) as z:
        print(f"wrote {OUT}: {len(z.namelist())} files, {os.path.getsize(OUT) // 1024} KB")


main()
