#!/bin/bash
# Exercise the real panel and boot marker without touching the live bar or network.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export XDG_CACHE_HOME="$tmp/cache" XDG_STATE_HOME="$tmp/state"
export OMARCHY_LANGUAGE_FILE="$tmp/language"
echo en >"$OMARCHY_LANGUAGE_FILE"
ln -s "$OMARCHY_PATH"/shell/{Commons,Ui,services,plugins} "$tmp/"
cp -r i18n *.qml "$tmp/"
mkdir "$tmp/backend"
cp backend/claim-boot-check "$tmp/backend/"
sed -i -e '/^  id: root$/a\  property bool testOnline: false' \
  -e 's/Networking.connectivity === NetworkConnectivity.Full/root.testOnline/' \
  -e 's/notifyProc.running = true/throw Error("Boot check sent a notification")/' "$tmp/Panel.qml"
for name in check-updates check-plugins; do
  cat >"$tmp/backend/$name" <<'STUB'
#!/bin/bash
echo "${0##*/}" >>"$XDG_STATE_HOME/calls"
dir="$XDG_CACHE_HOME/omarchy-updatecheck"
mkdir -p "$dir"
file=system.tsv
[[ ${0##*/} == check-plugins ]] && file=plugins.tsv
printf 'checked\t1\n' | tee "$dir/$file"
STUB
  chmod +x "$tmp/backend/$name"
done
cat >"$tmp/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons

ShellRoot {
  FileView { id: language; path: Quickshell.env("OMARCHY_LANGUAGE_FILE") }
  Commons.Translations { id: catalog; directory: Qt.resolvedUrl("i18n") }
  QtObject {
    id: bar
    property string position: "top"
    property int barSize: 28
    property color barForeground: "white"
  }
  Loader {
    id: loader
    source: "Panel.qml"
    onLoaded: {
      item.bar = bar
      item.testOnline = true
      if (!steps.step) item.settings = { checkOnBoot: false }
    }
  }
  Timer {
    id: steps
    running: true
    repeat: true
    interval: 150
    property int step: 0
    onTriggered: {
      const p = loader.item
      if (!p || !p.pluginStateSeen || p.checking || p.pluginChecking) return
      if (p.opened) throw Error("Boot check opened the panel")
      if (step < 2 && p.checked) throw Error("Checked while disabled or offline")
      if (step === 0) {
        p.testOnline = false
        p.settings = {}
      } else if (step === 1) {
        p.testOnline = true
      } else if (step === 2) {
        if (!p.checked || !p.pluginCheckedMs) return
        p.testOnline = false
        p.testOnline = true
      } else if (step === 3) {
        loader.active = false
        loader.active = true
      } else if (step === 4) {
        p.loadSystemState("checked\t1\nerror\tarch\nerror\taur")
        if (p.errorMessage !== catalog.englishStrings["error.check"]) throw Error("Missing cached error")
        language.setText("hi")
      } else {
        if (catalog.language !== "hi" || p.errorMessage !== catalog.languageStrings["error.check"]) return
        console.log("BOOT_OK")
        Qt.quit()
      }
      step++
    }
  }
}
QML
timeout 8 quickshell -p "$tmp" --no-color >"$tmp/log" 2>&1 || { cat "$tmp/log"; exit 1; }
if grep -E 'Error:|ERROR' "$tmp/log"; then exit 1; fi
grep BOOT_OK "$tmp/log" || { cat "$tmp/log"; exit 1; }
diff -u <(printf '%s\n' check-plugins check-updates) <(sort "$XDG_STATE_HOME/calls")
