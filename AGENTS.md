# Instructions for AI coding agents

Read this before changing anything. It applies to every agent (Claude Code, Codex, Cursor,
Copilot, Gemini, ...). Humans: the same rules are explained in [CONTRIBUTING.md](CONTRIBUTING.md).

## The project

TF2's nine classes as Survivors in Left 4 Dead 2, as SourceMod 1.12 plugins on a dedicated
server, plus an add-on (`tf2c_assets.vpk`) built from the player's own TF2 install.

- `addons/sourcemod/scripting/tf2classes.sp`: core (class menu, health, speed). API in
  `include/tf2classes.inc`: `TF2C_GetClientClass()`, `TF2C_OnClassChanged`.
- `addons/sourcemod/scripting/tf2c_<class>.sp`: one plugin per class.
- `tools/`: asset pipeline (Python), build, server and installer scripts.

## Who does what

Two contributors. One works on class mechanics in the class plugins. The other does all
model and asset work: TF2 first-person weapons, weapon scripts, `tools/` asset builders,
and the loadout plugin that gives each class its weapons. If your task touches the other
side, stop and say so in your PR or to your user instead of doing it.

Class mechanics may use chat commands (`!mini`, `!sand`) as temporary triggers. Put each
mechanic in its own function that the command calls, so the real weapon or item can
trigger it later.

## Git

- Never commit to `main`, never force-push it, never merge your own pull request.
- Before starting: `git switch main`, `git pull`, then a new branch named
  `<class>/<feature>` (`heavy/minigun`, `core/class-menu`).
- Open a pull request into `main` and say what was and wasn't tested in-game.
- If `main` moved while your PR is open, merge or rebase it in, and keep other people's
  fixes (read their commits before resolving conflicts).

## Never commit TF2's or L4D2's files

Models, materials, textures, sounds and scripts belong to Valve. `assets/` and `build/` are
git-ignored; don't force-add them. A feature that needs a new TF2 file adds it to the lists
in the asset tools instead.

## SourceMod plugin rules

These come from real bugs in this repo. Check every one before opening a PR.

1. **Map changes.** Timers with `TIMER_FLAG_NO_MAPCHANGE` are created in `OnMapStart`,
   never in `OnPluginStart` (they die on the first map change otherwise). Don't keep their
   handles to `delete` in `OnPluginEnd`; SourceMod frees them. `PrecacheModel`,
   `PrecacheSound` and `AddFileToDownloadsTable` also go in `OnMapStart`. Anything compared
   against `GetGameTime()` is reset in `OnMapStart`, because game time restarts each map.
2. **Every timed state ends cleanly** (slowdowns, channels, cooldowns, effects, beams) on:
   death, incap (`m_isIncapacitated`), ledge hang (`m_isHangingFromLedge`), Special
   Infected pin (`m_pounceAttacker`, `m_tongueOwner`, `m_jockeyAttacker`,
   `m_pummelAttacker`, `m_carryAttacker`), class change (`TF2C_OnClassChanged`),
   disconnect, map change, the plugin's ConVar turned off, and plugin unload. Restore
   anything you changed on the player.
3. **Movement speed.** The core sets class speed with `m_flLaggedMovementValue`, which also
   scales gravity and jumping. Only change it briefly, and always restore it. To stop a
   player moving, zero `vel[]` in `OnPlayerRunCmd` instead.
4. **Don't take L4D2 controls away.** Right-click is the shove (`IN_ATTACK2`), the survivor's
   main defence. Use reload, a command or a bindable key for abilities instead.
5. **Temp health.** Healing caps at max health minus temp health (`m_healthBuffer` decayed by
   `pain_pills_decay_rate`); see `GetTempHealth` in `tf2c_engineer.sp`.
6. **Weapons.** A bare `weapon_melee` needs a melee script name (`melee_script_name`), and
   only spawns if the map's campaign allows it: check the result. Class plugins don't give,
   remove or reskin weapons long-term; that's the loadout plugin's job.
7. **TF2's numbers.** Base values and behaviour on TF2's own data and code (Valve's
   `source-sdk-2013`, `src/game/shared/tf/` and `src/game/server/tf/`) and name the file or
   function in a comment. TF2 health is scaled to L4D2 by dividing by 1.5, like the core.
   If a number has to differ, say why.
8. **Conventions.** ConVars `tf2c_<class>_<setting>`, commands `sm_<name>`, and an
   `tf2c_<class>_enabled` ConVar that switches the class off cleanly.

## Before opening a PR

1. `.\build` (or `.\tools\build_plugins.ps1 <name>`) with zero errors **and zero warnings**.
2. Re-read your diff against the plugin rules above.
3. Update `README.md`: the plugin table, the class section and its test checklist.
4. If you could test in-game, tick the checklist lines; otherwise say it's untested.
