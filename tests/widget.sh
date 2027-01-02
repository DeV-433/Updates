#!/bin/bash
# Render an isolated copy. Capture notification arguments without sending them.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -r -- "$tmp"' EXIT
cp manifest.json *.qml "$tmp/"
cp -r i18n "$tmp/"
sed -i -e 's/path: root\.\(plugin\|system\)StatePath/path: ""/' \
  -e 's/Quickshell.execDetached(\(.*update-plugins.*\))$/root.captured = \1/' \
  -e 's/notifyProc.running = true/root.captured = args/' \
  -e '/property int notifyId/a\  property var captured: []' "$tmp/Panel.qml"
# Exercise the real content loader without mapping a window or taking focus.
sed -i -e '/^    id: panel$/a\    visible: false' \
  -e '/^  id: root$/a\  readonly property var testKeys: panel.loadedContent' \
  -e '/^      id: keyCatcher$/a\      readonly property var testView: content.item' "$tmp/Panel.qml"
mkdir "$tmp/backend"
printf '%s\n' '#!/bin/bash' "printf 'done\\tarch\\ndone\\taur\\n'" >"$tmp/backend/check-updates"
cat >"$tmp/backend/check-plugins" <<'STUB'
#!/bin/bash
printf 'total\t2\npartial\ttheme\tdemo\tdemo\t123\t456\t1\tpending\t%040d\t%040d\nready\ttheme\n' 1 2
sleep 0.25
printf 'checked\t5\n'
STUB
cat >"$tmp/backend/review-plugin" <<'STUB'
#!/bin/bash
if [[ $1 == broken ]]; then
  jq -nc --arg tip "$2" '{base:("c" * 40),target:$tip,diff:"diff --git a/readable b/readable\n@@ -1 +1 @@\n-old\n+new\ndiff --git a/run b/run\nBinary files a/run and b/run differ\n"}'
  exit 0
