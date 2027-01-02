#!/bin/bash
# Run against local repositories and stub package commands only.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp" XDG_CACHE_HOME="$tmp/cache" XDG_STATE_HOME="$tmp/state" PATH="$tmp/bin:$PATH"
mkdir "$tmp/bin"

# Concurrent bars share one check, including after a logout or shell reload.
for i in {1..8}; do
  (if backend/claim-boot-check; then echo "$i" >>"$tmp/winners"; fi) &
done
wait
[[ $(wc -l <"$tmp/winners") == 1 ]]
marker="$XDG_STATE_HOME/omarchy-updatecheck/boot-id"
cmp "$marker" /proc/sys/kernel/random/boot_id
if backend/claim-boot-check; then exit 1; fi
echo previous-boot >"$marker"
backend/claim-boot-check
cmp "$marker" /proc/sys/kernel/random/boot_id

stub() {
  printf '#!/bin/bash\n%s\n' "$2" >"$tmp/bin/$1"
  chmod +x "$tmp/bin/$1"
}
stub checkupdates 'exit 2'
stub yay 'exit 1'
backend/check-updates >"$tmp/result"
if grep -q '^error' "$tmp/result"; then exit 1; fi
stub yay 'echo "error: offline" >&2; exit 1'
backend/check-updates >"$tmp/result"
grep -Fx $'error\taur\toffline' "$tmp/result"
grep -Fx $'error\taur\toffline' "$tmp/cache/omarchy-updatecheck/system.tsv"

# Classify a batch using the synced database, then its fallback. An empty
# repo list must still produce Arch rows. Preserve versions and cache order.
stub checkupdates 'printf "%s\n" "linux 1 -> 2" "demo 1:2-1 -> 1:3-1" "ignore this"'
stub yay 'exit 1'
stub pacman '
if [[ $* == *--dbpath* ]]; then
  [[ $MODE == synced ]] || exit 1
  echo demo
elif [[ $MODE == fallback ]]; then echo linux
fi'
for mode in synced fallback empty; do
  MODE=$mode backend/check-updates >"$tmp/result"
  first=arch second=arch
  [[ $mode == synced ]] && second=omarchy
  [[ $mode == fallback ]] && first=omarchy
  printf '%s\tlinux\t1\t2\n%s\tdemo\t1:2-1\t1:3-1\n' "$first" "$second" >"$tmp/rows"
  diff -u "$tmp/rows" <(tail -n +2 "$tmp/cache/omarchy-updatecheck/system.tsv")
  diff -u <(cat "$tmp/rows"; printf 'done\tarch\ndone\taur\n') "$tmp/result"
done
rm "$tmp/bin/pacman"
stub checkupdates 'exit 2'

repo=$tmp/upstream
plugin=$HOME/.config/omarchy/plugins/example
git init -q "$repo"
commit() {
  git -C "$repo" -c user.name=Test -c user.email=test@example.invalid commit -qam "$1"
}
echo '{"name":"Demo","version":"1"}' >"$repo/manifest.json"
echo original >"$repo/local"
git -C "$repo" add .
commit first
git clone -q "$repo" "$plugin"
echo '{"name":"Demo","version":"2"}' >"$repo/manifest.json"
commit second
backend/check-plugins >"$tmp/result"
target=$(git -C "$repo" rev-parse HEAD)
base() { git -C "$plugin" rev-parse HEAD; }
grep -Fx $'plugin\texample\tDemo\t1\t2\t1\tpending\t'"$target" "$tmp/result"

backend/review-plugin example "$target" | jq -e --arg head "$(base)" --arg tip "$target" \
  '.base == $head and .target == $tip and (.diff | contains("+{\"name\":\"Demo\",\"version\":\"2\"}"))'
if backend/review-plugin example "$target" "$target"; then exit 1; fi
if backend/review-plugin example HEAD; then exit 1; fi

