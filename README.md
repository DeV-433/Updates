# Updates

Check for system, plugin, and theme updates from the Omarchy bar. Launch the
system updater, review plugin changes line by line, or update a theme directly
from the flyout.

<p align="center">
  <img src="preview.png" width="100%" alt="Updates flyout with a reboot reminder, four system packages, the Clock plugin, and the harbor and issue-zero themes. Plugin review and theme update buttons sit side by side.">
</p>

[Watch the animated preview](preview.gif) · [Omarchy Plugin Marketplace](https://omarchyplugins.com/plugin.html?id=io.github.devanshu.updatecheck)

## Install

```bash
omarchy plugin add https://github.com/DeV-433/Updates
```

Enable **Updates** when prompted and choose a position on the bar. The default
is the right side.

## Check for updates

Updates checks system packages, plugins, and themes once per boot, as soon as
the bar is running and NetworkManager reports full internet access. The check
runs silently and updates the bar icon. Reconnecting or reloading the shell
won’t trigger another boot check. Nothing is installed automatically.

To turn off the boot check, run
`omarchy bar set io.github.devanshu.updatecheck checkOnBoot false --json`.
Use `true` to turn it back on.

Click the layers icon, then select **Check** or press `R`. System, plugin, and
theme checks run in parallel. You can browse packages as soon as the system
check finishes, even while plugins and themes are still being checked.

Right-click the bar icon to check in the background. You’ll get one notification
when all three checks finish. Hover over the icon for package counts and
plugin or theme availability.

The three layers represent Arch (bottom), Omarchy (middle), and AUR (top).
Each layer pulses during its check and turns solid when updates are available.
A dot marks pending plugin or theme updates and pulses during installation.

### System packages

Select a source in the breakdown or use the keyboard to filter the list.

| Key | Show |
| --- | --- |
| `1` | Omarchy |
| `2` | Arch |
| `3` | AUR |
| `0` | All packages |

Filters only change what you see. The install button always runs the full
`omarchy-update` command in a floating terminal. A restart icon marks packages
that need a reboot after installation.

### Reading the plugin and theme list

**Plugins** is on the left and **Themes** is on the right. When only one
source has updates, a download icon marks that side and a tick marks the
other. When both are up to date or both have updates, the space between
the headings stays clear.

The name colors follow your Omarchy palette. In the preview, plugin names are
cyan and theme names are lavender. The eye on a row opens a plugin review.
The download icon on a row installs a theme. Hover over either action to see
the incoming commit count.

The eye beside the **Plugins** heading reveals plugins and themes with tracked
edits or diverging commits. Update these manually.

### Shell plugins

Select the eye icon on a plugin row to review its Git diff. Click a file
heading to collapse or expand it. **Approve & install** applies the displayed
revision. Plugins run with your user permissions, so only approve code you trust.

To review a batch, choose **Review plugin updates**. Approve or skip each
one, then select **Install approved**. Cancel, press `Esc`, or close the flyout
to discard pending approvals. The shell reloads once after successful updates.

- If the installed or upstream commit changes after review, check again and
  review the new revision. Other approved plugins can still update.
- Every changed file must show a text diff. If Git reports only a summary
  for any file, including a binary asset, permission change, or empty file,
  or if the patch exceeds 256 KiB, review and update that plugin manually.

### Themes

Click the download icon beside a theme to install the displayed revision
immediately. **Update themes** installs all eligible theme updates. Theme
installs skip the plugin review step. Re-select an updated theme to apply
its changes to the desktop.

Updates follows the configured upstream branch of each Git clone in
`~/.config/omarchy/themes/`. It skips symlinks and linked worktrees. Stock
themes come with Omarchy. Only clean checkouts can fast-forward. If the local
or upstream revision has changed, run **Check** again.

## How checks work

- There’s no scheduled polling. Opening the flyout also triggers a check if
  pacman’s log has changed since the last check. A check runs
  `git fetch` in each Git-managed plugin and theme directory.
- When pacman’s log changes, Updates compares pending packages with the local
  package database to clear installed updates without a network request.
- Each package query accepts up to 1 MiB of output and 64 KiB of diagnostics.
  An oversized response marks that source as failed and can be retried.
- Incoming plugin manifests are limited to 64 KiB before parsing or installation.
  This limit applies to the manifest, not the Git fetch.
- Plugin checks ignore changes limited to root previews, README and changelog
  files, Markdown under `docs/`, and images under `docs/` or `screenshots/`.
  These files arrive with the next plugin update. Code changes still appear
  even when the plugin version stays the same.
- Results are cached in `~/.cache/omarchy-updatecheck/` (`system.tsv`,
  `plugins.tsv`), so they survive the shell reload a plugin update causes.
- Failed checks appear in the flyout, bar tooltip and right-click notification.
  A failed plugin or theme fetch is listed separately from system check errors.
- AUR packages that `omarchy-update` skips (such as `gcc14`) aren't listed,
  since installing would never update them.
- When a kernel (including `linux-omarchy`) or kernel headers, systemd, glibc,
  Hyprland, CPU microcode or NVIDIA driver update is pending, the flyout says
  to reboot afterwards and marks those packages.

## Requirements

`checkupdates` (from `pacman-contrib`), `yay`, `git` and `jq`, all present on a standard
Omarchy install.

## Translations and tests

The interface includes English, Hindi and Arabic. Run `bash tests/backend.sh`
for offline regression tests, `node tests/catalog.cjs`
to check the translations and animation settings, and `bash tests/widget.sh`
on Omarchy to exercise the widget in an isolated preview. Run `bash tests/boot.sh`
to simulate going online and reloading the widget without network requests, and
`bash tests/language.sh` to verify live language switching and RTL mirroring.

English strings live in `i18n/en.json`. Add a sibling catalog named for an
Omarchy language code. Keep the same keys and numbered placeholders. Missing
entries fall back to English.

## License

[MIT](LICENSE)
