# TF2 Classes Mod for L4D2!

A free fan mod: play as the nine TF2 classes as Survivors in Left 4 Dead 2.
Built as a SourceMod plugin running on a dedicated server.

**Working on it with someone?** New to git? Start with [GETTING_STARTED.md](GETTING_STARTED.md). Otherwise see [CONTRIBUTING.md](CONTRIBUTING.md): one plugin per
class, how to build, and why TF2's files never go in the repo.

## Status

**Prototype. Core, Engineer, Medic and Heavy compile cleanly on SourceMod 1.12 (`build/`); not yet tested in-game.**

| Plugin | What it does |
|---|---|
| `tf2classes.smx` (core, required) | `!class` menu, per-class health and speed, Scout double jump. Gives other plugins `TF2C_GetClientClass()` and `TF2C_OnClassChanged` (see `include/tf2classes.inc`). |
| `tf2c_engineer.smx` | Engineer metal and buildings. |
| `tf2c_medic.smx` | Medigun healing and ÜberCharge. |
| `tf2c_heavy.smx` | Minigun, Sandvich and melee abilities. |

Core details:
- Max health is the TF2 value ÷ ~1.5, so the Medic sits at L4D2's stock 100.
- Move speed is straight from TF2.
- Scout double jump: `tf2c_scout_doublejump_velocity`, default 290.

## Engineer

**Commands:** `!build` opens the build menu and `!destroy` removes a building.
Both take a number for key binds, e.g. `bind 5 "sm_build 1"`:
1 Sentry, 2 Dispenser, 3 Teleporter Entrance, 4 Teleporter Exit.

**Metal:** 200 max. You start full. Pressing USE on an ammo pile refills you to 200
(`tf2c_engi_ammopile_metal`), even if your gun is already full. A nearby Dispenser gives
40/50/60 every 5 seconds.

**Wrench:** hit your own building with any melee weapon, or press USE while looking at it.
Each hit repairs (3 HP per metal, up to 60 HP), restocks the sentry (40 shells, or 8 rockets
at level 3), then puts 25 metal toward the next level (200 per level). Hitting a building
that's still under construction speeds it up.

| Building | Cost | Level 1 / 2 / 3 |
|---|---|---|
| Sentry Gun | 130 | 4 / 8 / 8 shots a second, 20 damage each (`tf2c_sentry_damage`). Ammo 150 / 200 / 200. Level 3 adds rockets with splash (`tf2c_sentry_rocket_damage`), starting with a full load of 20 like TF2. Range 1100. Targets the nearest infected, with Specials counted as half as far. Never shoots the Witch. |
| Dispenser | 100 | Heals 2 / 3 / 4 HP a second and refills 5 / 7.5 / 10% of your reserve ammo a second, within 128 units. |
| Teleporters | 50 each | Stand on the entrance to go to the exit. Recharge 10 / 5 / 3 seconds. Both ends share a level. |

Buildings have 300 / 360 / 432 HP: TF2's 150 / 180 / 216 doubled (`tf2c_building_health_scale`).
Special Infected do half damage to them (`tf2c_building_infected_damage_scale`). Each Common
touching one does 1 damage a second (`tf2c_building_horde_damage`), capped at 6 a second per
building however big the crowd is (`tf2c_building_horde_damage_max`). Survivors can't hurt them.
They glow blue, turn red below half health, and are destroyed if you change class or leave.
`tf2c_engi_hud 1` shows your metal and building status.

**Models and sounds:** the real TF2 buildings in BLU colors, set up the way TF2's own code
does it (Valve's `source-sdk-2013`, `src/game/server/tf/tf_obj_*.cpp`):

| Stage | Sentry | Dispenser | Teleporter |
|---|---|---|---|
| Building ("build" anim) | `sentry1_heavy` | `dispenser` | `teleporter` |
| Finished, level 1/2/3 | `sentry1/2/3` | `dispenser_light`, `dispenser_lvl2_light`, `dispenser_lvl3_light` | `teleporter_light` |
| Upgrading (1.5 s, inactive) | `sentry2_heavy`, `sentry3_heavy` | `dispenser_lvl2`, `dispenser_lvl3` | (same model) |

- **Sentry:** aims with TF2's pose parameters (yaw negated, as in TF2's `MoveTurret`), sweeps
  50 degrees either side with the scan "ping" at each end, and plays the built/upgrade sound.
  Firing follows TF2's `CObjectSentrygun::Fire`: level 1 shoots from `muzzle`, levels 2-3
  alternate `muzzle_l` / `muzzle_r`, with no spread. Tracers and muzzle flashes (L4D2's
  `weapon_muzzle_flash_assaultrifle`, which ends by itself; the minigun flash runs until
  stopped, so it piled up into a smoke cloud) are pinned to those attachments, so they
  leave the real barrels as the gun moves. Level 3 launches real rockets
  (`sentry3_rockets.mdl`, 1100 u/s, smoke trail) from `rocket_l` that explode on impact.