# An edit to an unrelated file would normally allow a fast-forward.
echo edited >"$plugin/local"
if backend/review-plugin example "$target"; then exit 1; fi
export OMARCHY_LANGUAGE_FILE="$tmp/language"
stub omarchy-notification-send 'printf "%s\n" "$@" >"$HOME/notification"'
stub omarchy-shell 'touch "$HOME/reloaded"'
stub omarchy-plugin-validate 'exit 0'
if backend/update-plugins "example@$(git -C "$repo" rev-parse HEAD)@$(base)"; then exit 1; fi
diff -u <(printf '%s\n' --body-text "Couldn’t update example" "Plugin updates") "$tmp/notification"
grep -q $'\tblocked\t' "$tmp/cache/omarchy-updatecheck/plugins.tsv"
grep -Fx edited "$plugin/local"
git -C "$plugin" add local
backend/check-plugins >"$tmp/result"
grep -Fx $'plugin\texample\tDemo\t1\t2\t1\tblocked\t'"$target" "$tmp/result"

# Start from the current upstream in a clean checkout.
git -C "$plugin" restore --staged --worktree local
git -C "$plugin" merge -q --ff-only FETCH_HEAD
mkdir -p "$repo/docs" "$repo/screenshots" "$repo/assets"
touch "$repo/preview.gif" "$repo/README.md" "$repo/docs/setup.md" "$repo/screenshots/card.png"
git -C "$repo" add .
commit presentation
backend/check-plugins >"$tmp/result"
grep -q '^checked' "$tmp/result"
if grep -Eq '^(plugin|error)' "$tmp/result"; then exit 1; fi

# A mixed change with no version bump must still surface both commits.
echo example >"$repo/Panel.qml"
echo example >"$repo/README.md"
git -C "$repo" add .
commit runtime
backend/check-plugins >"$tmp/result"
grep -Fx "$(printf 'plugin\texample\tDemo\t%s\t%s\t2\tpending' \
  "$(git -C "$plugin" rev-parse --short HEAD)" "$(git -C "$repo" rev-parse --short HEAD)")"$'\t'"$(git -C "$repo" rev-parse HEAD)" "$tmp/result"

# Images outside the dedicated preview and documentation paths can be UI assets.
git -C "$plugin" merge -q --ff-only FETCH_HEAD
echo placeholder >"$repo/assets/icon.png"
git -C "$repo" add .
commit icon
backend/check-plugins >"$tmp/result"
grep -q $'\t1\tpending\t' "$tmp/result"

# Current Omarchy builds the ignore list before passing it to yay.
stub omarchy-update-aur-pkgs 'ignore_pkgs="gcc14,gcc14-libs${skipped_list:+,$skipped_list}"
yay -Sua --ignore "$ignore_pkgs"'
stub yay 'printf "%s\n" "gcc14 1 -> 2" "gcc14-libs 1 -> 2" "demo 1 -> 2" "warning: this is a diagnostic"'
backend/check-updates >"$tmp/result"
grep -Fx $'aur\tdemo\t1\t2' "$tmp/result"
[[ $(grep -c '^aur' "$tmp/result") == 1 ]]

# Never restore stale successes when both queries failed.
stub checkupdates 'exit 1'
stub yay 'echo offline >&2; exit 1'
if backend/check-updates >"$tmp/result"; then exit 1; fi
[[ $(grep -c '^error' "$tmp/cache/omarchy-updatecheck/system.tsv") == 2 ]]

# A linked manifest must never be materialized as a regular file for validation.
before=$(git -C "$plugin" rev-parse HEAD)
git -C "$repo" mv manifest.json real.json
ln -s real.json "$repo/manifest.json"
git -C "$repo" add .
commit linked
backend/check-plugins >"$tmp/result"
if backend/update-plugins "example@$(git -C "$repo" rev-parse HEAD)@$(base)"; then exit 1; fi
[[ $(git -C "$plugin" rev-parse HEAD) == "$before" ]]
grep -q $'\tfailed\t' "$tmp/cache/omarchy-updatecheck/plugins.tsv"

