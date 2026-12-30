#!/bin/bash
# Run the real shell translation bindings without changing the desktop locale.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -r -- "$tmp"' EXIT
ln -s "$OMARCHY_PATH"/shell/{Commons,Ui,services,plugins} "$tmp/"
cp -r i18n UpdatesView.qml StackIcon.qml "$tmp/"
sed -i '/anchors.left: skelStrip.right/a\            objectName: "placeholderName"' "$tmp/UpdatesView.qml"
export OMARCHY_LANGUAGE_FILE="$tmp/language"
echo en > "$OMARCHY_LANGUAGE_FILE"
cat > "$tmp/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons

ShellRoot {
  id: test
  Commons.Translations { id: catalog; directory: Qt.resolvedUrl("i18n") }
  readonly property string caption: catalog.t("ui.check")
  FileView { id: language; path: Quickshell.env("OMARCHY_LANGUAGE_FILE") }
  UpdatesView {
    id: view
    LayoutMirroring.enabled: Commons.I18n.rightToLeft
    LayoutMirroring.childrenInherit: true
    width: 440
  }
  function checkRows(item, rtl) {
    let count = 0
    for (const child of item.children) {
      if (child.objectName === "placeholderName") {
        if (child.x < 0 || child.x + child.width > item.width ||
            (child.x > item.width / 2) !== rtl) throw Error("Misplaced loading placeholder")
        count++
      }
      count += checkRows(child, rtl)
    }
    return count
  }
  Timer {
    running: true
    repeat: true
    interval: 100
    property int step: 0
    onTriggered: {
      const locales = ["en", "hi", "ar", "en"]
      const code = locales[step]
      if (catalog.language !== code || Commons.I18n.rightToLeft !== (code === "ar")) return
      if (test.caption !== (code === "en" ? catalog.englishStrings : catalog.languageStrings)["ui.check"]) return
      if (catalog.t("review.accept") !== (code === "en" ? catalog.englishStrings : catalog.languageStrings)["review.accept"]) return
      if (!test.checkRows(view, code === "ar")) throw Error("Missing loading rows")
      if ((view.sweepX > 0) !== (code === "ar")) throw Error("Loading sweep direction")
      if ("reduceMotionOverride" in Commons.Style) Commons.Style.reduceMotionOverride = true
      else Commons.Style.reduceMotion = true
      if (Commons.Style.duration(180) !== 0) throw Error("Motion still enabled")
      if (++step === locales.length) { console.log("LOCALES_OK"); Qt.quit() }
      else language.setText(locales[step])
    }
  }
}
QML
QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software timeout 10 quickshell -p "$tmp" --no-color >"$tmp/log" 2>&1 || { cat "$tmp/log"; exit 1; }
grep LOCALES_OK "$tmp/log" || { cat "$tmp/log"; exit 1; }
