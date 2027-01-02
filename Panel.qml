import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import qs.Ui
import qs.Commons
import qs.Commons as Commons

Panel {
  id: root
  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }
  moduleName: "io.github.devanshu.updatecheck"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  property bool checking: false
  property bool checked: false
  property bool systemCheckFailed: false
  readonly property string errorMessage: systemCheckFailed ? strings.t("error.check") : ""
  property var updates: []
  property bool aurFailed: false
  property bool archFailed: false
  // Why a source failed, from the backend's stderr (may be empty).
  property string archError: ""
  property string aurError: ""
  property real lastCheckedMs: 0
  property real nowMs: Date.now()
  readonly property int systemTotal: updates.length
  // Plugins with local commits or edits are hidden by default and not counted.
  readonly property int total: systemTotal + pluginTotal - pluginLocalCount

  // ── Plugins and themes ───────────────────────────────────────────────────────────
  // State lives in a cache file written by backend/check-plugins and
  // backend/update-plugins, so it survives the plugin reload an update causes.
  property bool pluginChecking: false
  // Both kinds share fetch progress, the run lock and the on-disk list.
  property var pluginUpdates: []
  property var pluginErrors: []
  property real pluginCheckedMs: 0
  readonly property int pluginTotal: pluginUpdates.length
  function isLocal(p) { return p.status === "diverged" || p.status === "blocked" }
  function canUpdate(p) { return p.status === "pending" || p.status === "failed" }
  // Single pass over pluginUpdates instead of three separate loops/filters.
  readonly property var pluginStats: {
    var localCount = 0, updatable = [], themes = [], themeCount = 0, busy = false
    for (var i = 0; i < pluginUpdates.length; i++) {
      var p = pluginUpdates[i]
      if (isLocal(p)) { localCount++; continue }
      if (p.theme) themeCount++
      if (canUpdate(p)) (p.theme ? themes : updatable).push(p)
      else if (p.status === "updating") busy = true
    }
    return { themes: themes, themeCount: themeCount, localCount: localCount, updatable: updatable, busy: busy }
  }
  readonly property int pluginLocalCount: pluginStats.localCount
  readonly property var pluginUpdatable: pluginStats.updatable
  readonly property var themeUpdatable: pluginStats.themes
  readonly property int themeCount: pluginStats.themeCount
  readonly property int visiblePluginCount: pluginTotal - pluginLocalCount - themeCount
  readonly property bool pluginBusy: pluginStats.busy
  readonly property string stateDir:
    (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/omarchy-updatecheck"
  readonly property string pluginStatePath: stateDir + "/plugins.tsv"
  readonly property string systemStatePath: stateDir + "/system.tsv"

  function backendPath(name) {
    return String(Qt.resolvedUrl("backend/" + name)).replace(/^file:\/\//, "")
  }

  // Live progress while checking, from the backends' done/total lines.
  // Only complete lines not yet seen are scanned: StdioCollector's text
  // grows by appends, so re-matching the whole buffer on every chunk is
  // O(n²) over a run. Each run starts from a fresh collector buffer (and
  // the counters reset here), so lines are consumed exactly once.
  property bool archDone: false
  property bool aurDone: false
  property int pluginFetchTotal: 0
  property int pluginFetchDone: 0
  property int sysScanned: 0
  property int pluginScanned: 0
  property string readyGroup: ""
  readonly property bool pluginsChecking: pluginChecking && readyGroup !== "plugin"
  readonly property bool themesChecking: pluginChecking && readyGroup !== "theme"
  // Scan only complete lines appended since the last chunk without allocating
  // wrapper objects or splitting the whole buffer.
  function scanSystemProgress(t) {
    var pos = t.length < sysScanned ? 0 : sysScanned
    for (var nl = t.indexOf("\n", pos); nl >= 0; pos = nl + 1, nl = t.indexOf("\n", pos)) {
      var line = t.slice(pos, nl)
      if (line === "done\tarch") archDone = true
      else if (line === "done\taur") aurDone = true
    }
    sysScanned = pos
  }
  function scanPluginProgress(t) {
    var pos = t.length < pluginScanned ? 0 : pluginScanned
    for (var nl = t.indexOf("\n", pos); nl >= 0; pos = nl + 1, nl = t.indexOf("\n", pos)) {
      var line = t.slice(pos, nl)
      if (line.indexOf("total\t") === 0) {
        var n = parseInt(line.slice(6), 10)
        pluginFetchTotal = isNaN(n) ? 0 : Math.min(n, 1000)
        if (pluginFetchDone > pluginFetchTotal) pluginFetchDone = pluginFetchTotal
      } else if (line === "ready\tplugin" || line === "ready\ttheme") {
        // Parse only complete rows. Keep the persistent cache atomic until both finish.
        var rows = t.slice(0, pos).split("\n").filter(l => l.startsWith("partial\t"))
        parsePlugins(rows.map(l => l.slice(8)).join("\n"), true)
        readyGroup = line.slice(6)
      } else if (line.indexOf("done\t") === 0) {
        pluginFetchDone = Math.min(pluginFetchDone + 1, pluginFetchTotal > 0 ? pluginFetchTotal : 1000)
      }
    }
    pluginScanned = pos
  }

  function checkPlugins() {
    if (pluginChecking || checkPluginsProc.running || pluginBusy) return
    pluginRecoverPending = false
    pluginFetchTotal = 0
    pluginFetchDone = 0
    pluginScanned = 0
    readyGroup = ""
    pluginExit = null
    pluginOutput = null
    pluginChecking = true
    checkPluginsProc.running = true
  }

  // The loader owns each review session. Closing it discards every approval.
  property var reviewRows: []
  readonly property bool reviewing: reviewRows.length > 0
  function reviewPlugins(rows) {
    if (reviewing || pluginChecking) return
    if (rows === pluginUpdatable) { reviewRows = rows; return }
    var allowed = new Set(pluginUpdatable)
    reviewRows = rows.filter(function(p) { return allowed.has(p) })
  }
  function installApproved(approvals) {
    reviewRows = []
    startInstall(approvals, false)
  }
  function installThemes(rows) {
    if (reviewing || pluginChecking) return
    startInstall(rows, true)
  }
  function startInstall(approvals, themes) {
    // Match the exact approvals in one pass, even for large batches.
    var approved = Object.create(null), args = []
    for (var a of approvals) approved[a.id + "@" + a.target] = a.base
    var marked = pluginUpdates.map(function(p) {
      var key = p.id + "@" + p.target
      if (!!p.theme !== themes || !approved[key] || !canUpdate(p)) return p
      args.push(key + "@" + approved[key])
      return Object.assign({}, p, { status: "updating" })
    })
    if (!args.length) return
    if (themes) args.unshift("--themes")
    pluginUpdates = marked
    // Forget the last file contents so the next read replaces these optimistic
    // marks even if the script never touches the file.
    pluginStateRaw = "\u0000"
    // Detached: pulling a plugin reloads every plugin, this one included.
    Quickshell.execDetached([backendPath("update-plugins")].concat(args))
  }

  // The state file is re-read every second during an install; skip the
  // re-parse (and the list re-render it would cause) when nothing changed.
  property string pluginStateRaw: "\u0000"
  function checkedTime(seconds) {
    const ms = Number(seconds) * 1000
    return Number.isSafeInteger(ms) && ms > 0 && ms <= Date.now() + 60000 ? ms : 0
  }

  function parsePlugins(raw, partial = false) {
    raw = String(raw)
    if (raw.length > 524288) {
      pluginStateRaw = ""
      pluginErrors = []
      pluginUpdates = []
      pluginCheckedMs = 0
      pluginCheckFailed = true
      pluginStateSeen = true
      return
    }
    if (!partial && raw === pluginStateRaw) return
    pluginStateRaw = partial ? "\u0000" : raw
    var out = [], errs = [], checkedAt = 0, seen = new Set()
    var lines = String(raw).split("\n")
    for (var i = 0; i < lines.length; i++) {
      if (!lines[i]) continue
      if (out.length + errs.length >= 500) { pluginCheckFailed = true; break }
      var f = lines[i].split("\t")
      if (f[0] === "checked" && f.length === 2) checkedAt = checkedTime(f[1])
      else if (f[0] === "error" && f.length >= 2)
        errs.push({ theme: f[3] === "theme", id: f[1].slice(0, 100), name: (f[2] || f[1]).slice(0, 80) })
      else if (f[0] === "plugin" || f[0] === "theme") {
        var theme = f[0] === "theme"
        var hash = /^[0-9a-f]{40}([0-9a-f]{24})?$/
        var key = f[0] + "/" + f[1]
        if (seen.has(key) || f.length !== (theme ? 9 : 8) || !hash.test(f[7]) || (theme && !hash.test(f[8]))) {
          pluginCheckFailed = true
          continue
        }
        if ((theme ? /^[A-Za-z0-9_][A-Za-z0-9._+-]{0,99}$/.test(f[1])
                   : /^[A-Za-z0-9][A-Za-z0-9._-]{0,99}$/.test(f[1]) && !f[1].includes(".."))
               && /^\d+$/.test(f[5])
               && (f[6] === "pending" || f[6] === "updating" || f[6] === "failed"
                   || f[6] === "blocked" || f[6] === "diverged")) {
          seen.add(key)
          out.push({ theme: theme, base: f[8], id: f[1], name: f[2].slice(0, 80), from: f[3].slice(0, 40),
                   to: f[4].slice(0, 40), commits: Math.min(Number(f[5]) || 0, 99999), status: f[6], target: f[7] })
        } else pluginCheckFailed = true
      }
    }
    pluginUpdates = out
    pluginErrors = errs
    if (partial) return
    pluginCheckedMs = checkedAt
    nowMs = Date.now()
    // An "updating" left behind by an update that died would block the
    // section for good; on first load ask the backend to clear it if nothing
    // is running (while busy, the poll below re-asks every few seconds).
    if (!pluginStateSeen) { pluginStateSeen = true; if (pluginBusy) recoverPlugins() }
  }
  property bool pluginStateSeen: false

  property bool pluginRecoverPending: false
  function recoverPlugins() {
    if (recoverProc.running || checkPluginsProc.running) { pluginRecoverPending = true; return }
    recoverProc.running = true
  }

  // Per-repo counts, worked out once per result rather than in every binding
  // that shows one.
  readonly property var counts: {
    var c = { omarchy: 0, arch: 0, aur: 0 }
    for (var i = 0; i < updates.length; i++) c[updates[i].source]++
    return c
  }
  function count(src) { return counts[src] || 0 }

  // Hover requests the view without mapping a window or starting a check.
  function prepare() {
    if (!panel.loadedContent) panel.ensureContent()
  }

  function open() {
    nowMs = Date.now()
    root.controller.show()
  }

  // Keep filesystem work and any automatic refresh out of the opening animation.
  Timer {
    id: refreshOnOpen
    interval: Style.duration(200)
    onTriggered: {
      themeFile.reload()
      if (root.lastCheckedMs > 0 && !root.checking) pacmanLogStat.running = true
    }
  }
  function close() { root.controller.hide() }
  function toggle() { root.opened ? root.close() : root.open() }
  function closeForPopoutSwitch() { root.close() }

  // Packages whose upgrade needs a reboot to take full effect.
  function isCorePackage(n) {
    return /^linux(-lts|-zen|-hardened|-rt|-omarchy|-cachyos[a-z0-9-]*)?(-headers)?$/.test(n)
      || /^(systemd|glibc|intel-ucode|amd-ucode|hyprland)$/.test(n)
      || /^nvidia(-open|-lts|-dkms|-open-dkms|-utils)?$/.test(n)
  }
  readonly property bool rebootNeeded: {
    for (var i = 0; i < updates.length; i++) if (isCorePackage(updates[i].name)) return true
    return false
  }

  // Covers both sections: the most recent of the system and plugin checks.
  function agoText() {
    var last = Math.max(lastCheckedMs, pluginCheckedMs)
    if (last <= 0) return ""
    var m = Math.floor((nowMs - last) / 60000)
    if (m < 1) return strings.t("ui.checked.just.now")
    if (m < 60) return strings.tn("ago.min", m).arg(Commons.I18n.formatNumber(m))
    var h = Math.floor(m / 60)
    if (h < 24) return strings.tn("ago.hour", h).arg(Commons.I18n.formatNumber(h))
    var d = Math.floor(h / 24)
    return strings.tn("ago.day", d).arg(Commons.I18n.formatNumber(d))
  }

  // Right-click on the bar: check, then report the result as a notification
  // once both the system and plugin checks have finished.
  property bool notifyWhenDone: false
  function checkAndNotify() {
    notifyWhenDone = true
    check()
    Qt.callLater(maybeNotify)  // in case nothing could start (e.g. already done)
  }
  onCheckingChanged: maybeNotify()
  onPluginCheckingChanged: maybeNotify()
  function maybeNotify() {
    if (!notifyWhenDone || checking || pluginChecking) return
    notifyWhenDone = false
    var n = notificationContent()
    var args = ["omarchy-notification-send", "--app-name", "Updates", "-g", n.glyph, "-u", n.urgency, "-p"]
    // With updates waiting, show the bar's own stack icon; the glyph above
    // stays as the fallback if the image can't be loaded.
    if (n.stack) {
      notifyIconFile.setText(stackIconSvg())
      args.push("--image", notifyIconPath)
    }
    // Replace the previous card so repeated right-clicks don't stack up.
    if (notifyId > 0) args.push("-r", String(notifyId))
    args.push("--body-text", n.body, n.headline)
    // Clicking the card runs the first action, so "View" (harmless) goes first.
    args.push("--action", strings.t("ui.view"), "omarchy-shell", "-q", "shell", "summon", moduleName, "{}")
    if (n.install) args.push("--action", strings.t("ui.install"), "omarchy-launch-floating-terminal-with-presentation", "omarchy-update")
    notifyProc.command = args
    notifyProc.running = true
  }
  property int notifyId: 0

  // The bar icon (StackIcon.qml) as an SVG, in its current state: a solid
  // layer per source with updates, the dot for plugin updates. Drawn in the
  // notification text colour, with padding so it sits like the glyphs do.
  readonly property string notifyIconPath: stateDir + "/notify-icon.svg"
  FileView {
    id: notifyIconFile
    path: root.notifyIconPath
    blockWrites: true
    printErrors: false
  }
  function stackIconSvg() {
    var c = String(Commons.Color.notifications.text).slice(0, 7)
    if (!/^#[0-9a-fA-F]{6}$/.test(c)) c = "#ffffff"
    function line(y) { return "M3.5," + (y - 4.25) + "L12," + y + "L20.5," + (y - 4.25) }
    function band(y) {
      return "M3.5," + (y - 5.25) + "L12," + (y - 1) + "L20.5," + (y - 5.25)
        + "L20.5," + (y - 3.25) + "L12," + (y + 1) + "L3.5," + (y - 3.25) + "Z"
    }
    var diamond = "M12,2L20.5,6.25L12,10.5L3.5,6.25Z"
    function layer(d, solid) {
      return '<path d="' + d + '" fill="' + (solid ? c : "none") + '"/>'
    }
    var archOn = count("arch") > 0, omarchyOn = count("omarchy") > 0, aurOn = count("aur") > 0
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="-3.5 -3.5 31 31" width="96" height="96">'
      + '<g stroke="' + c + '" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">'
      + layer(archOn ? band(21) : line(21), archOn)
      + layer(omarchyOn ? band(15.5) : line(15.5), omarchyOn)
      + layer(diamond, aurOn)
      + '</g>'
      + (pluginTotal - pluginLocalCount > 0 ? '<circle cx="21.75" cy="2.75" r="2.25" fill="' + c + '"/>' : "")
      + '</svg>'
  }
  Process {
    id: notifyProc
    stdout: StdioCollector {
      onStreamFinished: {
        var id = parseInt(String(text).trim(), 10)
        if (id > 0) root.notifyId = id
      }
    }
  }

  // Headline, body and glyph for the right-click result. Package names come
  // from pacman/AUR output (already length-capped by parse()); the daemon
  // escapes the body, and every value goes over D-Bus as its own argument.
  function notificationContent() {
    if (errorMessage !== "") {
      var details = [(archError || aurError || errorMessage).slice(0, 200)]
      if (visiblePluginCount) details.push(strings.t("plugins.available"))
      if (themeCount) details.push(strings.t("themes.available"))
      if (pluginsIncomplete) details.push(strings.t("plugins.incomplete"))
      return { glyph: "\u{F05D6}", urgency: "normal", install: false,
               headline: total ? strings.t("ui.check.incomplete") : strings.t("notice.checkFailed"),
               body: details.join("\n") }
    }
    var lines = []
    if (total === 0 && incomplete) {
      if (archFailed) lines.push(strings.t("error.arch"))
      if (aurFailed) lines.push(strings.t("ui.aur.check.failed"))
      if (pluginsIncomplete) lines.push(strings.t("plugins.incomplete"))
      return { glyph: "\u{F05D6}", urgency: "normal", install: false,
               headline: strings.t("ui.check.incomplete"), body: lines.join("\n") }
    }
    if (total === 0) {
      var quip = upToDateQuips[Math.floor(Math.random() * upToDateQuips.length)]
      lines.push(quip[1])
      return { glyph: "\u{F05E1}", urgency: "low", install: false,
               headline: quip[0], body: lines.join("\n") }
    }

    // Line one names what's waiting (versions live in the flyout; dev
    // builds' are too long for a card). Line two splits mixed results by
    // source. Only take the first three names instead of mapping everything.
    var names = []
    for (var i = 0; i < updates.length && names.length < 3; i++) names.push(updates[i].name)
    var shown = names.join(", ")
    var extra = updates.length - names.length
    if (extra > 0) shown = strings.tn("notice.more", extra).arg(Commons.I18n.formatNumber(extra)).arg(shown)
    if (shown) lines.push(shown)
    var parts = []
    var srcs = ["omarchy", "arch", "aur"]
    for (var k = 0; k < srcs.length; k++) {
      var n = count(srcs[k])
      if (n > 0) parts.push(sourceLabel(srcs[k]) + " " + Commons.I18n.formatNumber(n))
    }
    if (visiblePluginCount > 0) parts.push(strings.t("plugins.available"))
    if (themeCount > 0) parts.push(strings.t("themes.available"))
    if (systemTotal && parts.length > 1) lines.push(parts.join("  ·  "))
    if (rebootNeeded) lines.push(strings.t("ui.restart.needed.after.installing"))
    if (archFailed || aurFailed) lines.push(strings.t("notice.failed").arg(archFailed ? "Arch" : "AUR"))

    if (pluginsIncomplete) lines.push(strings.t("plugins.incomplete"))

    var headline = !systemTotal ? parts.join(" · ")
        : parts.length > 1 ? strings.tn("tooltip.updates", systemTotal).arg(Commons.I18n.formatNumber(systemTotal))
        : strings.tn("notice.source", systemTotal).arg(Commons.I18n.formatNumber(systemTotal)).arg(sourceLabel(updates[0].source))
    return { glyph: "\u{F03D5}", urgency: "low", install: systemTotal > 0, stack: true,
             headline: headline, body: lines.join("\n") }
  }
  // [headline, body] for the up-to-date card.
  readonly property var upToDateQuips: [
    [strings.t("ui.nothing.to.update"), strings.t("quip.pacman")],
    [strings.t("quip.current"), strings.t("quip.grass")],
    [strings.t("ui.all.caught.up"), strings.t("quip.aur")],
    [strings.t("ui.fresh.as.it.gets"), strings.t("quip.packages")],
    [strings.t("ui.zero.updates"), strings.t("quip.arch")],
    [strings.t("ui.nothing.new"), strings.t("quip.mirrors")],
    [strings.t("ui.up.to.date"), strings.t("quip.enjoy")]
  ]
  property bool pluginCheckFailed: false
  readonly property bool pluginsIncomplete: pluginCheckFailed || pluginErrors.length > 0
  readonly property bool incomplete: aurFailed || archFailed || pluginsIncomplete

  // Wait for the live bar, initial cache and full internet access. The bar
  // injects settings just after attaching, so defer the decision one turn.
  Process {
    id: bootClaim
    command: [root.backendPath("claim-boot-check")]
    property bool requested: false
    property bool granted: false
    readonly property bool ready: !!root.bar && root.setting("checkOnBoot", true)
      && Networking.connectivity === NetworkConnectivity.Full
      && root.pluginStateSeen && !root.pluginBusy && !root.reviewing
      && !root.checking && !root.pluginChecking
    onReadyChanged: if (ready && (!requested || granted)) Qt.callLater(requestCheck)
    function requestCheck() {
      if (!ready) return
      if (granted) {
        granted = false
        root.check()
      } else if (!requested) {
        requested = true
        running = true
      }
    }
    onExited: function(code) {
      // A manual check started in the meantime also satisfies this request.
      if (code !== 0 || root.checking || root.pluginChecking) return
      granted = true
      requestCheck()
    }
  }

  function check() {
    checkPlugins()
    if (checking || checkProc.running) return
    systemExit = null
    systemOutput = null
    systemCheckFailed = false
    archDone = false
    aurDone = false
    sysScanned = 0
    checking = true
    checkProc.running = true
  }

  readonly property var sourceRank: ({ omarchy: 0, arch: 1, aur: 2 })
  // Output is untrusted: cap the count and field lengths, and every Text
  // below is PlainText.
  function parse(raw) {
    var keys = [], byKey = Object.create(null), rank = sourceRank
    var lines = String(raw).split("\n")
    var aurBad = false, archBad = false
    for (var i = 0; i < lines.length; i++) {
      var f = lines[i].split("\t")
      if (f.length >= 2 && f[0] === "error") {
        var why = (f[2] || "").slice(0, 120)
        if (f[1] === "aur") { aurBad = true; aurError = why }
        else if (f[1] === "arch") { archBad = true; archError = why }
        continue
      }
      if (keys.length >= 2000 || f.length !== 4 || (f[0] !== "arch" && f[0] !== "omarchy" && f[0] !== "aur")) continue
      var name = f[1].slice(0, 100)
      // Prefix with the source rank so the native string sort can order
      // both fields without calling a JS comparator for each comparison.
      var key = rank[f[0]] + "/" + name
      if (!name || byKey[key]) continue
      keys.push(key)
      byKey[key] = { source: f[0], name: name, from: f[2].slice(0, 60), to: f[3].slice(0, 60) }
    }
    aurFailed = aurBad
    archFailed = archBad
    if (!aurBad) aurError = ""
    if (!archBad) archError = ""
    keys.sort()
    // Leave the live list alone when only the timestamp or errors changed.
    var previous = updates, same = previous.length === keys.length
    for (var j = 0; j < keys.length; j++) {
      var row = byKey[keys[j]]
      if (same) {
        var old = previous[j]
        same = row.source === old.source && row.name === old.name
          && row.from === old.from && row.to === old.to
      }
      keys[j] = row
    }
    return same ? previous : keys
  }

  // The saved result of the last check, so a shell reload (which
  // every plugin update causes) doesn't lose it.
  function loadSystemState(raw) {
    if (checking || raw.length > 1048576) return
    var m = String(raw).match(/^checked\t(\d+)$/m)
    const checkedAt = m ? checkedTime(m[1]) : 0
    if (!checkedAt) return
    var rows = parse(raw)
    if (rows !== updates) updates = rows
    systemCheckFailed = archFailed && aurFailed
    checked = true
    lastCheckedMs = checkedAt
    if (updates.length) cachedLogStat.running = true
    nowMs = Date.now()
  }

  function runUpdate() {
    Quickshell.execDetached(["omarchy-launch-floating-terminal-with-presentation", "omarchy-update"])
    root.close()
  }

  // Some themes invert the bar and popup, or supply faint popup text.
  readonly property color surface: Util.alpha(Commons.Color.popups.background, 1)
  function contrast(a, b) {
    const x = Util.luminance(a) + 0.05, y = Util.luminance(b) + 0.05
    return Math.max(x / y, y / x)
  }
  readonly property color foreground: {
    const text = Commons.Color.popups.text
    if (text.a === 1 && contrast(text, surface) >= 4.5) return text
    if (contrast(Commons.Color.foreground, surface) >= 4.5) return Commons.Color.foreground
    const black = Qt.color("black"), white = Qt.color("white")
    const edge = contrast(black, surface) > contrast(white, surface) ? black : white
    return readable(Util.alpha(text, 1), edge, surface)
  }

  // Account for the list fill and alternate row stripe when choosing small
  // text colors. Compute each tint once per palette, outside the delegates.
  readonly property color rowSurface: Util.mix(Util.mix(surface, foreground, 0.03), foreground, 0.025)
  function readable(base, fallback, background) {
    for (let step = 0; step < 10; step++) {
      const tint = step === 0 ? base : Util.mix(base, fallback, step / 10)
      if (contrast(tint, background) >= 4.5 && contrast(tint, surface) >= 4.5) return tint
    }
    return fallback
  }
  function popupTint(value) {
    return readable(typeof value === "string" ? Qt.color(value) : value, foreground, rowSurface)
  }
  readonly property color mutedTint: popupTint(Util.mix(surface, foreground, 0.72))
  readonly property color accentTint: popupTint(Commons.Color.accent)
  readonly property color warningTint: popupTint(Commons.Color.warning)
  readonly property color dangerTint: popupTint(Commons.Color.urgent)
  readonly property color successTint: popupTint(palette.green || Commons.Color.accent)

  // Additional named colors for distinguishing sources come from colors.toml.
  property var palette: ({})
  // Omarchy takes the accent; Arch and AUR each take whichever of their
  // candidate colors stands furthest from the ones already used, so the three
  // stay apart even in themes where e.g. blue or magenta is the accent.
  function hexRgb(h) {
    return [parseInt(h.substr(1, 2), 16), parseInt(h.substr(3, 2), 16), parseInt(h.substr(5, 2), 16)]
  }
  function colorDistance(a, b) {
    var x = hexRgb(a), y = hexRgb(b)
    var rm = (x[0] + y[0]) / 2, dr = x[0] - y[0], dg = x[1] - y[1], db = x[2] - y[2]
    return Math.sqrt((2 + rm / 256) * dr * dr + 4 * dg * dg + (2 + (255 - rm) / 256) * db * db)
  }
  function pickDistinct(candidates, used) {
    var best = "", bestD = -1
    for (var i = 0; i < candidates.length; i++) {
      var c = palette[candidates[i]]
      if (!c) continue
      var d = Infinity
      for (var j = 0; j < used.length; j++) d = Math.min(d, colorDistance(c, used[j]))
      if (d > bestD) { bestD = d; best = c }
    }
    return best
  }
  readonly property var repoColors: {
    var omarchy = String(Commons.Color.accent)
    var used = [omarchy]
    var arch = pickDistinct(["magenta", "blue", "cyan"], used)
    if (arch) used.push(arch)
    var aur = pickDistinct(["green", "yellow", "orange"], used)
    return { omarchy: accentTint, arch: arch ? popupTint(arch) : accentTint,
             aur: aur ? popupTint(aur) : dangerTint }
  }
  function repoColor(src) { return repoColors[src] || accentTint }
  property string paletteRaw: "\u0000"
  function parsePalette(raw) {
    raw = String(raw)
    if (raw === paletteRaw) return
    paletteRaw = raw
    var out = {}
    var lines = raw.split("\n")
    for (var i = 0; i < lines.length; i++) {
      var m = lines[i].match(/^\s*([a-z_]+)\s*=\s*"(#[0-9a-fA-F]{6})"/)
      if (m) out[m[1]] = m[2]
    }
    palette = out
  }
  onOpenedChanged: {
    if (opened) refreshOnOpen.restart()
    else {
      refreshOnOpen.stop()
      reviewRows = []
    }
  }

  FileView {
    id: themeFile
    path: Quickshell.env("HOME") + "/.local/state/omarchy/current/theme/colors.toml"
    printErrors: false
    onLoaded: root.parsePalette(text())
    onLoadFailed: root.parsePalette("")
  }

  function sourceLabel(s) { return s === "aur" ? "AUR" : s === "omarchy" ? "Omarchy" : "Arch" }

  Timer {
    interval: 30000
    repeat: true
    running: root.opened && (root.lastCheckedMs > 0 || root.pluginCheckedMs > 0)
    onTriggered: root.nowMs = Date.now()
  }

  // Process exit and the last stdout chunk can arrive in either order.
  // Clearing the busy flags triggers the notification, so publish results first.
  property var systemExit: null
  property var systemOutput: null
  function finishSystemCheck() {
    if (!checking || systemExit === null || systemOutput === null) return
    var rows = parse(systemOutput)
    systemOutput = null
    systemCheckFailed = systemExit !== 0
    if (systemCheckFailed) {
      updates = []
    } else {
      if (rows !== updates) updates = rows
      checked = true
      lastCheckedMs = Date.now()
      nowMs = lastCheckedMs
    }
    checking = false
  }

  Process {
    id: checkProc
    command: [root.backendPath("check-updates")]
    stdout: StdioCollector {
      waitForEnd: false
      onDataChanged: root.scanSystemProgress(text)
      onStreamFinished: { root.systemOutput = text; root.finishSystemCheck() }
    }
    onExited: function(code) { root.systemExit = code; root.finishSystemCheck() }
  }

  FileView {
    id: systemState
    path: root.systemStatePath
    printErrors: false
    // Another monitor's widget may have won the boot check.
    watchChanges: true
    onFileChanged: reload()
    onLoaded: root.loadSystemState(text())
  }

  Process {
    id: pacmanLogStat
    command: ["stat", "-c", "%Y", "/var/log/pacman.log"]
    stdout: StdioCollector {
      onStreamFinished: {
        var t = Number(String(text).trim()) * 1000
        if (t > root.lastCheckedMs && root.lastCheckedMs > 0 && !root.checking) root.check()
      }
    }
  }

  // Drop updates that are already installed (the shown versions no longer
  // match), using only the local package db: no network, no new check. Runs
  // when pacman's log changes while updates are pending, so the bar icon
  // clears once you've updated, without opening the flyout.
  readonly property bool watchPackages: systemTotal > 0 && !checking
  FileView {
    // Watch metadata only. Never load the entire pacman history.
    path: root.watchPackages ? "/var/log/pacman.log" : ""
    preload: false
    printErrors: false
    watchChanges: true
    onFileChanged: pruneDelay.restart()
  }
  Timer {
    id: pruneDelay
    interval: 1500
    onTriggered: {
      if (!root.watchPackages) return
      if (installedQuery.running) restart()
      else {
        installedExit = null
        installedOutput = null
        installedQuery.running = true
      }
    }
  }
  // A cached list can predate a transaction that happened while the shell was down.
  Process {
    id: cachedLogStat
    command: ["stat", "-c", "%Y", "/var/log/pacman.log"]
    stdout: StdioCollector {
      onStreamFinished: {
        var t = Number(String(text).trim()) * 1000
        if (t > root.lastCheckedMs && root.lastCheckedMs > 0 && !root.checking) pruneDelay.restart()
      }
    }
  }
  property var installedExit: null
  property var installedOutput: null
  function finishInstalledQuery() {
    if (installedExit === null || installedOutput === null) return
    var code = installedExit
    var raw = installedOutput
    installedExit = null
    installedOutput = null
    if (code !== 0 || !root.watchPackages || !raw.trim()) return
    // Record only pending package names so we never allocate a map for the
    // entire local database, and stop scanning once every pending name is seen.
    var needed = Object.create(null)
    var remaining = 0
    for (var k = 0; k < root.updates.length; k++) {
      var pkg = root.updates[k].name
      if (needed[pkg] === undefined) { needed[pkg] = false; remaining++ }
    }
    var installed = Object.create(null)
    for (var pos = 0; pos < raw.length && remaining > 0;) {
      var nl = raw.indexOf("\n", pos)
      var end = nl < 0 ? raw.length : nl
      var sp = raw.indexOf(" ", pos)
      if (sp > pos && sp < end) {
        var name = raw.slice(pos, sp)
        if (needed[name] === false) {
          installed[name] = raw.slice(sp + 1, end)
          needed[name] = true
          remaining--
        }
      }
      if (nl < 0) break
      pos = nl + 1
    }
    var still = root.updates.filter(function(u) { return installed[u.name] === u.from })
    if (still.length !== root.updates.length) root.updates = still
  }
  Process {
    id: installedQuery
    command: ["pacman", "-Q"]
    stdout: StdioCollector {
      onStreamFinished: { root.installedOutput = text; root.finishInstalledQuery() }
    }
    onExited: function(code) { root.installedExit = code; root.finishInstalledQuery() }
  }

  // check-plugins --recover: turns a stale "updating" into "failed" when no
  // update is actually running.
  Process {
    id: recoverProc
    command: [root.backendPath("check-plugins"), "--recover"]
    stdout: StdioCollector {
      onStreamFinished: if (String(text).indexOf("recovered") >= 0) pluginState.reload()
    }
  }

  FileView {
    id: pluginState
    path: root.pluginStatePath
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: root.parsePlugins(text())
    onLoadFailed: root.parsePlugins("")
  }

  // The update script replaces the file with mv, which a watch can miss, so
  // poll as well while an update is running.
  Timer {
    interval: 1000
    repeat: true
    running: root.pluginBusy
    property int ticks: 0
    onRunningChanged: ticks = 0
    onTriggered: {
      pluginState.reload()
      if (++ticks % 5 === 0) root.recoverPlugins()
    }
  }

  property var pluginExit: null
  property var pluginOutput: null
  function finishPluginCheck() {
    if (!pluginChecking || pluginExit === null || pluginOutput === null) return
    var start = pluginOutput.search(/^checked\t\d+$/m)
    pluginCheckFailed = pluginExit !== 0 || start < 0
    if (!pluginCheckFailed) {
      // The file watcher can deliver this snapshot before the process exits.
      // Validate it even then, so resetting the exit status cannot hide bad rows.
      pluginStateRaw = "\u0000"
      parsePlugins(pluginOutput.slice(start))
    }
    pluginOutput = null
    pluginChecking = false
    pluginState.reload()
    if (pluginRecoverPending) { pluginRecoverPending = false; recoverPlugins() }
  }

  Process {
    id: checkPluginsProc
    command: [root.backendPath("check-plugins")]
    stdout: StdioCollector {
      waitForEnd: false
      onDataChanged: root.scanPluginProgress(text)
      onStreamFinished: { root.pluginOutput = text; root.finishPluginCheck() }
    }
    onExited: function(code) { root.pluginExit = code; root.finishPluginCheck() }
  }

  // Retain the view after its first use. KeyboardPanel manages keyboard focus.
  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.hostWidget || root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(480))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      implicitHeight: root.reviewing ? review.implicitHeight : content.implicitHeight
      onCloseRequested: { if (root.reviewing) root.reviewRows = []; else root.close() }
      onMoveRequested: function(dx, dy) { if (review.item && dy) review.item.scroll(dy) }
      onTabRequested: function(direction) { root.switchPanel(direction) }
      // r: check · 1/2/3: filter by Omarchy/Arch/AUR · 0: show all
      onTextKey: function(t, modifiers) {
        if (root.reviewing) return
        if (modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return
        if (t === "r" || t === "R") { if (!root.checking && !root.pluginChecking) root.check() }
        else if (content.item) content.item.filterKey(t)
      }

      Loader {
        id: review
        width: parent.width
        active: root.reviewing
        height: Math.min(implicitHeight, keyCatcher.height)
        sourceComponent: PluginReview {
          ctl: root
          onCancelled: root.reviewRows = []
          onAccepted: approvals => root.installApproved(approvals)
        }
      }

      Loader {
        id: content
        visible: !root.reviewing
        width: parent.width
        // Incubate on hover. A direct open finishes any pending load immediately.
        asynchronous: !root.opened
        sourceComponent: UpdatesView { ctl: root }
      }
    }
  }
}
