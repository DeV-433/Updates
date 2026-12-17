#!/bin/bash
# Render an isolated copy. Capture notification arguments without sending them.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -r -- "$tmp"' EXIT
cp manifest.json *.qml "$tmp/"
cp -r i18n "$tmp/"
sed -i -e 's/path: root\.\(plugin\|system\)StatePath/path: ""/' \
  -e 's/notifyProc.running = true/root.captured = args/' \
  -e '/property int notifyId/a\  property var captured: []' "$tmp/Panel.qml"
mkdir "$tmp/backend"
printf '%s\n' '#!/bin/bash' "printf 'done\\tarch\\ndone\\taur\\n'" >"$tmp/backend/check-updates"
printf '%s\n' '#!/bin/bash' "printf 'total\\t0\\nchecked\\t5\\n'" >"$tmp/backend/check-plugins"
chmod +x "$tmp/backend/"*
sed -i '$d' "$tmp/BarWidget.qml"
cat >>"$tmp/BarWidget.qml" <<'QML'
  Component.onCompleted: Qt.callLater(function() {
    var p = root.panel
    p.checked = true
    p.parsePlugins("checked\t1\nerror\tdemo\tDemo")
    if (root.tooltip().indexOf("incomplete") < 0 || p.notificationContent().headline !== "Check incomplete")
      throw Error("Failed plugin check was reported as clean")
    p.parsePlugins("checked\t2")
    p.checking = true
    p.notifyWhenDone = true
    p.systemExit = 1
    p.finishSystemCheck()
    if (!p.checking || p.captured.length) throw Error("Notified before stdout")
    p.systemOutput = "error\tarch\toffline\nerror\taur\tdown"
    p.finishSystemCheck()
    if (p.checking || p.captured.indexOf("offline") < 0) throw Error("Missing failure notification")
    p.loadSystemState("checked\t3\nerror\tarch\toffline\nerror\taur\tdown")
    if (!p.errorMessage) throw Error("Lost cached failure")
    p.loadSystemState("checked\t4")
    if (p.incomplete || p.errorMessage) throw Error("Failure persisted after recovery")
    p.captured = []
    p.pluginChecking = true
    p.notifyWhenDone = true
    p.pluginOutput = ""
    p.finishPluginCheck()
    if (!p.pluginChecking || p.captured.length) throw Error("Notified before exit")
    p.pluginExit = 3
    p.finishPluginCheck()
    if (p.pluginChecking || p.captured.indexOf("Check incomplete") < 0)
      throw Error("Unavailable plugin checker reported success")
    var markup = "<img src='https://example.invalid/test'>"
    p.errorMessage = markup
    p.notifyWhenDone = true
    p.maybeNotify()
    var i = p.captured.indexOf("--body-text")
    if (i < 0 || p.captured[i + 1] !== markup || root.tooltip().indexOf("<") >= 0)
      throw Error("Untrusted diagnostic was not isolated as plain text")
    p.captured = []
    p.checkAndNotify()
    verify.restart()
  })
  Timer {
    id: verify
    interval: 350
    onTriggered: {
      var p = root.panel
      if (root.checking || p.incomplete || p.errorMessage || !p.captured.length)
        throw Error("Clean retry did not complete")
    }
  }
}
QML
omarchy agent look plugin "$tmp" --out "$tmp/widget.png"