# A later valid update still succeeds after a fresh check.
git -C "$repo" rm -q manifest.json
git -C "$repo" mv real.json manifest.json
commit repaired
backend/check-plugins >"$tmp/result"
selected=$(git -C "$repo" rev-parse HEAD)
reviewed=$(backend/review-plugin example "$selected" | jq -er .base)
[[ $reviewed == "$(base)" ]]
for invalid in example "example@$selected" "example@$selected@bad" "example@${selected:0:12}" "example@${selected:0:39}xx"; do
  if backend/update-plugins "$invalid"; then exit 1; fi
done
# Same version, new commit between selection and install.
echo changed >>"$repo/Panel.qml"
commit moved
if backend/update-plugins "example@$selected@$reviewed"; then exit 1; fi
[[ $(git -C "$plugin" rev-parse HEAD) == "$before" && ! -e $tmp/reloaded ]]
grep -Fq $'\tfailed\t'"$selected" "$tmp/cache/omarchy-updatecheck/plugins.tsv"
# A queued action must not consume or mark the replacement row.
backend/check-plugins >"$tmp/result"
if backend/update-plugins "example@$selected@$reviewed"; then exit 1; fi
[[ $(git -C "$plugin" rev-parse HEAD) == "$before" && ! -e $tmp/reloaded ]]
grep -Fq $'\tpending\t'"$(git -C "$repo" rev-parse HEAD)" "$tmp/cache/omarchy-updatecheck/plugins.tsv"
# The target is still correct, but approval for a different base is invalid.
current=$(git -C "$repo" rev-parse HEAD)
if backend/update-plugins "example@$current@$selected"; then exit 1; fi
[[ $(base) == "$before" && ! -e $tmp/reloaded ]]
backend/update-plugins "example@$(git -C "$repo" rev-parse HEAD)@$(base)"
[[ $(git -C "$plugin" rev-parse HEAD) == "$(git -C "$repo" rev-parse HEAD)" ]]
[[ -e $tmp/reloaded ]]
if grep -q '^plugin' "$tmp/cache/omarchy-updatecheck/plugins.tsv"; then exit 1; fi