- **Firing animation:** TF2 layers its `fire` / `fire_empty` gestures over the aim, which
  L4D2's props can't do. `build_assets.py` adds `tf2c_fire` and `tf2c_fire_empty` sequences
  to the sentry models: `idle_off` with its aim layers plus the fire animation as a third
  layer, written into slots the plugin doesn't use (`aim_nat`, `refpose`). The sentry plays
  them while shooting / clicking empty.
- **Rocket pod recoil:** each level 3 rocket plays TF2's `fire_rocket` (3 s, its gesture
  for every rocket). `build_assets.py` adds `tf2c_fire_rocket` to `sentry3`: the recoil over
  a 3 s cycle, with the guns' 1 s fire loop in each third, switched between idle / firing /
  empty by a new pose parameter (`tf2c_guns`). Players' games run prop animations
  themselves, so changing sequence would restart the recoil; the pose parameter lets the
  guns stop, fire or click empty while the pod keeps recoiling.
- **Dispenser:** a metal stock like TF2 (starts at 25, +40/50/60 every 6 s up to 400; Engineers
  draw from it). Both screens show TF2's meter with the needle on the stock. Blue beams go
  from the dispenser to everyone it's healing, with the heal and idle loops.
- **Teleporters:** arms spin up when both ends are ready, blur at full speed, spin down to 15%
  and back while recharging, and the entrance shows an arrow pointing at the exit. Spin loop
  per level, ready/send/receive sounds.

If the server doesn't have the VPK (or `tf2c_engi_tf2_assets 0`), it falls back to stock
L4D2 stand-ins: mounted minigun, ammo stack, manhole cover.

**Not ported yet:** TF2's own particle effects (the real heal beam, teleporter glow and charge
effects). L4D2 can't load TF2's particle files as they are, so the heal beam is a plain beam
and muzzle flashes / rocket trails use L4D2's weapon particles.

## Medic

**Commands:** `!heal` toggles Medigun mode. While it is out, click a nearby Survivor to lock
on and heal them continuously (24 HP/s by default) while they remain in range and visible.
Click the same Survivor or empty space to stop healing; click another Survivor to switch.
Healing builds ÜberCharge. At 100%, use `!uber` or reload. A full charge lasts
8 seconds and protects the Medic and the selected patient when it is activated. The default
charge time is 40 seconds of connected healing.

Secondary fire stays the normal shove. Healing respects temporary (pills/adrenaline) health
the same way the Dispenser does.

Medigun mode blocks the currently equipped gun from firing or reloading and draws a simple blue beam while
healing. This first pass does not include a TF2 first-person Medigun model or overhealing.
The healing rate, range, charge time and duration are configurable with `tf2c_medic_*`
ConVars. No additional player VPK assets are needed for this version.

## Heavy

**Temporary commands:** `!mini` equips the stock M60 stand-in, `!sand` starts a Sandvich eat,
and `!fist` equips a fireaxe melee stand-in. Each command calls a separate ability function so
the future `tf2c_loadout.smx` can trigger the mechanics through the real items.

