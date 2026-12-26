# Updates

Check Arch, Omarchy, AUR, shell plugin, and theme updates from one Omarchy bar flyout.
Launch the system updater, review plugin diffs, or update Git-managed themes.

<p align="center">
  <img src="preview.png" width="100%" alt="Updates flyout showing four pending system updates and one Clock plugin update ready for review.">
</p>

[Watch the animated preview](preview.gif) · [Omarchy Plugin Marketplace](https://omarchyplugins.com/plugin.html?id=io.github.devanshu.updatecheck)

## Install

```bash
omarchy plugin add https://github.com/DeV-433/Updates
```

When asked, choose to enable it and pick where it goes on the bar (it defaults
to `right`).

## Check for updates

Click the layers icon and press **Check** or `R`. Right-click the icon to check
without opening the flyout and get a notification when the check finishes.

The three layers represent Arch (bottom), Omarchy (middle), and AUR (top).
Each layer pulses during its check and turns solid if updates are available.
A dot marks pending plugin or theme updates and pulses during installation. Hover over
the icon for package counts and plugin or theme availability.

### System packages

Use the source breakdown or press `1` for Omarchy, `2` for Arch, `3` for AUR,
or `0` for all packages. Filters only change the list. **Install N system
updates** runs the full `omarchy-update` command in a floating terminal.

### Shell plugins

Select the eye icon on a plugin row to review its Git diff. Click a file
heading to collapse or expand it. **Approve & install** applies the displayed
revision. Plugins run with your user permissions, so only approve code you trust.

For multiple plugins, choose **Review plugin updates**. Approve or skip each
one, then select **Install approved**. Cancel, press `Esc`, or close the flyout
to discard pending approvals. The shell reloads once after successful updates.

- If the installed or upstream commit changes after review, check again and
  review the new revision. Other approved plugins can still update.
- Every changed file must show a text diff. If Git reports only a summary
  for any file, including a binary asset, permission change, or empty file,
  or if the patch exceeds 256 KiB, review and update that plugin manually.
- The eye icon beside **PLUGINS** reveals plugins with tracked edits or
  diverging local commits. Update those by hand.

### Themes

Plugins and Themes share a centered tick when both are current (green) or
both have updates (cyan). When only one has updates, a download icon marks
that side and a tick marks the other.

Click the download icon on a **Theme** row to
install that revision, or choose **Update themes** to install all eligible
theme updates. These actions install directly, without the plugin diff review.
Re-select an updated theme to apply its changes to the desktop.

Updates checks user-installed Git clones in `~/.config/omarchy/themes/` on
their configured upstream branches. It skips symlinked themes and linked
worktrees. Stock themes come with Omarchy. The eye icon reveals themes with
tracked edits or diverging commits. Updates only fast-forwards clean checkouts.
If either commit changed since the check, run **Check** again.

## How checks work

- System, plugin and theme checks run in parallel. Each section shows its
  result as soon as it finishes. The right-click notification summarizes
  all three when the last check finishes.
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
on Omarchy to exercise the widget in an isolated preview. Run
`bash tests/language.sh` to verify live language switching and RTL mirroring.

English strings live in `i18n/en.json`. Add a sibling catalog named for an
Omarchy language code. Keep the same keys and numbered placeholders. Missing
entries fall back to English.

## License

[MIT](LICENSE)
