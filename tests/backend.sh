#!/bin/bash
# Run against local repositories and stub package commands only.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -r -- "$tmp"' EXIT
export HOME="$tmp" XDG_CACHE_HOME="$tmp/cache" PATH="$tmp/bin:$PATH"
mkdir "$tmp/bin"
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
grep -Fx $'plugin\texample\tDemo\t1\t2\t1\tpending' "$tmp/result"

# An edit to an unrelated file would normally allow a fast-forward.
echo edited >"$plugin/local"
stub omarchy-notification-send 'exit 0'
stub omarchy-shell 'exit 0'
stub omarchy-plugin-validate 'exit 0'
if backend/update-plugins example; then exit 1; fi
grep -q $'\tblocked$' "$tmp/cache/omarchy-updatecheck/plugins.tsv"
grep -Fx edited "$plugin/local"
git -C "$plugin" add local
backend/check-plugins >"$tmp/result"
grep -Fx $'plugin\texample\tDemo\t1\t2\t1\tblocked' "$tmp/result"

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
  "$(git -C "$plugin" rev-parse --short HEAD)" "$(git -C "$repo" rev-parse --short HEAD)")" "$tmp/result"

# Images outside the dedicated preview and documentation paths can be UI assets.
git -C "$plugin" merge -q --ff-only FETCH_HEAD
touch "$repo/assets/icon.png"
git -C "$repo" add .
commit icon
backend/check-plugins >"$tmp/result"
grep -q $'\t1\tpending$' "$tmp/result"