**Minigun:** spins up in 0.75 s, then fires four 9-damage bullets every 0.1 s with 0.08 base
spread. It starts with 200 ammo and consumes one unit per volley. TF2's initial damage
penalty ramps from 0.5 to 1.0 during the first second, while spread tightens from 1.5x to 1x.
Movement while spun up is 0.48x (TF2's 110/230 speed ratio). The M60 is only a temporary
model stand-in; the plugin simulates the TF2 bullets instead of using the M60's firing damage.
Ammo piles refill the M60 (automatically on pickup, or with USE while looking at a nearby pile).

**Sandvich:** four bites, 0.75 s apart, each heal 50 permanent L4D2 HP (TF2's 75 HP per bite,
scaled by the core's 1.5 HP ratio). Cooldown is 30 s. Eating locks movement and attacks;
incapacitation, ledge hangs or Special Infected pins cancel it.

**Fists:** the temporary fireaxe stand-in deals 65 damage no more than once every 0.8 s.
The minigun and fireaxe visuals are temporary; class weapon ownership will move to the
loadout plugin. Defaults are configurable with `tf2c_heavy_*` ConVars.

## TF2 assets (`tf2c_assets.vpk`)

L4D2 loads TF2's models without recompiling them (it ships models in the same format), so
the addon is built straight from a local TF2 install:

```
python tools/build_assets.py "<Steam>/steamapps/common/Team Fortress 2/tf" assets/tf2c_assets assets/tf2c_sounds
python tools/make_screen_model.py "<Steam>/steamapps/common/Left 4 Dead 2" assets/tf2c_assets
python tools/pack_vpk.py assets/tf2c_assets build/tf2c_assets.vpk
```

`build_assets.py` copies the building models, their materials and textures, and the sentry,
dispenser, teleporter and wrench sounds. It strips TF2-only material settings (Spy cloak and
team-glow proxies) that L4D2 doesn't have.

`make_screen_model.py` builds `models/tf2c/dispenser_screen.mdl` with L4D2's `studiomdl`: TF2's
dispenser meter art on both screens (positions from `dispenser_light`'s `controlpanel0/1`
attachments) with the needle on a `metal` pose parameter. TF2 draws this with a VGUI panel
that L4D2 doesn't have.

`pack_vpk.py` uses L4D2's own `vpk.exe` (copying the folder to a short temp path first,
because `vpk.exe` fails silently on long paths) and only falls back to its built-in writer
if that tool is missing.

**For players:** `python tools/make_player_zip.py` builds `build/tf2c_for_players.zip`
with the VPK, the sounds and an installer. They extract it and double-click
`Install TF2 Classes.bat` (`tools/player_installer`). It finds L4D2 through Steam's
library list, waits for the game to close, copies the files and ticks the add-on in
`addonlist.txt`.

**Everyone needs the VPK:** the server and every player, in `left4dead2\addons\`, put there
**before** starting the game (L4D2 only loads add-ons at startup). Players without it see
ERROR models and hear nothing from the buildings.

**Sounds are separate loose files**, not in the VPK. L4D2 only plays a sound file that's
in its audio cache, and that cache is built from loose files only, never from add-ons.
`build_assets.py` writes them to `assets/tf2c_sounds/sound/tf2c/`; copy that `sound`
folder into `left4dead2\` on the server. The plugin adds them to the server's download
list, so players get them when they join. A player can also copy them in by hand, then
run `snd_rebuildaudiocache` in the console once.

## Test server setup (Windows)

The server is installed with SteamCMD into its own folder (`C:\L4D2` here), not through
the Steam app, and started with the scripts in `tools\server\`.

1. **Install the L4D2 dedicated server** with [SteamCMD](https://developer.valvesoftware.com/wiki/SteamCMD)
   (unzip it to `C:\steamcmd`). About 9.4 GB:
   ```powershell
   & "C:\steamcmd\steamcmd.exe" +force_install_dir C:\L4D2 +login anonymous +app_update 222860 validate +quit
   ```
2. **Install Metamod:Source and SourceMod** (latest stable for both) into
   `C:\L4D2\left4dead2\`, from metamodsource.net and sourcemod.net.
3. **Install the plugins and add-on.** `.\build -Install` builds the plugins and copies them
   into `C:\L4D2\left4dead2\addons\sourcemod\plugins\`. Copy `build\tf2c_assets.vpk` into
   `C:\L4D2\left4dead2\addons\` and the `sound` folder from `assets\tf2c_sounds\` into
   `C:\L4D2\left4dead2\`.
4. **Copy the scripts** from `tools\server\` into `C:\L4D2\`:
   - `start-server.bat [map] [mode]` starts it (default `c5m2_park survival`).
   - `update-server.bat` updates it through SteamCMD (server closed first).
5. **Start it** with `start-server.bat`, then join from L4D2's console with
   `connect <this PC's LAN IP>:27016` (the script prints the exact command). Type `!class` in chat.

**Why the start script is more than one line:**
- **Steam:** L4D2's server ships a very old `steam_api.dll` that looks in the registry for a
  running Steam app and plugs into it. That makes Steam show you "playing Left 4 Dead 2",
  stops you launching the game on the same PC, and has the server borrow your login.
  `start-server.ps1` hides that one registry value (`HKCU\Software\Valve\Steam\ActiveProcess\SteamClientDll`)
  for the second or so it takes the server to load its own `bin\steamclient.dll`, then puts it
  back, and says in green or red whether it worked.
- **`-ip 0.0.0.0`:** without it srcds binds the first network adapter, which on a PC with
  Hyper-V is `vEthernet (Default Switch)`, and traffic from the router never reaches it.
- **Port 27016:** a running L4D2 client takes 27015 for itself.

## Playing with friends over the internet

1. **Forward port 27016** (UDP, plus TCP) on the router to the server PC's LAN address, and
   reserve that address for the PC in the router's DHCP settings so it doesn't change.
2. Start the server with `start-server.bat`.
3. Friends run `connect <your public IP>:27016` in the console. From the server PC itself, use
   the LAN address instead: most routers can't loop back to your own public IP.

## Test checklist

- [ ] Each class shows the right HP when spawned and on map change
- [ ] Switching class mid-game keeps the same health *percentage* (no free heals)
- [ ] Switching class while incapped applies after you're revived
- [ ] Going idle and taking back control from a bot keeps your class
- [ ] Scout double jump works and is blocked while pinned, incapped or on a ladder
- [ ] Heavy and Scout speeds feel right, and adrenaline still works

Engineer:
- [ ] Each building spawns in front of you, sits on the ground, and faces the right way
- [ ] Tracers and muzzle flashes leave the real barrels: one at level 1, alternating left/right at 2-3
- [ ] The guns visibly fire (recoil / spin) while shooting, and level 2-3 click when empty
- [ ] Level 3 rockets fly out of the pod with a smoke trail and explode where they land
- [ ] The rocket pod recoils with each rocket while the guns keep firing (or clicking empty)
- [ ] Sentry kills commons and Specials, ignores the Witch, and never hurts survivors
- [ ] Melee hits on your own building register as wrench hits (if not, USE still works)
- [ ] Upgrading to level 3 works, and level 3 rockets fire
- [ ] Dispenser heals and refills ammo; Engineers near it gain metal
- [ ] Teleporter moves you to the exit and waits while someone is standing on it
- [ ] The horde wears buildings down; a Tank can smash them
- [ ] Changing class or disconnecting removes your buildings
- [ ] The hint-text HUD isn't too noisy

TF2 models:
- [ ] Buildings show in BLU colors with no purple/black missing textures
- [ ] Build animations play and finish right as each building is ready
- [ ] Level 1 dispenser looks finished (no ammo belt sticking out)
- [ ] Upgrades play the upgrade animation, then show the level 2/3 model
- [ ] The sentry turns left/right and up/down toward targets (not backwards or upside-down)
- [ ] Dispenser screens show the blue meter, and the needle rises as metal builds up
- [ ] Blue beams go from the dispenser to players it's healing
- [ ] Teleporter arms spin up, blur at full speed, and the entrance arrow points at the exit
- [ ] Teleporting lands you on top of the exit pad, not inside it
- [ ] TF2 sounds play: shooting, scan pings, wrench clanks, dispenser hum/heal, teleporter spin

Medic:
- [ ] `!heal` toggles Medigun mode only for a living Medic
- [ ] Clicking a nearby Survivor locks healing on them while they stay in range and visible
- [ ] Clicking the same Survivor or empty space stops healing; clicking another switches target
- [ ] Charge reaches 100% after the configured time and stops increasing while full
- [ ] `!uber` and reload both activate a full charge; shove still works in Medigun mode
- [ ] ÜberCharge protects the Medic and the aimed-at patient for its configured duration
- [ ] Death, disconnect, class change and disabling the plugin clean up Medic state
- [ ] Healing and the beam still work after a map change

Heavy:
- [ ] `!mini`, `!sand` and `!fist` work only for a living Heavy
- [ ] `!mini` replaces the existing primary without dropping it, and starts with 200 ammo
- [ ] Minigun spins up in 0.75 s; fires four 9-damage, 0.08-spread bullets every 0.1 s
- [ ] Initial minigun damage/spread penalties ramp correctly over one second
- [ ] Spun-up minigun movement is 0.48x and restores on switching weapon, death and incap
- [ ] Each four-bullet volley consumes one ammo; ammo reaches zero and ammo piles refill it
- [ ] Picking up ammo or using a nearby ammo pile refills the minigun
- [ ] Sandvich heals 50 permanent HP on each of four bites, then observes its 30 s cooldown
- [ ] Eating cancels on incap, ledge hang, Special Infected pin, death or class change
- [ ] `!fist` spawns the fireaxe script on two campaigns and hits for 65 every 0.8 s
- [ ] Map changes restart the think timer and clear timed state without leaving a slowdown
- [ ] Disabling/unloading the plugin restores player state

## Roadmap

**Phase 2: abilities.** Add [Left4DHooks](https://forums.alliedmods.net/showthread.php?t=321696)
as a dependency (better speed control, weapon hooks, director access).

| Class | First ability to build |
|---|---|
| Scout | Double jump ✅ |
| Soldier | Rocket launcher (grenade launcher retune) + rocket jumping |
| Pyro | Flamethrower (short-range fire cone), airblast to shove Specials |
| Demoman | Sticky bombs, detonated with right-click |
| Heavy | TF2-like minigun mechanics, Sandvich bites and fists ✅ (prototype; needs in-game testing) |
| Engineer | Sentry, Dispenser, Teleporters ✅ |
| Medic | Healing beam on a teammate, ÜberCharge = brief invulnerability ✅ (prototype; needs in-game testing) |
| Sniper | Charged headshots, Jarate to stun |
| Spy | Cloak so the horde ignores you, backstab for instant kills on Specials |

**Phase 3: looks.** Port the TF2 models, first-person arms and voice lines,
then set each player's model from their class.

Coach-to-Heavy needs a Heavy model retargeted to L4D2's survivor skeleton. The raw TF2
Heavy model has a different skeleton and animation set, so swapping its model path directly
would likely break Coach's animations.

