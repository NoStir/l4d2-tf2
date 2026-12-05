# Working on TF2 Classes for L4D2

**Using an AI coding agent?** Point it at [AGENTS.md](AGENTS.md) (Claude Code loads it
automatically through `CLAUDE.md`). It covers the same workflow as this page, plus a checklist
of plugin bugs we've already hit.

## How the code is split

Each class is its own SourceMod plugin, so two people can work on different classes
without touching the same files.

| File | What it is | Who changes it |
|---|---|---|
| `addons/sourcemod/scripting/tf2classes.sp` | Core: `!class` menu, health, speed, Scout double jump | Talk to each other first: every class depends on it |
| `addons/sourcemod/scripting/include/tf2classes.inc` | Core API: `TF2C_GetClientClass()`, `TF2C_OnClassChanged` | Same as the core |
| `addons/sourcemod/scripting/tf2c_<class>.sp` | One class's abilities (`tf2c_engineer.sp` so far) | Whoever is on that class |
| `templates/tf2c_class_template.sp` | Starting point for a new class plugin | |
| `tools/` | Asset pipeline, build, server and installer scripts | |

**Starting a class:** copy `templates/tf2c_class_template.sp` to
`addons/sourcemod/scripting/tf2c_<class>.sp`, set `MY_CLASS` and the names, and build it.
`tf2c_engineer.sp` is the full example.

**Conventions:**
- ConVars are named `tf2c_<class>_<setting>`, commands `sm_<name>`.
- A class plugin cleans up after itself when the player changes class
  (`TF2C_OnClassChanged`) or leaves (`OnClientDisconnect`).
- Base behavior on TF2's own code where it exists (Valve's `source-sdk-2013`,
  `src/game/shared/tf/` and `src/game/server/tf/`), and say in a comment which function
  it follows. That's how the Engineer was done.
- If a class needs something new from the core, add it to `tf2classes.inc` and the core
  in its own pull request, so the other person sees it.

## Setup

**New to git and GitHub? Follow [GETTING_STARTED.md](GETTING_STARTED.md) instead; it covers
all of this step by step.**

You need Windows, L4D2 and TF2 (both installed through Steam), Python 3 and git.

1. **Compiler:** run `.\setup` (it downloads it for you), or download the Windows **SourceMod 1.12** zip from
   https://www.sourcemod.net/downloads.php and extract it into `tools\sourcemod\`
   (git ignores that folder), so `tools\sourcemod\addons\sourcemod\scripting\spcomp.exe` exists.
2. **Build the plugins:**
   ```powershell
   .\build                 # all of them, into build\
   .\build tf2c_soldier    # just one
   ```
3. **Build the TF2 assets** (models, sounds): the three commands under "TF2 assets" in
   `README.md`. They read your own TF2 install.

## Never commit TF2's files

The models, materials, textures and sounds belong to Valve, and the repo only holds our
code. Everyone builds the assets from their own TF2 install with `tools/build_assets.py`.
`.gitignore` already leaves out `assets/` and `build/`, which is where they end up.
Don't force-add them. If a feature needs a new TF2 file, add it to the lists in
`build_assets.py` instead.

## Git workflow

- `main` is what runs on the server. Don't commit to it directly.
- One branch per piece of work, named after the class: `soldier/rocket-launcher`,
  `medic/heal-beam`, `core/class-menu`.
- When it works in-game, open a pull request into `main`; the other person has a look and
  merges it.
- Pull `main` often (`git pull`), and before starting a new branch.

```powershell
git switch main
git pull
git switch -c soldier/rocket-launcher
# ...work, build, test...
git add -A
git commit -m "Soldier: rocket launcher fires TF2 rockets"
git push -u origin soldier/rocket-launcher
# then open the pull request on GitHub
```

## Testing

Test on the dedicated server with `.\tools\build_plugins.ps1 -Install` (copies the `.smx`
files to the server's plugins folder; `-ServerDir` if it isn't `C:\L4D2`). A running
server picks them up on map change, or straight away with `sm plugins reload <name>` in
its console. Tick off what you tested in the checklist in `README.md`, and add lines for
your class.
