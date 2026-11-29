# Installing and updating Dyrutilities

Dyrutilities is for **WoW Forever** only. It is not on CurseForge, so you
install it by hand from this GitHub page. It takes about a minute.

## Install

1. Open the [latest release](https://github.com/ckeleher/WoW-Forever-Dyrutilities/releases/latest).
2. Under **Assets**, download **`Dyrutilities-<version>.zip`**.

   Don't use "Source code (zip)", or the green **Code** button on the front
   page. Those contain the whole project, in a folder the game won't load.
3. Find your AddOns folder, inside your World of Warcraft installation:

   ```
   World of Warcraft\_forever_\Interface\AddOns
   ```

   On Windows this is usually under `C:\Program Files (x86)\`. If you can't
   find it: in the Battle.net app, select WoW Forever, open the gear menu next
   to **Play**, and choose **Show in Explorer**. If `Interface` or `AddOns`
   doesn't exist yet, create it.
4. Extract the zip into `AddOns`. You should end up with exactly this:

   ```
   AddOns\
     Dyrutilities\
       Dyrutilities.toc
       Core\
       Modules\
       UI\
       LICENSE
   ```

   On Windows, **Extract All** suggests a folder named after the zip. Change
   the destination to the `AddOns` folder itself, or you will get one folder
   too many.
5. Start the game. If it was already running, quit it completely and start it
   again.
6. Type `/dyru` in chat. **Every feature starts off**: tick the ones you want.

## Update

1. Quit the game.
2. Download the newest zip, as above.
3. **Delete** the old `AddOns\Dyrutilities` folder. Extracting over the top can
   leave behind files that a newer version removed.
4. Extract the new zip into `AddOns`.

Your settings are kept. The game stores them in its `WTF` folder, not in the
addon's folder.

Your installed version is shown in the title of the `/dyru` window. To be told
about new versions, click **Watch** at the top of the
[GitHub page](https://github.com/ckeleher/WoW-Forever-Dyrutilities), choose
**Custom**, and tick **Releases** (needs a GitHub account).

## Uninstall

Delete the `AddOns\Dyrutilities` folder.

## If it doesn't work

- **Not in the AddOns list, or `/dyru` does nothing.** Check that
  `Dyrutilities.toc` is directly inside `AddOns\Dyrutilities`. A folder named
  `Dyrutilities-0.1.0`, or `Dyrutilities` inside another `Dyrutilities`, won't
  load. Also check you used `_forever_`, not another version's folder.
- **Listed as "out of date".** The game has been patched since the release.
  Look for a newer release; until there is one, you can tick **Load out of date
  AddOns** on the AddOns screen, at your own risk.
- **Something else.** Type `/dyru errors`, then
  [open an issue](https://github.com/ckeleher/WoW-Forever-Dyrutilities/issues)
  with what it printed, your addon version, and what you were doing.
