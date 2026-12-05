# Getting started (new to all of this? start here)

This walks you through everything once, from no GitHub account to building your first
plugin. It takes about 30 minutes, most of it waiting for downloads. You only do it once.

**Words you'll see:**
- **Repo (repository):** the project folder, kept on GitHub so you both have the same copy.
- **Clone:** download the repo to your PC the first time.
- **Commit:** save a snapshot of your changes, with a short note saying what you did.
- **Push:** upload your commits to GitHub. **Pull:** download the other person's.
- **Branch:** your own copy of the code to work in, so you don't break `main`, the
  version the server runs.
- **Pull request (PR):** asking for your branch to be merged into `main`.

## 1. GitHub account

1. Sign up at https://github.com/signup (free).
2. Send your **username** to whoever runs the project, so they can invite you.
3. You'll get an invite by email (and on https://github.com/notifications). Click
   **Accept**. Until you accept, you can't see the repo.

## 2. Install the tools

Open **PowerShell** (press Start, type `powershell`, press Enter) and run these one at a
time. Each one asks for permission; click **Yes**.

```powershell
winget install --id Git.Git -e
winget install --id GitHub.GitHubDesktop -e
winget install --id Microsoft.VisualStudioCode -e
winget install --id Python.Python.3.12 -e
```

- **Git**: what keeps track of changes.
- **GitHub Desktop**: buttons for the git stuff, so you don't need to type git commands.
- **VS Code**: the editor you write the code in. Once it's open, click the Extensions
  icon on the left (four squares), search **SourcePawn** and install it. That gives
  you colors and autocomplete for plugin code.
- **Python**: only needed to build the TF2 models and sounds (step 6).

Close PowerShell when they're done; programs you just installed only show up in a new window.

## 3. Get the code

1. Open **GitHub Desktop** and sign in with your GitHub account
   (**File > Options > Accounts** if it doesn't ask).
2. **File > Clone repository**, pick **NoStir/l4d2-tf2** from the list, choose where to
   put it (the default, `Documents\GitHub\l4d2-tf2`, is fine), and click **Clone**.
3. Click **Open in Visual Studio Code** to open the project.

## 4. One-time setup: the compiler

In VS Code open the terminal (**Terminal > New Terminal**) and run:

```powershell
.\setup
```

(Or double-click `setup.cmd` in the project folder.)

It downloads SourceMod's compiler into `tools\sourcemod\` and builds every plugin. It's
done when it says **All set**. The built plugins (`.smx` files) are in `build\`.

## 5. Make your class

1. Copy `templates\tf2c_class_template.sp` into `addons\sourcemod\scripting\` and rename
   it after your class, e.g. `tf2c_soldier.sp`.
2. Open it and change `MY_CLASS` (e.g. `TF2C_CLASS_SOLDIER`) and the `<Class>` names.
3. Build just your plugin:
   ```powershell
   .\build tf2c_soldier
   ```
   Errors show the file and line number. `tf2c_engineer.sp` is a full working example to
   learn from.

Useful references:
- SourceMod's scripting docs: https://wiki.alliedmods.net/Introduction_to_SourcePawn_1.7
- Every SourceMod function: https://sm.alliedmods.net/new-api/
- How TF2 itself does it (Valve's code): https://github.com/ValveSoftware/source-sdk-2013,
  under `src/game/shared/tf/` (weapons) and `src/game/server/tf/`.

## 6. The TF2 models and sounds (only if your class needs them)

These come from your own TF2 install (TF2 is free on Steam) and never go into the repo.
See "TF2 assets" in `README.md` for the three commands.

## 7. Saving and sharing your work (GitHub Desktop)

**Every time you start working:**
1. In GitHub Desktop, click **Fetch origin**, then **Pull origin** if it appears. That
   gets the other person's latest work.

**First time on a feature, make a branch:**
2. **Current branch > New branch**, name it like `soldier/rocket-launcher`, click
   **Create branch**.

**When something works:**
3. GitHub Desktop lists the files you changed. Type a short summary at the bottom left
   (e.g. `Soldier: rocket jumping`) and click **Commit to soldier/rocket-launcher**.
4. Click **Push origin** (or **Publish branch** the first time).

**When the feature is done and tested:**
5. Click **Create Pull Request**. It opens GitHub in your browser; click
   **Create pull request**. The other person looks it over and merges it into `main`.

Commit often: every commit is a save point you can go back to.

## 8. Testing in-game

Plugins run on the server, not in your game. Two ways to test:

- **Easiest:** push your branch and ask the person running the server to build it and put
  it on. Then join and try it.
- **Your own test server:** set up an L4D2 dedicated server on your PC (see "Test server
  setup" in `README.md`), then `.\build tf2c_soldier -Install -ServerDir <your server
  folder>` copies the plugin onto it.

Either way you also need the add-on installed in your game (the player zip and its
installer).

## When something goes wrong

- **"running scripts is disabled on this system":** use `.\build` and `.\setup` (the
  `.cmd` files in the project folder) instead of running the `.ps1` scripts directly.
- **`winget` isn't recognized:** install **App Installer** from the Microsoft Store, or
  download Git from https://git-scm.com/download/win and GitHub Desktop from
  https://desktop.github.com.
- **GitHub Desktop doesn't list the repo:** you haven't accepted the invite yet (step 1).
- **Pull says there's a conflict:** you both changed the same lines. Don't panic or delete
  anything; ask for help. Working in separate class files makes this rare.