fi
jq -nc --arg tip "$2" '{base:("c" * ($tip|length)),target:$tip,diff:"diff --git a/Panel.qml b/Panel.qml\n--- a/Panel.qml\n+++ b/Panel.qml\n@@ -1 +1 @@\n-old\n+new\ndiff --git a/second b/second\n@@ -0,0 +1 @@\n+keep\n"}'
STUB
chmod +x "$tmp/backend/"*
sed -i '/^  id: view$/a\  readonly property var testPackages: pkgModel\n  readonly property var testPlugins: pluginModel' "$tmp/UpdatesView.qml"
sed -i '$d' "$tmp/BarWidget.qml"
cat >>"$tmp/BarWidget.qml" <<'QML'
  UpdatesView { id: mirrored; width: 440; ctl: root.panel; visible: false; LayoutMirroring.enabled: true; LayoutMirroring.childrenInherit: true }
  Component.onCompleted: Qt.callLater(function() {
    var p = root.panel
    p.prepare()
    if (p.opened || p.checking || p.pluginChecking) throw Error("Hover opened or checked the panel")
    p.parsePlugins("checked\t9999999999999\nplugin\t../bad\tBad\t1\t2\t1\tpending")
    if (p.pluginCheckedMs || p.pluginTotal) throw Error("Invalid cache accepted")
    var row = "plugin\tdemo\tDemo\t1\t2\t1\tpending"
    p.parsePlugins(row + "\n" + row + "\tabcdef")
    if (p.pluginTotal || !p.pluginCheckFailed) throw Error("Unpinned update accepted")
    p.pluginOutput = "checked\t1\n" + row
    p.parsePlugins(p.pluginOutput)
    p.pluginChecking = true
    p.pluginExit = 0
    p.finishPluginCheck()
    if (!p.pluginCheckFailed) throw Error("Process exit hid an invalid cached row")
    p.pluginExit = null
    p.parsePlugins("x".repeat(524289))
    if (!p.pluginCheckFailed || p.pluginTotal) throw Error("Oversized cache accepted")
    p.pluginCheckFailed = false
    p.checked = true
    p.parsePlugins("checked\t1\nerror\tdemo\tDemo")
    if (root.tooltip() !== strings.t("tooltip.incomplete") || p.notificationContent().headline !== strings.t("ui.check.incomplete"))
      throw Error("Failed plugin check was reported as clean")
    var theme = "theme\tdemo\tdemo\t123\t456\t1\tpending\t" + "a".repeat(40) + "\t" + "b".repeat(40)
    p.parsePlugins(theme + "\n" + theme)
    if (p.themeCount !== 1 || !p.pluginCheckFailed) throw Error("Duplicate theme accepted")
    p.pluginCheckFailed = false
    p.parsePlugins(theme)
    if (p.total !== 1 || p.pluginUpdatable.length || p.themeCount !== 1 ||
        p.notificationContent().headline !== strings.t("themes.available"))
      throw Error("Theme-only notification or count failed")
    p.parsePlugins(theme + "\n" + row + "\t" + "a".repeat(40))
    p.installThemes(p.themeUpdatable)
    if (p.captured.slice(1).join() !== "--themes,demo@" + "a".repeat(40) + "@" + "b".repeat(40)
        || p.pluginUpdatable.length !== 1 || p.themeUpdatable.length || p.total !== 2)
      throw Error("Theme install affected same-name plugin")
    p.captured = []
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
    p.parsePlugins(theme)
    if (!p.notificationContent().body.includes(strings.t("themes.available")) ||
        !root.tooltip().includes(strings.t("themes.available"))) throw Error("Package failure hid themes")
    p.parsePlugins("checked\t3")
    if (p.parse("arch\tdemo\t1\t2\narch\tdemo\t1\t2").length !== 1) throw Error("Duplicate package row")
    p.loadSystemState("checked\t4")
    if (p.incomplete || p.errorMessage) throw Error("Failure persisted after recovery")
    // Error lines after the 2000-package cap must still be recorded, and ties sort stably.
    var many = []
    for (var m = 0; m < 2005; m++) many.push("arch\tpkg-" + m + "\t1\t2")
    many.push("error\taur\tlate-error")
    var parsedMany = p.parse(many.join("\n"))
    if (parsedMany.length !== 2000 || !p.aurFailed || p.aurError !== "late-error")
      throw Error("Error line after update cap was dropped")
    // Same rows in a different order must keep the live model and map,
    // while diagnostics, version changes and repo filters still take effect.
    var batch = ["aur\tz\t1\t2", "arch\tb\t1\t2", "arch\ta\t1\t2", "omarchy\ta\t1\t2"]
    p.loadSystemState("checked\t5\n" + batch.join("\n"))
    var rows = p.updates, lookup = mirrored.pkgMap
    function keys(model) {
      var out = []
      for (var j = 0; j < model.count; j++) out.push(model.get(j).key)
      return out.join(",")
    }
    var all = "omarchy/a,arch/a,arch/b,aur/z"
    if (keys(mirrored.testPackages) !== all) throw Error("Incorrect package sort")
    p.loadSystemState("checked\t6\n" + batch.reverse().join("\n") + "\nerror\taur\toffline")
    if (rows !== p.updates || lookup !== mirrored.pkgMap || !p.aurFailed || p.lastCheckedMs !== 6000)
      throw Error("Unchanged results rebuilt the list or lost the diagnostic")
    mirrored.filterKey("2")
    if (keys(mirrored.testPackages) !== "arch/a,arch/b" || lookup !== mirrored.pkgMap)
      throw Error("Filter lost rows or rebuilt the lookup")
    p.loadSystemState("checked\t7\narch\ta\t2\t3\naur\tz\t1\t2")
    if (keys(mirrored.testPackages) !== "arch/a" || mirrored.pkgMap["arch/a"].to !== "3"
        || !mirrored.pkgMap["arch/b"] || p.aurFailed) throw Error("Stale version or missing fading row")
    p.loadSystemState("checked\t8\naur\tz\t1\t2")
    if (mirrored.filter !== "all" || keys(mirrored.testPackages) !== "aur/z") throw Error("Filter fallback failed")
    p.parsePlugins(theme + "\n" + row + "\t" + "a".repeat(40))
    if (keys(mirrored.testPlugins) !== "theme:demo,demo") throw Error("Missing same-name plugin")
    p.parsePlugins(row.replace("pending", "blocked") + "\t" + "a".repeat(40) + "\n" + theme)
    if (keys(mirrored.testPlugins) !== "theme:demo") throw Error("Local row still visible")
    mirrored.showLocal = true
    if (keys(mirrored.testPlugins) !== "demo,theme:demo") throw Error("Local row not restored")
    mirrored.showLocal = false
    p.parsePlugins("checked\t8")
    // Bound uses a light popup over a dark bar. Exercise both surfaces in this
    // isolated preview, including re-binding when the popup turns dark.
    const colors = Commons.Color
    const saved = colors.shellValues
    const palette = 'foreground = "#fff6e4"\naccent = "#ffce00"\ncyan = "#00e8d4"\nmagenta = "#ff9eb5"\n'
      + 'green = "#a5d65a"\nyellow = "#ffce00"\nred = "#ff7a59"'
    colors.loadColors(palette)
    p.parsePalette(palette)
    colors.shellValues = { "bar.text": "#fff6e4", "popups.background": "#fff6e4", "popups.text": "#002731" }
    if (String(mirrored.fg) !== "#002731") throw Error("Popup used bar text")
    function checkContrast() {
      const row = Util.mix(Util.mix(p.surface, mirrored.fg, 0.03), mirrored.fg, 0.025)
      for (const text of [mirrored.fg, mirrored.muted, p.repoColor("omarchy"), p.repoColor("arch"),
                          p.repoColor("aur"), mirrored.pluginTint, mirrored.themeTint,
                          mirrored.warn, mirrored.danger, p.successTint]) {
        for (const bg of [p.surface, row]) {
          const a = Util.luminance(bg) + 0.05, b = Util.luminance(text) + 0.05
          if (Math.max(a / b, b / a) < 4.5) throw Error("Faint text " + text + " on " + bg)
        }
      }
    }
    checkContrast()
    colors.shellValues = { "popups.background": "#002731", "popups.text": "#fff6e4" }
    if (String(mirrored.fg) !== "#fff6e4" || String(p.repoColor("omarchy")) !== "#ffce00")
      throw Error("Readable dark popup palette changed")
    checkContrast()
    // Low contrast popup text with a usable global foreground, then without one.
    colors.foreground = "#1c2d28"
    colors.shellValues = { "popups.background": "#dfe4c4", "popups.text": "#5e81ac" }
    if (String(mirrored.fg) !== "#1c2d28") throw Error("Ignored readable theme fallback")
    checkContrast()
    colors.foreground = "#c5003c"
    colors.shellValues = { "popups.background": "#0f0508", "popups.text": "#c5003c" }
    checkContrast()
    colors.shellValues = saved
    // Unchanged colors.toml must keep the same palette object reference.
    p.parsePalette('accent = "#112233"\nblue = "#445566"\n')
    var palRef = p.palette
    p.parsePalette('accent = "#112233"\nblue = "#445566"\n')
    if (p.palette !== palRef) throw Error("Unchanged palette invalidated bindings")
    // installedQuery must wait for both streamFinished and exited, and ignore Object.prototype names.
    p.updates = [
      { source: "arch", name: "constructor", from: "1.0", to: "2.0" },
      { source: "arch", name: "kept", from: "1.0", to: "2.0" },
      { source: "arch", name: "upgraded", from: "1.0", to: "2.0" }
    ]
    p.checked = true
    p.checking = false
    p.installedExit = 0
    p.finishInstalledQuery()
    if (p.updates.length !== 3) throw Error("Pruned before stdout finished")
    p.installedOutput = "kept 1.0\nupgraded 2.0\n"
    p.finishInstalledQuery()
    if (p.updates.length !== 1 || p.updates[0].name !== "kept")
      throw Error("installedQuery pruning failed: " + JSON.stringify(p.updates))
    p.parse("error\tarch\treset")
    p.updates = []
    p.parse("")
    p.captured = []
    p.pluginChecking = true
    p.notifyWhenDone = true
    p.pluginOutput = ""
    p.finishPluginCheck()
    if (!p.pluginChecking || p.captured.length) throw Error("Notified before exit")
    p.pluginExit = 3
    p.finishPluginCheck()
    if (p.pluginChecking || p.captured.indexOf(strings.t("ui.check.incomplete")) < 0)
      throw Error("Unavailable plugin checker reported success")
    var markup = "<img src='https://example.invalid/test'>"
    const tooltip = mirrored.themeTooltip(markup, 2)
    if (/[<>]/.test(tooltip) || !tooltip.includes("example.invalid") || !mirrored.themeTooltip("demo", 1).includes("demo"))
      throw Error("Unsafe or missing theme tooltip")
    p.systemCheckFailed = true
    p.archError = markup
    p.notifyWhenDone = true
    p.maybeNotify()
    var i = p.captured.indexOf("--body-text")
    if (i < 0 || p.captured[i + 1] !== markup + "\n" + strings.t("plugins.incomplete") || root.tooltip().indexOf("<") >= 0)
      throw Error("Untrusted diagnostic was not isolated as plain text")
    p.captured = []
    p.checkAndNotify()
    midway.restart()
    verify.restart()
  })
  Timer {
    id: midway
    interval: 130
    onTriggered: {
      var p = root.panel
      if (p.checking || !p.pluginsChecking || p.themesChecking || !p.themeCount || p.captured.length
          || !root.tooltip().includes(strings.t("system.clean")) || !root.tooltip().includes(strings.t("themes.available")))
        throw Error("Finished sources were not displayed independently")
    }
  }
  Timer {
    id: verify
    interval: 450
    onTriggered: {
      var p = root.panel
      if (root.checking || p.incomplete || p.errorMessage || !p.captured.length)
        throw Error("Clean retry did not complete")
      if (!p.testKeys?.testView) throw Error("Hover did not prepare the view")
      var prepared = p.testKeys.testView
      p.updates = [{source:"arch", name:"demo", from:"1", to:"2"}]
      p.open()
      p.testKeys.textKey("2", 0)
      if (prepared.filter !== "arch") throw Error("Filter key did not reach prepared view")
      p.close()
      p.open()
      if (prepared !== p.testKeys.testView || prepared.filter !== "arch") throw Error("Reopen rebuilt the view")
      p.close()
      p.updates = []
      p.captured = []
      p.parsePlugins("plugin\tdemo\tDemo\t1\t2\t1\tpending\t" + "a".repeat(40)
        + "\nplugin\tother\tOther\t1\t2\t1\tfailed\t" + "b".repeat(64))
      p.reviewPlugins(p.pluginUpdatable)
      checkReview.start()
    }
  }
  Loader {
    id: preview
    active: !!root.panel && root.panel.reviewing
    width: 440
    height: 500
    sourceComponent: PluginReview {
      ctl: root.panel
      onAccepted: approvals => root.panel.installApproved(approvals)
      onCancelled: root.panel.reviewRows = []
    }
  }
  Timer {
    id: checkReview
    interval: 80
    repeat: true
    property int step: 0
    property int ticks: 0
    onTriggered: {
      if (++ticks > 9) throw Error("Review timed out")
      var r = preview.item, p = root.panel
      if (!r || r.loading) return
      if (step === 0) {
        var count = r.lines.length
        r.toggleFile(r.lines[0])
        if (!r.lines[0].folded || r.lines.length >= count || !r.lines.includes("+keep")) throw Error("Collapse failed")
        r.toggleFile(r.lines[0])
        if (r.lines.length !== count) throw Error("Expand failed")
      }
      if (step === 5) {
        r.decide(true)
        if (r.result || p.captured.length || !p.reviewing) throw Error("Failed preview accepted")
        r.cancelled()
        stop()
        return
      }
      if (p.captured.length || !r.result || (!r.summary && r.lines.length < 2)) throw Error("Missing diff or early install")
      if (step === 0) r.cancelled()
      else if (step === 1) r.decide(true)
      else if (step === 2) r.decide(false)
      else if (step === 3) {
        if (!r.summary || r.approvals.length !== 1 || r.lines.length !== 1) throw Error("Missing batch summary")
        r.accepted(r.approvals)
        if (p.captured.slice(1).join() !== "demo@" + "a".repeat(40) + "@" + "c".repeat(40)) throw Error("Batch approval lost")
        p.captured = []
      } else {
        r.decide(true)
        if (p.captured.slice(1).join() !== "other@" + "b".repeat(64) + "@" + "c".repeat(64)) throw Error("Single approval lost")
        p.captured = []
        p.parsePlugins("plugin\tbroken\tBroken\t1\t2\t1\tpending\t" + "a".repeat(40))
        p.reviewPlugins(p.pluginUpdatable)
      }
      if (step === 0 || step === 3) p.reviewPlugins(p.pluginUpdatable)
      step++
    }
  }
}
QML
omarchy agent look plugin "$tmp" --out "$tmp/widget.png"