# A stale plugin cannot redirect or prevent another selected update.
other=${plugin%/*}/other
git clone -q "$repo" "$tmp/other-upstream"
git clone -q "$tmp/other-upstream" "$other"
echo more >>"$tmp/other-upstream/Panel.qml"
git -C "$tmp/other-upstream" -c user.name=Test -c user.email=test@example.invalid commit -qam other
other_target=$(git -C "$tmp/other-upstream" rev-parse HEAD)
before=$(git -C "$plugin" rev-parse HEAD)
echo next >>"$repo/Panel.qml"
commit next
backend/check-plugins >"$tmp/result"
selected=$(git -C "$repo" rev-parse HEAD)
reviewed=$(backend/review-plugin example "$selected" | jq -er .base)
[[ $reviewed == "$(base)" ]]
echo newer >>"$repo/Panel.qml"
commit newer
rm "$tmp/reloaded"
echo ar-EG >"$OMARCHY_LANGUAGE_FILE"
if backend/update-plugins "example@$selected@$reviewed" "other@$other_target@$(git -C "$other" rev-parse HEAD)"; then exit 1; fi
diff -u <(printf '%s\n' --body-text "تم تحديث other" "تعذر تحديث example" \
  "تغيّرت قائمة التحديثات. أعد البحث عن تحديثات example." "تحديثات الإضافات") "$tmp/notification"
[[ $(git -C "$plugin" rev-parse HEAD) == "$before" ]]
[[ $(git -C "$other" rev-parse HEAD) == "$other_target" && -e $tmp/reloaded ]]

# A normal text hunk must not hide an unreviewable change in another file.
up="$tmp/other-upstream"
other_base=$(git -C "$other" rev-parse HEAD)
commit_other() {
  git -C "$up" add .
  git -C "$up" -c user.name=Test -c user.email=test@example.invalid commit -qm "$1"
  git -C "$other" fetch -q origin HEAD
  tip=$(git -C "$other" rev-parse FETCH_HEAD)
}
deny_review() {
  if backend/review-plugin other "$tip" >"$tmp/patch"; then echo "Unexpected approval for $1"; exit 1; fi
  [[ ! -s $tmp/patch ]]
}
echo visible >>"$up/Panel.qml"
printf '#!/bin/sh\necho changed\n' >"$up/worker"
chmod +x "$up/worker"
commit_other script
backend/review-plugin other "$tip" | jq -e '.diff | contains("+echo changed")'
echo 'worker -diff' >"$other/.git/info/attributes"
git -C "$other" diff "$other_base" "$tip" | grep 'Binary files'
deny_review attributes
rm "$other/.git/info/attributes"
printf 'ELF\0opaque' >"$up/worker"
commit_other binary
deny_review executable
backend/check-plugins >"$tmp/result"
rm -f "$tmp/reloaded"
if backend/update-plugins "other@$tip@$other_base"; then exit 1; fi
[[ $(git -C "$other" rev-parse HEAD) == "$other_base" && ! -e $tmp/reloaded ]]
rm "$up/worker"
chmod +x "$up/local"
commit_other mode
deny_review mode
chmod -x "$up/local"
printf 'bad\377' >"$up/Panel.qml"
commit_other encoding
deny_review encoding
printf 'bad\0bytes' >"$up/Panel.qml"
echo 'Panel.qml diff' >"$other/.git/info/attributes"
commit_other forced
deny_review forced
rm "$other/.git/info/attributes"
echo restored >"$up/Panel.qml"

# Reject a truncated review without emitting any approvable output.
printf '%300000s' x >>"$tmp/other-upstream/Panel.qml"
git -C "$tmp/other-upstream" -c user.name=Test -c user.email=test@example.invalid commit -qam large
git -C "$other" fetch -q origin HEAD
if backend/review-plugin other "$(git -C "$other" rev-parse FETCH_HEAD)" >"$tmp/patch"; then exit 1; fi
[[ ! -s $tmp/patch ]]

# Oversized, valid JSON must never reach the validator, even on direct install.
before=$(git -C "$plugin" rev-parse HEAD)
printf '%65536s' ' ' >>"$repo/manifest.json"
commit oversized
backend/check-plugins >"$tmp/result"
grep -q $'^error\texample\t' "$tmp/result"
printf 'plugin\texample\tDemo\t1\t2\t1\tpending\t%s\n' "$(git -C "$repo" rev-parse HEAD)" >"$tmp/cache/omarchy-updatecheck/plugins.tsv"
if backend/update-plugins "example@$(git -C "$repo" rev-parse HEAD)@$(base)"; then exit 1; fi
[[ $(git -C "$plugin" rev-parse HEAD) == "$before" ]]

# A writer killed mid-update leaves a retryable failure. A live writer owns
# the run lock and must never be mistaken for a stale operation.
cache="$tmp/cache/omarchy-updatecheck"
printf 'checked\t1\nplugin\texample\tDemo\t1\t2\t1\tupdating\t%s\n' "$target" >"$cache/plugins.tsv"
exec 7>"$cache/run.lock"
flock 7
rc=0
backend/check-plugins --recover || rc=$?
[[ $rc == 3 ]]
grep -q $'\tupdating\t' "$cache/plugins.tsv"
exec 7>&-
# Recovery must never follow a stale predictable staging path.
echo untouched >"$tmp/sentinel"
ln -s "$tmp/sentinel" "$cache/plugins.tsv.new"
[[ $(backend/check-plugins --recover) == recovered ]]
[[ $(<"$tmp/sentinel") == untouched ]]
unlink "$cache/plugins.tsv.new"
mv "$cache/run.lock" "$cache/saved.lock"
ln -s "$tmp/sentinel" "$cache/run.lock"
if backend/check-plugins --recover; then exit 1; fi
[[ $(<"$tmp/sentinel") == untouched ]]
unlink "$cache/run.lock"
mv "$cache/saved.lock" "$cache/run.lock"
grep -q $'\tfailed\t' "$cache/plugins.tsv"
[[ -z $(backend/check-plugins --recover) ]]

# Reject partial results on either stream, then recover on the next check.
stub checkupdates 'head -c 1048577 /dev/zero | tr "\000" x'
stub yay 'head -c 65537 /dev/zero | tr "\000" x >&2'
if backend/check-updates >"$tmp/result"; then exit 1; fi
[[ $(grep -c 'Query exceeded the output limit' "$tmp/result") == 2 ]]
stub checkupdates 'exit 2'
stub yay 'exit 1'
backend/check-updates >"$tmp/result"
if grep -q '^error' "$cache/system.tsv"; then exit 1; fi

# Private checkupdates DB: must not use /tmp/checkup-db-$UID, must clear a
# stale db.lck and leftover download-* dir inside its own DB, and must respect
# an explicit CHECKUPDATES_DB override without touching its lock file.
private_db="$cache/checkup-db"
mkdir -p "$private_db/sync/download-stale"
touch "$private_db/db.lck"
shared_db="$tmp/shared-db"
mkdir -p "$shared_db"
touch "$shared_db/db.lck"
stub checkupdates 'printf "%s\n" "${CHECKUPDATES_DB:-<unset>}" >"$HOME/seen-db"; [[ ! -e "$CHECKUPDATES_DB/db.lck" && ! -d "$CHECKUPDATES_DB/sync/download-stale" ]]; exit 2'
TMPDIR="$tmp" backend/check-updates >"$tmp/result"
[[ $(<"$tmp/seen-db") == "$private_db" ]]
[[ ! -e $private_db/db.lck && ! -d $private_db/sync/download-stale ]]
[[ -e "$shared_db/db.lck" ]]
stub checkupdates 'printf "%s\n" "${CHECKUPDATES_DB:-<unset>}" >"$HOME/seen-db"; [[ -e "$CHECKUPDATES_DB/db.lck" ]]; exit 2'
CHECKUPDATES_DB="$shared_db" backend/check-updates >"$tmp/result"
[[ $(<"$tmp/seen-db") == "$shared_db" ]]
[[ -e "$shared_db/db.lck" ]]

# Whitespace in either path must never send cleanup through a predictable
# shared directory. Record permissions while the disposable DB still exists.
outside="$tmp/unrelated"
mkdir -p "$outside/sync/download-keep" "$tmp/temp space"
touch "$outside/db.lck" "$outside/sync/download-keep/file"
ln -s "$outside" "$tmp/omarchy-updatecheck-db-$UID"
stub checkupdates '
db=$CHECKUPDATES_DB
printf "%s\n" "$db" >"$HOME/seen-db"
[[ -d $db && ! -L $db && -O $db && $(stat -c %a "$db") == 700 ]] || exit 1
[[ $db != *[[:space:]]* && $(stat -c %a "${db%/*}") == 700 ]] || exit 1
exit 2'
check_fallback() {
  local path
  backend/check-updates >"$tmp/result"
  if grep -q '^error' "$tmp/result"; then exit 1; fi
  path=$(<"$tmp/seen-db")
  [[ $path == /tmp/omarchy-updatecheck.*/checkup-db && ! -e ${path%/*} ]]
  [[ -f $outside/db.lck && -f $outside/sync/download-keep/file ]]
}
XDG_CACHE_HOME="$tmp/cache space" TMPDIR="$tmp" check_fallback
first=$(<"$tmp/seen-db")
XDG_CACHE_HOME="$tmp/cache space" TMPDIR="$tmp/temp space" check_fallback
[[ $(<"$tmp/seen-db") != "$first" ]]
CHECKUPDATES_DB="$tmp/override with spaces" check_fallback
CHECKUPDATES_DB="$tmp/override-*" check_fallback
CHECKUPDATES_DB="relative-db" check_fallback
ln -s "$outside" "$tmp/linked-override"
CHECKUPDATES_DB="$tmp/linked-override" check_fallback
mkdir -m 777 "$tmp/shared-override"
CHECKUPDATES_DB="$tmp/shared-override" check_fallback
mv "$cache/system.lock" "$cache/saved.lock"
ln -s "$tmp/sentinel" "$cache/system.lock"
check_fallback
unlink "$cache/system.lock"
mv "$cache/saved.lock" "$cache/system.lock"

# Refuse to follow symlinks in either cached directory or reuse a shared DB.
mv "$private_db" "$tmp/saved-db"
ln -s "$outside" "$private_db"
check_fallback
unlink "$private_db"
mkdir "$private_db"
ln -s "$outside/sync" "$private_db/sync"
check_fallback
unlink "$private_db/sync"
chmod 777 "$private_db"
check_fallback
rmdir "$private_db"
mv "$tmp/saved-db" "$private_db"

# Pure-bash error extraction handles prefixes and missing trailing newlines.
stub checkupdates 'printf "==> ERROR: mirror down" >&2; exit 1'
stub yay 'printf -- "-> aur down" >&2; exit 1'
if backend/check-updates >"$tmp/result"; then exit 1; fi
grep -Fx $'error\tarch\tmirror down' "$tmp/result"
grep -Fx $'error\taur\taur down' "$tmp/result"

# Zero git plugins still emits a clean checked timestamp.
empty_home=$(mktemp -d "$tmp/empty.XXXXXX")
mkdir -p "$empty_home/.config/omarchy/plugins"
# Invalid directory names cannot inject extra lines into progress or cache data.
mkdir -p "$empty_home/.config/omarchy/plugins/"$'bad\nready\ttheme'/.git
HOME="$empty_home" XDG_CACHE_HOME="$empty_home/cache" backend/check-plugins >"$tmp/result"
grep -Eq '^checked	[0-9]+$' "$tmp/result"
grep -Fx $'total\t0' "$tmp/result"

# A non-blob manifest.json (directory) is rejected by read_manifest.
git -C "$repo" rm -q manifest.json
mkdir -p "$repo/manifest.json"
echo '{}' >"$repo/manifest.json/nested.json"
git -C "$repo" add .
commit tree-manifest
backend/check-plugins >"$tmp/result"
grep -q $'^error\texample\t' "$tmp/result"

# A theme tracks its own branch, including wallpaper-only changes. Use the
# same directory name as the plugin to exercise independent cache rows.
repo=$tmp/theme-source
theme=$HOME/.config/omarchy/themes/example
git init -q "$repo"
echo black >"$repo/colors.toml"
git -C "$repo" add .
commit initial
git -C "$repo" branch custom
git clone -qb custom "$repo" "$theme"
git -C "$repo" switch -q custom
printf 'image\0data' >"$repo/preview.png"
git -C "$repo" add .
commit wallpaper
git -C "$repo" switch -q -
ln -s "$theme" "${theme%/*}/linked"
mkdir -p "${theme%/*}/manual"
touch "${theme%/*}/manual/.git"
theme_base=$(git -C "$theme" rev-parse HEAD)
tip=$(git -C "$repo" rev-parse custom)
pin="example@$tip@$theme_base"
# Hold plugin fetches until the theme result reaches stdout. A serial
# checker would have to time out before it could emit that result.
export REAL_GIT=$(command -v git)
stub git '
if [[ $* == *"/plugins/"*" fetch "* ]]; then
  for ((i=0; i<100; i++)); do
    if grep -q "^ready.*theme" "$HOME/result"; then break; fi
    sleep 0.02
  done
  (( i < 100 )) || touch "$HOME/serial"
fi
exec "$REAL_GIT" "$@"'
backend/check-plugins >"$tmp/result"
rm "$tmp/bin/git"
[[ ! -e $HOME/serial ]]
grep -Fx $'ready\ttheme' "$tmp/result"
grep -q $'^partial\ttheme\texample\t' "$tmp/result"
grep -Fx $'total\t3' "$tmp/result"
grep -Fx $'theme\texample\texample\t'"${theme_base:0:7}"$'\t'"${tip:0:7}"$'\t1\tpending\t'"$tip"$'\t'"$theme_base" "$tmp/result"
echo edited >"$theme/colors.toml"
if backend/update-plugins --themes "$pin"; then exit 1; fi
grep -Fx edited "$theme/colors.toml"
grep -q $'^theme\t.*\tblocked\t' "$tmp/cache/omarchy-updatecheck/plugins.tsv"
git -C "$theme" restore colors.toml
backend/check-plugins >"$tmp/result"
git -C "$repo" switch -q custom
echo white >"$repo/colors.toml"
commit newer
if backend/update-plugins --themes "$pin"; then exit 1; fi
[[ $(git -C "$theme" rev-parse HEAD) == "$theme_base" ]]
backend/check-plugins >"$tmp/result"
rm -f "$HOME/reloaded"
echo hi >"$OMARCHY_LANGUAGE_FILE"
backend/update-plugins --themes "example@$(git -C "$repo" rev-parse HEAD)@$theme_base"
diff -u <(printf '%s\n' --body-text "example अपडेट हो गया" "थीम अपडेट") "$tmp/notification"
[[ ! -e $HOME/reloaded && -f $theme/preview.png ]]
grep -Fx white "$theme/colors.toml"
if grep -q '^theme' "$tmp/cache/omarchy-updatecheck/plugins.tsv"; then exit 1; fi
grep -q $'^error\texample\t' "$tmp/cache/omarchy-updatecheck/plugins.tsv"

# A clean theme needs no history walk, even with other local branches.
git -C "$theme" branch aaa
git -C "$theme" branch zzz
stub git '
if [[ $* == *"/themes/"*" rev-list "* ]]; then touch "$HOME/walked"; fi
exec "$REAL_GIT" "$@"'
backend/check-plugins >"$tmp/result"
rm "$tmp/bin/git"
[[ ! -e $HOME/walked ]]
if grep -Eq $'^theme\t|^error\t.*\ttheme$' "$tmp/result"; then exit 1; fi

# Detached HEAD must not pick up another branch's tracking information.
git -C "$theme" switch -q --detach
backend/check-plugins >"$tmp/result"
grep -Fx $'error\texample\texample\ttheme' "$tmp/result"

# Hold eight themes until all are running. This can only finish promptly
# when the three plugin workers return their slots to the shared pool.
pool="$tmp/pool"
mkdir -p "$pool/.config/omarchy/plugins"/p{1..3}/.git "$pool/.config/omarchy/themes"/t{1..8}/.git
stub git '
case "$*" in
  *" for-each-ref "*) printf "origin\trefs/heads/main\n" ;;
  *" rev-parse "*) printf "%040d\n" 1 1 ;;
  *"/themes/"*" fetch "*)
    touch "$HOME/started-$$"
    for ((i=0; i<150; i++)); do
      started=("$HOME"/started-*)
      (( ${#started[@]} == 8 )) && exit 0
      sleep 0.02
    done
    touch "$HOME/stalled"
    exit 1 ;;
  *" fetch "*) exit 0 ;;
  *) exit 1 ;;
esac'
HOME="$pool" XDG_CACHE_HOME="$pool/cache" backend/check-plugins >"$tmp/result"
[[ ! -e $pool/stalled && $(grep -c '^done' "$tmp/result") == 11 ]]
grep -Fx $'ready\tplugin' "$tmp/result"
[[ $(wc -l <"$pool/cache/omarchy-updatecheck/plugins.tsv") == 1 ]]
