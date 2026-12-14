#!/bin/bash
# Render an isolated copy. Capture notification arguments without sending them.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -r -- "$tmp"' EXIT
cp manifest.json *.qml "$tmp/"
sed -i -e 's/path: root\.\(plugin\|system\)StatePath/path: ""/' \
  -e 's/notifyProc.running = true/root.captured = args/' \
  -e '/property int notifyId/a\  property var captured: []' "$tmp/Panel.qml"
sed -i '$d' "$tmp/BarWidget.qml"
cat >>"$tmp/BarWidget.qml" <<'QML'
  Component.onCompleted: Qt.callLater(function() {
    var p = root.panel
    p.checked = true
    p.parsePlugins("checked\t1\nerror\tdemo\tDemo")
    if (root.tooltip().indexOf("incomplete") < 0 || p.notificationContent().headline !== "Check incomplete")
      throw Error("Failed plugin check was reported as clean")
    var markup = "<img src='https://example.invalid/test'>"
    p.errorMessage = markup
    p.notifyWhenDone = true
    p.maybeNotify()
    var i = p.captured.indexOf("--body-text")
    if (i < 0 || p.captured[i + 1] !== markup || root.tooltip().indexOf("<") >= 0)
      throw Error("Untrusted diagnostic was not isolated as plain text")
  })
}
QML
omarchy agent look plugin "$tmp" --out "$tmp/widget.png"
