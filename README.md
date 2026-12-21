# Updates

An Omarchy bar plugin that checks **Arch**, **Omarchy** and **AUR** updates, plus
updates for your git-installed **shell plugins**, from a single flyout.

## Install

```bash
omarchy plugin add https://github.com/DeV-433/Updates
```

When asked, choose to enable it and pick where it goes on the bar (it defaults
to `right`).

## Usage

1. Click the layers icon on the bar to open the flyout, or right-click it to
   check without opening and get the result as a notification
   ("N updates available"). Its three layers are Arch (bottom), Omarchy (middle)
   and AUR (top), and each turns solid when that source has updates. A dot in
   the corner means plugin updates are waiting (it pulses while they install).
   While checking, the layers still being checked pulse from the bottom up.
   Hover for a per-source count.
2. Press **Check** (or `R`). Arch, Omarchy, AUR and your plugins are checked together,
   and each source ticks off as it finishes.
3. Pending updates are listed by package name, repo and `old → new` version,
   with the changed part of the new version highlighted. A colored bar shows
   the split between repos, and the breakdown beside the count filters the
   list by repo (or press `1` Omarchy, `2` Arch, `3` AUR, `0` all).
4. Click **Install N system updates** to launch the Omarchy update in a floating
   terminal.
5. Below that, the **Plugins** section lists every plugin installed with
   `omarchy plugin add` that is behind its upstream, with `old → new` version
   (or commit) and how many commits it is behind (`+N`).
   Open a row to review its Git diff. Click a file heading to collapse or expand it.
   **Approve & install** applies the displayed revision.
6. **Review N plugin updates** walks through each diff. Approve or skip each
   plugin, then choose **Install approved**. Cancel, Escape or closing the flyout
   discards pending approvals. The shell reloads once after successful updates.
   Every changed file must show a text diff. If Git reports only a summary
   for any file (including binary assets, permission-only changes or empty files),
   or if the patch exceeds 256 KiB, review and update that plugin manually.

Notes:

- Nothing is checked in the background; it only runs when you press **Check**,
  or when you open the flyout after pacman has installed something since the
  last check (so the list isn't stale after an update). For plugins this runs
  `git fetch` in each plugin folder. Once you've installed updates, the icon
  clears by itself: when pacman's log changes, the pending list is compared
  with the installed packages (local only, no network).
- Each package query accepts up to 1 MiB of output and 64 KiB of diagnostics.
  An oversized response marks that source as failed and can be retried.
- Incoming plugin manifests are limited to 64 KiB before parsing or installation.
  This limit applies to the manifest, not the Git fetch.
- Plugin checks ignore changes limited to root previews, README and changelog
  files, Markdown under `docs/`, and images under `docs/` or `screenshots/`.
  These files arrive with the next plugin update. Code changes still appear
  even when the plugin version stays the same.
- Each plugin update is tied to the full Git commit ID from the check.
  If upstream or the installed commit changes after review, that plugin is skipped. Check again
  and select the new revision. Other plugins in the batch can still update.
- Updates skips plugins with local commits or tracked edits so you can update
  them by hand. The eye button beside **PLUGINS**
  shows these plugins.
- Results are cached in `~/.cache/omarchy-updatecheck/` (`system.tsv`,
  `plugins.tsv`), so they survive the shell reload a plugin update causes.
- Failed checks appear in the flyout, bar tooltip and right-click notification.
  A failed plugin fetch is listed separately from system check errors.
- AUR packages that `omarchy-update` skips (such as `gcc14`) aren't listed,
  since installing would never update them.
- When a kernel (including `linux-omarchy`) or kernel headers, systemd, glibc,
  Hyprland, CPU microcode or NVIDIA driver update is pending, the flyout says
  to reboot afterwards and marks those packages.

## Requirements

`checkupdates` (from `pacman-contrib`), `yay`, `git` and `jq`, all present on a standard
Omarchy install.

## Translations

The interface includes English, Hindi and Arabic. Run `node tests/catalog.cjs`
to check the translations and animation settings, and `bash tests/widget.sh`
on Omarchy to exercise the widget in an isolated preview. Run
`bash tests/language.sh` to verify live language switching and RTL mirroring.

English strings live in `i18n/en.json`. Add a sibling catalog named for an
Omarchy language code. Keep the same keys and numbered placeholders. Missing
entries fall back to English.

## License

MIT
