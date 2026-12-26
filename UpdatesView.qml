import QtQuick
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// The flyout's content. All state and actions live on `ctl` (Panel.qml), so
// this view can also be rendered on its own with mock data.
Column {
  id: view
  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  property var ctl: null

  // One clock drives the loading bar and every skeleton's shimmer. They all
  // span the view's full width, so sharing x makes them move as one band.
  property real sweepPhase: 0
  readonly property real sweepWidth: width * 0.35
  readonly property real sweepX: -sweepWidth + sweepPhase * (width + sweepWidth)
  NumberAnimation on sweepPhase {
    running: view.live && !Style.reduceMotion
      && (view.phase === "checking" || (!!view.ctl && view.ctl.pluginChecking))
    from: 0
    to: 1
    duration: Style.duration(1200)
    easing.type: Easing.Linear
    loops: Animation.Infinite
    onRunningChanged: if (!running) view.sweepPhase = 0
  }
  // The flyout's window hides rather than unloading this view, so `visible`
  // stays true while closed; gate looping animations on this instead.
  readonly property bool live: visible && !!ctl && ctl.opened === true
  // Computed once per tick of the controller's clock, not twice per render.
  readonly property string ago: ctl ? ctl.agoText() : ""
  property string filter: "all"
  property bool showLocal: false
  // Plugins with local changes are hidden unless asked for.
  readonly property var shownPlugins: !ctl ? []
    : showLocal ? ctl.pluginUpdates
    : ctl.pluginUpdates.filter(function(p) { return !ctl.isLocal(p) })

  readonly property color fg: ctl ? ctl.foreground : Commons.Color.foreground
  readonly property color muted: Util.alpha(fg, 0.72)
  readonly property color urgent: Commons.Color.urgent
  readonly property color warn: Commons.Color.warning
  // Failures read as red, distinct from the yellow AUR/warning tones.
  readonly property color danger: ctl ? ctl.paletteColor("red", urgent) : urgent
  readonly property color pluginTint: ctl ? ctl.paletteColor("cyan", Commons.Color.accent) : Commons.Color.accent

  // Index in `to` where it starts to differ from `from`, backed up to the
  // start of that segment so "1.2.10" vs "1.2.9" highlights "10".
  function splitAt(from, to) {
    var a = String(from), b = String(to), i = 0
    while (i < a.length && i < b.length && a[i] === b[i]) i++
    while (i > 0) {
      var c = b.charCodeAt(i - 1)
      if (!((c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122))) break
      i--
    }
    return i
  }

  // `old → new`, with the changed part of `new` in the row's tint. Shared by
  // the package and plugin lists so both read the same.
  component VersionPair: Row {
    id: pair
    property string from: ""
    property string to: ""
    property color tint: view.fg
    // Reserve room for the name. Short versions donate space to the other
    // side, and the changed suffix takes priority over a long shared prefix.
    required property real maxWidth
    readonly property real budget: Math.max(0, maxWidth - arrow.implicitWidth - 2 * spacing)
    readonly property int split: view.splitAt(from, to)
    spacing: Style.space(5)
    Text {
      id: oldVersion
      width: Math.min(implicitWidth, Math.max(oldShare, pair.budget - prefix.implicitWidth - change.implicitWidth))
      readonly property real oldShare: Math.floor(pair.budget * 0.45)
      elide: Text.ElideLeft
      textFormat: Text.PlainText
      text: pair.from
      color: view.muted
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
    Text {
      textFormat: Text.PlainText
      id: arrow
      text: Commons.I18n.rightToLeft ? "󰁍" : "󰁔"
      color: Util.alpha(pair.tint, 0.7)
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
    Row {
      // Keep the common prefix and changed suffix in version order.
      LayoutMirroring.enabled: false
      Text {
        textFormat: Text.PlainText
        id: prefix
        width: Math.min(implicitWidth, Math.max(0, pair.budget - oldVersion.width - change.width))
        elide: Text.ElideLeft
        text: pair.to.slice(0, pair.split)
        color: Util.alpha(view.fg, 0.75)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
      Text {
        id: change
        width: Math.min(implicitWidth, pair.budget - oldVersion.width)
        elide: Text.ElideMiddle
        textFormat: Text.PlainText
        text: pair.to.slice(pair.split)
        color: pair.tint
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.bold: true
      }
    }
  }

  // Placeholder rows with a light sweeping across, shown while results load.
  component Skeleton: Rectangle {
    id: skel
    property int rows: 3
    width: parent ? parent.width : 0
    height: rows * Style.space(30) + Style.space(8)
    radius: view.radius
    color: Util.alpha(view.fg, 0.03)
    border.width: 1
    border.color: Util.alpha(view.fg, 0.08)
    clip: true

    readonly property var nameWidths: [0.32, 0.22, 0.4, 0.27, 0.35]
    readonly property var versionWidths: [0.24, 0.3, 0.2, 0.28, 0.22]

    Column {
      x: Style.space(4)
      y: Style.space(4)
      width: parent.width - Style.space(8)
      Repeater {
        model: skel.rows
        Item {
          required property int index
          width: parent.width
          height: Style.space(30)
          Rectangle {
            id: skelStrip
            x: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(3)
            height: Style.space(14)
            radius: width / 2
            color: Util.alpha(view.fg, 0.1)
          }
          Rectangle {
            anchors.left: skelStrip.right
            anchors.leftMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width * skel.nameWidths[index % 5]
            height: Style.space(8)
            radius: height / 2
            color: Util.alpha(view.fg, 0.08)
          }
          Rectangle {
            anchors.right: parent.right
            anchors.rightMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width * skel.versionWidths[index % 5]
            height: Style.space(6)
            radius: height / 2
            color: Util.alpha(view.fg, 0.06)
          }
        }
      }
    }

    Rectangle {
      id: shimmer
      x: view.sweepX
      width: view.sweepWidth
      height: parent.height
      gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0.0; color: "transparent" }
        GradientStop { position: 0.5; color: Util.alpha(view.fg, 0.06) }
        GradientStop { position: 1.0; color: "transparent" }
      }
    }
  }

  // A source in the checking hero: a pulsing dot until it finishes, then a tick.
  component SourceChip: Row {
    id: chip
    property string label: ""
    property bool done: false
    property color tint: view.fg
    spacing: Style.space(5)
    Item {
      anchors.verticalCenter: parent.verticalCenter
      width: tick.implicitWidth
      height: tick.implicitHeight
      Rectangle {
        id: pulseDot
        anchors.centerIn: parent
        visible: !chip.done
        width: Style.space(6)
        height: width
        radius: width / 2
        color: chip.tint
        SequentialAnimation on opacity {
          running: pulseDot.visible && view.live && !Style.reduceMotion
          loops: Animation.Infinite
          onRunningChanged: if (!running) pulseDot.opacity = 1
          NumberAnimation { to: 0.25; duration: Style.duration(240); easing.type: Easing.OutCubic }
          NumberAnimation { to: 1; duration: Style.duration(240); easing.type: Easing.OutCubic }
        }
      }
      Text {
        id: tick
        anchors.centerIn: parent
        // Hide the previous check's tick immediately when the dot returns.
        visible: chip.done
        opacity: chip.done ? 1 : 0
        scale: chip.done ? 1 : 0.95
        Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
        textFormat: Text.PlainText
        text: "󰄬"
        color: chip.tint
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
    }
    Text {
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: chip.label
      color: chip.done ? view.fg : view.muted
      Behavior on color { ColorAnimation { duration: Style.duration(180) } }
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
  }

  // One-line notice: glyph and caption, no box.
  component NoticeLine: Row {
    id: line
    property string glyph: "󰀪"
    property string message: ""
    property color tone: view.warn
    width: parent ? parent.width : 0
    spacing: Style.space(6)
    Text {
      id: lineGlyph
      textFormat: Text.PlainText
      text: line.glyph
      color: line.tone
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
    Text {
      width: parent.width - lineGlyph.width - parent.spacing
      textFormat: Text.PlainText
      elide: Text.ElideRight
      text: line.message
      color: line.tone
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
  }

  // Tinted notice box, for the system check failing outright.
  component Notice: Rectangle {
    id: notice
    property string message: ""
    property color tone: view.danger
    width: parent ? parent.width : 0
    height: noticeRow.implicitHeight + Style.space(12)
    radius: view.radius
    color: Util.alpha(tone, 0.1)
    border.width: 1
    border.color: Util.alpha(tone, 0.35)
    Row {
      id: noticeRow
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.margins: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(8)
      Text {
        id: noticeGlyph
        textFormat: Text.PlainText
        text: "󰀪"
        color: notice.tone
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
      Text {
        width: parent.width - noticeGlyph.width - parent.spacing
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        text: notice.message
        color: notice.tone
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
    }
  }
  // Fades a list edge that has more rows beyond it, so it's clear it
  // scrolls: the bottom edge by default, the top one with atTop.
  component ScrollFade: Rectangle {
    id: fade
    property Flickable flick: null
    property bool atTop: false
    readonly property bool more: !!flick && (atTop ? flick.contentY > 1
      : flick.contentHeight > flick.height + 1
        && flick.contentY + flick.height < flick.contentHeight - 1)
    x: flick ? flick.x : 0
    y: flick ? (atTop ? flick.y : flick.y + flick.height - height) : 0
    width: flick ? flick.width : 0
    height: Style.space(24)
    opacity: more ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }
    gradient: Gradient {
      GradientStop { position: 0.0; color: fade.atTop ? Commons.Color.popups.background : "transparent" }
      GradientStop { position: 1.0; color: fade.atTop ? "transparent" : Commons.Color.popups.background }
    }
  }

  readonly property int radius: Math.min(Style.cornerRadius, Style.space(8))
  readonly property int total: ctl ? ctl.systemTotal : 0
  readonly property bool partial: ctl ? (ctl.aurFailed || ctl.archFailed) : false

  // "idle" | "checking" | "error" | "clean" | "pending"
  readonly property string phase: !ctl ? "idle"
    : ctl.checking ? "checking"
    : ctl.errorMessage !== "" ? "error"
    : !ctl.checked ? "idle"
    : total === 0 ? "clean" : "pending"

  readonly property color phaseColor: phase === "pending" ? Commons.Color.accent
    : phase === "clean" ? (ctl ? ctl.paletteColor("green", Commons.Color.accent) : Commons.Color.accent)
    : phase === "error" ? danger
    : phase === "checking" ? Commons.Color.accent
    : muted

  readonly property var shown: {
    if (!ctl) return []
    if (filter === "all") return ctl.updates
    var f = filter
    return ctl.updates.filter(function(u) { return u.source === f })
  }

  // The lists use keyed ListModels rather than the arrays themselves, so a
  // re-check or filter change only adds/removes the rows that changed and
  // those rows can animate. Rows look their data up by key; the maps keep
  // entries of removed rows so they still render while fading out.
  property var pkgMap: ({})
  property var pluginMap: ({})
  ListModel { id: pkgModel }
  ListModel { id: pluginModel }

  function pkgKey(u) { return u.source + "/" + u.name }
  function modelKeys(model) {
    var keys = []
    for (var i = 0; i < model.count; i++) keys.push(model.get(i).key)
    return keys
  }
  // Reorders `model` to `keys` with the fewest removes/inserts/moves.
  // `cur` (the model's current keys) may be passed in by callers that
  // already listed them for rowMap(), so each key list is walked once.
  function syncModel(model, keys, curKeys) {
    var cur = curKeys || modelKeys(model)
    if (cur.length === keys.length) {
      var same = true
      for (var s = 0; s < cur.length; s++) {
        if (cur[s] !== keys[s]) { same = false; break }
      }
      if (same) return
    }
    var want = Object.create(null)
    for (var w = 0; w < keys.length; w++) want[keys[w]] = true
    // Filtering usually removes whole repo sections. Notify ListView once
    // per contiguous range instead of once per package.
    for (var end = cur.length; end > 0;) {
      if (want[cur[end - 1]]) { end--; continue }
      var start = end - 1
      while (start > 0 && !want[cur[start - 1]]) start--
      model.remove(start, end - start)
      cur.splice(start, end - start)
      end = start
    }
    if (keys.length === 0) return
    // Track remaining keys so new rows skip indexOf() and contiguous runs
    // insert in a single model notification.
    var inCur = Object.create(null)
    for (var c = 0; c < cur.length; c++) inCur[cur[c]] = true
    for (var j = 0; j < keys.length;) {
      if (j < cur.length && cur[j] === keys[j]) { j++; continue }
      if (!inCur[keys[j]]) {
        var batch = [], batchKeys = []
        while (j + batch.length < keys.length && !inCur[keys[j + batch.length]]) {
          var k = keys[j + batch.length]
          inCur[k] = true
          batch.push({ key: k })
          batchKeys.push(k)
        }
        if (j === cur.length) {
          model.append(batch)
          if (j + batch.length === keys.length) break
          cur = cur.concat(batchKeys)
        } else {
          model.insert(j, batch)
          cur = cur.slice(0, j).concat(batchKeys, cur.slice(j))
        }
        j += batch.length
        continue
      }
      var at = cur.indexOf(keys[j], j)
      model.move(at, j, 1)
      cur.splice(at, 1)
      cur.splice(j, 0, keys[j])
      j++
    }
  }
  // Lookup for the rows: the new items, plus old entries for rows that are
  // about to be removed so they still render while fading out.
  function rowMap(oldMap, model, items, keyOf, curKeys) {
    var m = Object.create(null)
    var cur = curKeys || modelKeys(model)
    for (var i = 0; i < cur.length; i++) if (oldMap[cur[i]]) m[cur[i]] = oldMap[cur[i]]
    for (var j = 0; j < items.length; j++) m[keyOf(items[j])] = items[j]
    return m
  }
  function pluginKey(p) { return p.theme ? "theme:" + p.id : p.id }
  function syncPkgs() {
    var cur = modelKeys(pkgModel)
    pkgMap = rowMap(pkgMap, pkgModel, shown, pkgKey, cur)
    syncModel(pkgModel, shown.map(pkgKey), cur)
  }
  function syncPlugins() {
    // Every plugin, not just the shown ones, so a status change re-renders its row.
    var cur = modelKeys(pluginModel)
    pluginMap = rowMap(pluginMap, pluginModel, ctl ? ctl.pluginUpdates : [], pluginKey, cur)
    syncModel(pluginModel, shownPlugins.map(pluginKey), cur)
  }
  onShownChanged: {
    // Fall back to "all" when the chosen repo has nothing left in it.
    if (filter !== "all" && shown.length === 0 && ctl && ctl.updates.length > 0) { filter = "all"; return }
    syncPkgs()
  }
  onShownPluginsChanged: syncPlugins()
  Component.onCompleted: { syncPkgs(); syncPlugins() }

  // Sections fade in as they appear, and the ones below slide to make room.
  add: Transition {
    NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Style.duration(180); easing.type: Easing.OutCubic }
  }
  move: Transition {
    // Follow KeyboardPanel's height animation as the placeholders appear.
    NumberAnimation { property: "y"; duration: Style.duration(200); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    NumberAnimation { property: "opacity"; to: 1; duration: Style.duration(180); easing.type: Easing.OutCubic }
  }

  // Keyboard filter (Panel.qml): 1/2/3 pick a repo, 0 shows all.
  function filterKey(t) {
    if (!ctl || phase !== "pending") return
    var src = { "1": "omarchy", "2": "arch", "3": "aur" }[t]
    if (t === "0") filter = "all"
    else if (src && ctl.count(src) > 0) filter = filter === src ? "all" : src
  }

  width: parent ? parent.width : 0
  spacing: Style.space(12)

  // ── Header ────────────────────────────────────────────────────────────
  Item {
    width: parent.width
    height: Math.max(headerText.implicitHeight, refreshButton.implicitHeight)

    Column {
      id: headerText
      anchors.left: parent.left
      anchors.right: refreshButton.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(1)

      Text {
        textFormat: Text.PlainText
        text: strings.t("ui.updates.heading")
        color: view.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.bold: true
        font.letterSpacing: Style.space(1.5)
      }
      Text {
        width: parent.width
        textFormat: Text.PlainText
        elide: Text.ElideRight
        // The checking hero already lists the sources, so keep the last check
        // time here while a new one runs.
        text: view.ago !== "" ? view.ago : strings.t("ui.arch.omarchy.aur.plugins")
        color: view.fg
        opacity: 0.7
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
    }

    Button {
      id: refreshButton
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      bordered: true
      iconText: "󰑐"
      // Keep the label and spinner in place through the press animation.
      readonly property bool busy: view.phase === "checking" || (!!view.ctl && view.ctl.pluginChecking)
      iconSpinning: busy && view.live
      text: strings.t("ui.check")
      Accessible.name: busy ? strings.t("ui.checking") : text
      enabled: !busy
      onClicked: if (view.ctl) view.ctl.check()
    }
  }

  // ── Hero ──────────────────────────────────────────────────────────────
  // Pending: a big count beside a per-repo breakdown that doubles as the
  // list filter. Every other state: one glyph and two lines, no chrome.
  Item {
    id: hero
    width: parent.width
    height: view.phase === "pending" ? pendingHero.implicitHeight : statusHero.implicitHeight

    // Status line for idle / checking / clean / error.
    Row {
      id: statusHero
      opacity: view.phase !== "pending" ? 1 : 0
      visible: opacity > 0
      Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
      width: parent.width
      spacing: Style.space(12)

      // Before the first check this is the bar's layers icon; afterwards a
      // glyph for the result.
      Item {
        id: statusIconBox
        anchors.verticalCenter: parent.verticalCenter
        width: statusGlyph.implicitWidth
        height: statusGlyph.implicitHeight

        // Same drawing as the bar icon; while checking it pulses the same way.
        StackIcon {
          // Pulses only while the flyout is actually on screen; hidden
          // animations would just tick in the unmapped window.
          active: view.live && (view.phase === "idle" || view.phase === "checking")
          visible: view.phase === "idle" || view.phase === "checking"
          readonly property real size: statusGlyph.font.pixelSize * 1.04
          x: (parent.width - size) / 2
          y: (parent.height - size) / 2
          scale: size / 24
          transformOrigin: Item.TopLeft
          color: view.phaseColor
          checking: view.phase === "checking"
          archDone: !!view.ctl && view.ctl.archDone
          aurDone: !!view.ctl && view.ctl.aurDone
        }

        // Result glyph; also sizes the box, so it keeps a glyph when hidden.
        Text {
          id: statusGlyph
          visible: view.phase === "clean" || view.phase === "error"
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: view.phase === "error" ? "󰗖" : "󰗡"
          color: view.phaseColor
          Behavior on color { ColorAnimation { duration: Style.duration(180) } }
          font.family: Style.font.family
          font.pixelSize: Style.font.display
        }
      }

      Column {
        width: parent.width - statusIconBox.width - parent.spacing
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(2)
        Text {
          width: parent.width
          textFormat: Text.PlainText
          elide: Text.ElideRight
          text: view.phase === "clean" ? (view.partial ? strings.t("ui.nothing.found") : strings.t("ui.all.caught.up"))
            : view.phase === "error" ? strings.t("ui.check.failed")
            : view.phase === "checking" ? strings.t("ui.checking.progress")
            : strings.t("ui.not.checked.yet")
          color: view.fg
          font.family: Style.font.family
          font.pixelSize: Style.font.heading
          font.bold: true
        }
        // Each source ticks off as its check finishes.
        Row {
          visible: view.phase === "checking"
          spacing: Style.space(12)
          SourceChip {
            label: "Arch"
            done: !!view.ctl && view.ctl.archDone
            tint: view.ctl ? view.ctl.repoColor("arch") : view.fg
          }
          SourceChip {
            label: "Omarchy"
            done: !!view.ctl && view.ctl.archDone
            tint: view.ctl ? view.ctl.repoColor("omarchy") : view.fg
          }
          SourceChip {
            label: "AUR"
            done: !!view.ctl && view.ctl.aurDone
            tint: view.ctl ? view.ctl.repoColor("aur") : view.fg
          }
          SourceChip {
            label: !view.ctl || !view.ctl.pluginChecking || view.ctl.pluginFetchTotal === 0 ? strings.t("ui.plugins")
              : strings.t("plugins.progress").arg(Commons.I18n.formatNumber(view.ctl.pluginFetchDone)).arg(Commons.I18n.formatNumber(view.ctl.pluginFetchTotal))
            done: !!view.ctl && !view.ctl.pluginChecking
            tint: view.pluginTint
          }
        }
        Text {
          width: parent.width
          visible: view.phase !== "checking"
          textFormat: Text.PlainText
          wrapMode: Text.Wrap
          text: view.phase === "clean" ? (view.partial ? strings.t("system.partial") : strings.t("system.clean"))
            : view.phase === "error" ? (!view.ctl ? "" : view.ctl.archError || view.ctl.aurError || view.ctl.errorMessage)
            : strings.t("system.checkHint")
          color: view.muted
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }
    }

    // Count + breakdown for pending updates.
    Item {
      id: pendingHero
      opacity: view.phase === "pending" ? 1 : 0
      visible: opacity > 0
      Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
      width: parent.width
      implicitHeight: Math.max(countBlock.implicitHeight, legend.implicitHeight)

      Column {
        id: countBlock
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: 0

        // Scrambles through random digits and settles left to right on the
        // real count (about 0.6s) whenever the count appears or changes.
        Text {
          id: bigCount
          readonly property string target: Commons.I18n.formatNumber(view.total)
          readonly property bool live: view.live && view.phase === "pending"
          property string shown: target
          property int tick: 0
          readonly property int ticks: 14

          function scramble() {
            if (Style.reduceMotion || !live) { scrambleTimer.stop(); shown = target; return }
            tick = 0
            scrambleTimer.restart()
            step()
          }
          function step() {
            var digits = String(view.total).length
            var lo = Math.pow(10, digits - 1), hi = Math.pow(10, digits) - 1
            var noise = Commons.I18n.formatNumber(lo + Math.floor(Math.random() * (hi - lo + 1)))
            if (noise.length !== target.length) { shown = target; return }
            // First third is pure noise, then digits lock in from the left.
            var settled = Math.floor(Math.max(0, tick - ticks / 3) / (ticks * 2 / 3) * target.length)
            shown = target.slice(0, settled) + noise.slice(settled)
          }

          onTargetChanged: scramble()
          onLiveChanged: {
            if (live) scramble()
            else { scrambleTimer.stop(); shown = target }
          }

          Timer {
            id: scrambleTimer
            interval: 45
            repeat: true
            onTriggered: {
              bigCount.tick++
              if (bigCount.tick >= bigCount.ticks) { stop(); bigCount.shown = bigCount.target }
              else bigCount.step()
            }
          }

          textFormat: Text.PlainText
          text: shown
          color: view.fg
          font.family: Style.font.family
          font.pixelSize: Math.round(Style.font.displayLarge * 1.6)
          font.weight: Font.ExtraBold
          font.letterSpacing: -Style.space(3)
          lineHeight: 0.9
        }
        Text {
          textFormat: Text.PlainText
          text: strings.tn("system.pending", view.total)
          color: view.muted
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: Style.space(1.5)
        }
      }

      // Per-repo breakdown; click a row to filter the list, again to clear.
      Column {
        id: legend
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(150)
        spacing: Style.space(2)

        Repeater {
          model: ["omarchy", "arch", "aur"]

          Rectangle {
            id: legendRow
            required property string modelData
            readonly property int n: view.ctl ? view.ctl.count(modelData) : 0
            readonly property color tint: view.ctl ? view.ctl.repoColor(modelData) : view.fg
            readonly property bool selected: view.filter === modelData
            readonly property bool dimmed: view.filter !== "all" && !selected
            width: legend.width
            height: Style.space(22)
            radius: view.radius
            color: selected ? Util.alpha(tint, 0.14) : legendMouse.containsMouse && n > 0 ? Util.alpha(tint, 0.07) : "transparent"
            opacity: n === 0 ? 0.35 : dimmed ? 0.45 : 1
            Behavior on color { ColorAnimation { duration: Style.duration(120) } }
            Behavior on opacity { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }

            Rectangle {
              id: dot
              anchors.left: parent.left
              anchors.leftMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(7)
              height: width
              radius: width / 2
              color: legendRow.tint
            }
            Text {
              anchors.left: dot.right
              anchors.leftMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: view.ctl ? view.ctl.sourceLabel(legendRow.modelData) : ""
              color: view.fg
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: legendRow.selected
            }
            Text {
              anchors.right: parent.right
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: Commons.I18n.formatNumber(legendRow.n)
              color: legendRow.tint
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }

            MouseArea {
              id: legendMouse
              anchors.fill: parent
              enabled: legendRow.n > 0
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: view.filter = legendRow.selected ? "all" : legendRow.modelData
            }
          }
        }
      }
    }
  }

  // Indeterminate progress while checking; the repo split otherwise.
  Item {
    width: parent.width
    height: Style.space(3)
    visible: view.phase === "checking" || view.phase === "pending"
    clip: true

    Rectangle {
      anchors.fill: parent
      radius: height / 2
      color: Util.alpha(view.fg, 0.08)
    }

    Rectangle {
      id: sweep
      visible: view.phase === "checking"
      x: view.sweepX
      width: view.sweepWidth
      height: parent.height
      radius: height / 2
      color: Commons.Color.accent
    }

    // Segments fill the bar exactly: a small repo keeps a minimum width that
    // comes out of the largest one, and the gaps only sit between segments.
    Item {
      id: split
      visible: view.phase === "pending"
      anchors.fill: parent
      readonly property real gap: Style.space(2)
      readonly property var segments: {
        var srcs = ["omarchy", "arch", "aur"], present = []
        for (var i = 0; i < srcs.length; i++) {
          var n = view.ctl ? view.ctl.count(srcs[i]) : 0
          if (n > 0) present.push({ src: srcs[i], n: n })
        }
        var avail = width - gap * Math.max(0, present.length - 1), minW = Style.space(4)
        var total = 0, big = 0
        for (var j = 0; j < present.length; j++) total += present[j].n
        for (var k = 0; k < present.length; k++) {
          present[k].w = total > 0 ? Math.max(minW, avail * present[k].n / total) : 0
          if (present[k].w > present[big].w) big = k
        }
        var sum = 0
        for (var m = 0; m < present.length; m++) sum += present[m].w
        if (present.length) present[big].w -= sum - avail
        var out = {}, x = 0
        for (var q = 0; q < present.length; q++) {
          out[present[q].src] = { x: x, w: present[q].w }
          x += present[q].w + gap
        }
        return out
      }
      Repeater {
        model: ["omarchy", "arch", "aur"]
        Rectangle {
          required property string modelData
          readonly property var seg: split.segments[modelData] || null
          visible: !!seg
          x: !seg ? 0 : LayoutMirroring.enabled ? parent.width - seg.x - seg.w : seg.x
          width: seg ? seg.w : 0
          height: parent.height
          radius: height / 2
          color: view.ctl ? view.ctl.repoColor(modelData) : view.fg
          opacity: view.filter === "all" || view.filter === modelData ? 1 : 0.3
          Behavior on x { NumberAnimation { duration: Style.duration(240); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
          Behavior on width { NumberAnimation { duration: Style.duration(240); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
          Behavior on opacity { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }
        }
      }
    }
  }

  NoticeLine {
    visible: view.phase === "pending" && !!view.ctl && view.ctl.rebootNeeded
    glyph: "󰜉"
    message: strings.t("system.reboot")
  }

  // ── Warnings ──────────────────────────────────────────────────────────
  Notice {
    visible: !!view.ctl && view.ctl.checked && view.partial && view.phase !== "checking" && view.phase !== "error"
    message: !view.ctl ? ""
      : view.ctl.aurFailed && view.ctl.archFailed ? strings.t("error.both")
      : view.ctl.aurFailed ? strings.t("notice.aurHidden")
        + (view.ctl.aurError ? "\n" + view.ctl.aurError : "")
      : strings.t("notice.archHidden")
        + (view.ctl.archError ? "\n" + view.ctl.archError : "")
  }

  Skeleton {
    visible: view.phase === "checking"
    rows: 4
  }

  // Scope of the list below while a repo filter is active, with the way
  // back to all repos. A plain visible toggle like the notices above;
  // the panel's height morph and the column's move transitions animate
  // the reflow when it comes and goes.
  Item {
    id: filterCaption
    width: parent.width
    height: Math.max(captionText.implicitHeight, showAllText.implicitHeight)
    visible: view.phase === "pending" && view.filter !== "all"

    Rectangle {
      id: captionDot
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(7)
      height: width
      radius: width / 2
      color: view.ctl ? view.ctl.repoColor(view.filter) : view.fg
    }
    Text {
      id: captionText
      anchors.left: captionDot.right
      anchors.leftMargin: Style.space(6)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: !view.ctl ? "" : strings.t("system.filter").arg(view.ctl.sourceLabel(view.filter).toUpperCase())
        .arg(Commons.I18n.formatNumber(view.shown.length)).arg(Commons.I18n.formatNumber(view.total))
      color: view.muted
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      font.bold: true
      font.letterSpacing: Style.space(1.5)
    }
    Text {
      id: showAllText
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: strings.t("ui.show.all")
      color: filterMouse.containsMouse ? Commons.Color.accent : view.muted
      Behavior on color { ColorAnimation { duration: Style.duration(120) } }
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
    MouseArea {
      id: filterMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: view.filter = "all"
    }
  }

  // ── Package list ──────────────────────────────────────────────────────
  Rectangle {
    width: parent.width
    visible: view.phase === "pending"
    height: list.height + Style.space(8)
    radius: view.radius
    color: Util.alpha(view.fg, 0.03)
    border.width: 1
    border.color: Util.alpha(view.fg, 0.08)

    ListView {
      id: list
      x: Style.space(4)
      y: Style.space(4)
      width: parent.width - Style.space(8)
      // At most 8 rows; more scroll with the wheel.
      height: Math.min(contentHeight, Style.space(30) * 8)
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      interactive: contentHeight > height
      model: pkgModel
      add: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Style.duration(180); easing.type: Easing.OutCubic }
      }
      remove: Transition {
        NumberAnimation { property: "opacity"; to: 0; duration: Style.duration(120); easing.type: Easing.OutCubic }
      }
      displaced: Transition {
        NumberAnimation { property: "y"; duration: Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
        NumberAnimation { property: "opacity"; to: 1; duration: Style.duration(180); easing.type: Easing.OutCubic }
      }
      Behavior on height { NumberAnimation { duration: Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }

      delegate: Rectangle {
        id: rowItem
        required property string key
        required property int index
        readonly property var modelData: view.pkgMap[key] || ({ source: "", name: "", from: "", to: "" })
        readonly property color tint: view.ctl ? view.ctl.repoColor(modelData.source) : view.fg
        readonly property bool core: view.ctl ? view.ctl.isCorePackage(modelData.name) : false

        width: ListView.view.width
        height: Style.space(30)
        radius: view.radius
        color: rowMouse.containsMouse ? Util.alpha(tint, 0.1)
          : index % 2 === 1 ? Util.alpha(view.fg, 0.025) : "transparent"
        Behavior on color { ColorAnimation { duration: Style.duration(120) } }

        MouseArea { id: rowMouse; anchors.fill: parent; hoverEnabled: true }

        Rectangle {
          id: strip
          anchors.left: parent.left
          anchors.leftMargin: Style.space(6)
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(3)
          height: Style.space(14)
          radius: width / 2
          color: rowItem.tint
        }

        Text {
          anchors.left: strip.right
          anchors.leftMargin: Style.space(10)
          anchors.right: coreMark.visible ? coreMark.left : versions.left
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          elide: Text.ElideRight
          text: rowItem.modelData.name
          color: view.fg
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        Text {
          id: coreMark
          visible: rowItem.core
          anchors.right: versions.left
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: "󰜉"
          color: view.warn
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        VersionPair {
          id: versions
          anchors.right: parent.right
          anchors.rightMargin: Style.space(10)
          anchors.verticalCenter: parent.verticalCenter
          maxWidth: rowItem.width * 0.58
          from: rowItem.modelData.from
          to: rowItem.modelData.to
          tint: rowItem.tint
        }
      }
    }
    ScrollFade { flick: list }
    ScrollFade { flick: list; atTop: true }
  }

  // ── Footer ────────────────────────────────────────────────────────────
  Button {
    width: parent.width
    visible: view.phase === "pending"
    bordered: true
    selected: true
    iconText: "󰇚"
    text: view.filter !== "all"
      ? strings.tn("system.all", view.total).arg(Commons.I18n.formatNumber(view.total))
      : strings.tn("system.install", view.total).arg(Commons.I18n.formatNumber(view.total))
    onClicked: if (view.ctl) view.ctl.runUpdate()
  }

  // ── Plugins ───────────────────────────────────────────────────────────
  Item {
    width: parent.width
    height: Style.space(8) + 1
    PanelSeparator { anchors.bottom: parent.bottom; foreground: view.fg }
  }

  Item {
    id: pluginSection
    readonly property int n: view.ctl ? view.ctl.pluginTotal - view.ctl.pluginLocalCount : 0
    readonly property int hidden: view.ctl ? view.ctl.pluginLocalCount : 0
    onHiddenChanged: if (hidden === 0) view.showLocal = false
    readonly property bool checking: view.ctl ? view.ctl.pluginChecking : false
    readonly property bool failed: !!view.ctl && view.ctl.pluginsIncomplete
    readonly property bool checked: view.ctl ? view.ctl.pluginCheckedMs > 0 : false
    width: parent.width
    height: Math.max(pluginHeader.implicitHeight, hiddenToggle.implicitHeight)

    Row {
      id: pluginHeader
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(8)

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: strings.t("ui.plugins.heading")
        color: view.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.bold: true
        font.letterSpacing: Style.space(1.5)
      }

      // Count pill, like the legend counts above. Fades and settles in
      // from just under full size when plugins are found.
      Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        opacity: pluginSection.n > 0 && !pluginSection.checking ? 1 : 0
        visible: opacity > 0
        scale: 0.97 + 0.03 * opacity
        Behavior on opacity { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }
        width: pillText.implicitWidth + Style.space(12)
        height: pillText.implicitHeight + Style.space(2)
        radius: height / 2
        color: Util.alpha(view.pluginTint, 0.16)
        Text {
          id: pillText
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: Commons.I18n.formatNumber(pluginSection.n)
          color: view.pluginTint
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
        }
      }
    }

    // Status when there is nothing to list, or while fetching. Up to date
    // is just the tick.
    Row {
      anchors.right: hiddenToggle.visible ? hiddenToggle.left : parent.right
      anchors.rightMargin: hiddenToggle.visible ? Style.space(4) : Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      visible: pluginSection.checking || pluginSection.n === 0
      // Keep the spinner at the outside edge as the fetch count changes.
      layoutDirection: Qt.RightToLeft
      spacing: Style.space(6)
      Text {
        id: pluginGlyph
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: pluginSection.checking ? "󰓦" : pluginSection.failed ? "󰀪" : pluginSection.checked ? "󰗡" : "󰐱"
        color: pluginSection.checking ? view.pluginTint
          : pluginSection.failed ? view.warn
          : pluginSection.checked ? (view.ctl ? view.ctl.paletteColor("green", Commons.Color.accent) : Commons.Color.accent)
          : view.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        RotationAnimator on rotation {
          running: pluginSection.checking && view.live && !Style.reduceMotion
          from: 0; to: 360
          duration: Style.duration(1400)
          easing.type: Easing.Linear
          loops: Animation.Infinite
          onRunningChanged: if (!running) pluginGlyph.rotation = 0
        }
      }
      Text {
        anchors.verticalCenter: parent.verticalCenter
        visible: pluginSection.checking || !pluginSection.checked || pluginSection.hidden > 0
        textFormat: Text.PlainText
        text: pluginSection.checking
          ? (view.ctl && view.ctl.pluginFetchTotal > 0
             ? strings.t("plugins.fetching").arg(Commons.I18n.formatNumber(view.ctl.pluginFetchDone)).arg(Commons.I18n.formatNumber(view.ctl.pluginFetchTotal)) : strings.t("ui.fetching.progress"))
          : pluginSection.failed ? strings.t("ui.check.incomplete")
          : pluginSection.checked ? strings.t("ui.nothing.to.install")
          : strings.t("ui.not.checked.yet")
        color: view.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
    }

    // Reveals plugins with local changes, which can't be fast-forwarded.
    PanelActionButton {
      id: hiddenToggle
      anchors.right: parent.right
      // Line up with the rows' install buttons (list inset + row margin).
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      visible: pluginSection.hidden > 0
      iconText: view.showLocal ? "󰈉" : "󰈈"
      foreground: view.showLocal ? Commons.Color.accent : view.muted
      hoverColor: Commons.Color.accent
      tooltipText: view.showLocal
        ? strings.tn("plugins.hide", pluginSection.hidden).arg(Commons.I18n.formatNumber(pluginSection.hidden))
        : strings.tn("plugins.show", pluginSection.hidden).arg(Commons.I18n.formatNumber(pluginSection.hidden))
      onClicked: view.showLocal = !view.showLocal
    }
  }

  // Determinate progress while plugin repos are fetched.
  Item {
    width: parent.width
    height: Style.space(3)
    visible: pluginSection.checking
    Rectangle {
      anchors.fill: parent
      radius: height / 2
      color: Util.alpha(view.fg, 0.08)
    }
    Rectangle {
      height: parent.height
      radius: height / 2
      color: view.pluginTint
      width: view.ctl && view.ctl.pluginFetchTotal > 0
        ? Math.max(height, parent.width * view.ctl.pluginFetchDone / view.ctl.pluginFetchTotal) : height
      // Start each run empty. Only animate forward progress.
      Behavior on width {
        enabled: pluginSection.checking && !!view.ctl && view.ctl.pluginFetchDone > 0
        NumberAnimation { duration: Style.duration(240); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
      }
    }
  }

  Skeleton {
    visible: pluginSection.checking && view.shownPlugins.length === 0
    rows: 2
  }

  // Plugins that could not be fetched.
  NoticeLine {
    visible: pluginSection.failed && !pluginSection.checking
    message: view.ctl && view.ctl.pluginCheckFailed ? strings.t("plugins.unavailable")
      : view.ctl ? strings.t("plugins.unreachable").arg(view.ctl.pluginErrors.map(function(e) { return e.name }).join(", ")) : ""
    tone: view.danger
  }

  Rectangle {
    width: parent.width
    visible: view.shownPlugins.length > 0
    height: pluginList.height + Style.space(8)
    radius: view.radius
    color: Util.alpha(view.fg, 0.03)
    border.width: 1
    border.color: Util.alpha(view.fg, 0.08)

    ListView {
      id: pluginList
      // Older results stay visible but dimmed while they're being refreshed.
      // (On the list, not its box: the column's transitions animate the box's opacity.)
      opacity: pluginSection.checking ? 0.45 : 1
      Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
      x: Style.space(4)
      y: Style.space(4)
      width: parent.width - Style.space(8)
      // At most 4 rows; more scroll with the wheel.
      height: Math.min(contentHeight, Style.space(30) * 4)
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      interactive: contentHeight > height
      model: pluginModel
      add: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Style.duration(180); easing.type: Easing.OutCubic }
      }
      remove: Transition {
        NumberAnimation { property: "opacity"; to: 0; duration: Style.duration(120); easing.type: Easing.OutCubic }
      }
      displaced: Transition {
        NumberAnimation { property: "y"; duration: Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
        NumberAnimation { property: "opacity"; to: 1; duration: Style.duration(180); easing.type: Easing.OutCubic }
      }
      Behavior on height { NumberAnimation { duration: Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }

      delegate: Rectangle {
        id: pluginRow
        required property string key
        required property int index
        readonly property var modelData: view.pluginMap[key] || ({ id: key, name: "", from: "", to: "", commits: 0, status: "pending" })
        readonly property string st: modelData.status
        readonly property bool stuck: st === "blocked" || st === "diverged"
        readonly property color tint: st === "failed" ? view.danger : stuck ? view.muted : view.pluginTint

        width: ListView.view.width
        height: Style.space(30)
        radius: view.radius
        color: pluginMouse.containsMouse ? Util.alpha(tint, 0.1)
          : index % 2 === 1 ? Util.alpha(view.fg, 0.025) : "transparent"
        Behavior on color { ColorAnimation { duration: Style.duration(120) } }

        MouseArea { id: pluginMouse; anchors.fill: parent; hoverEnabled: true }

        Rectangle {
          id: pluginStrip
          anchors.left: parent.left
          anchors.leftMargin: Style.space(6)
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(3)
          height: Style.space(14)
          radius: width / 2
          color: pluginRow.tint
          Behavior on color { ColorAnimation { duration: Style.duration(180) } }
        }

        Text {
          anchors.left: pluginStrip.right
          anchors.leftMargin: Style.space(10)
          anchors.right: pluginDetail.left
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          elide: Text.ElideRight
          text: pluginRow.modelData.theme ? strings.t("themes.name").arg(pluginRow.modelData.name) : pluginRow.modelData.name
          color: pluginRow.stuck ? view.muted : view.fg
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        // Versions while pending; a status line otherwise.
        Item {
          id: pluginDetail
          anchors.right: action.left
          anchors.rightMargin: Style.space(6)
          anchors.verticalCenter: parent.verticalCenter
          width: pluginRow.st === "pending" ? pendingDetail.implicitWidth : statusDetail.implicitWidth
          height: Math.max(pendingDetail.implicitHeight, statusDetail.implicitHeight)

          Row {
            id: pendingDetail
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: pluginRow.st === "pending"
            spacing: Style.space(8)
            VersionPair {
              anchors.verticalCenter: parent.verticalCenter
              maxWidth: pluginRow.width * 0.46
              from: pluginRow.modelData.from
              to: pluginRow.modelData.to
              tint: pluginRow.tint
            }
            Text {
              anchors.verticalCenter: parent.verticalCenter
              visible: pluginRow.modelData.commits > 0
              textFormat: Text.PlainText
              text: "+" + Commons.I18n.formatNumber(pluginRow.modelData.commits)
              color: view.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }
          Text {
            id: statusDetail
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: pluginRow.st !== "pending"
            textFormat: Text.PlainText
            text: pluginRow.st === "updating" ? strings.t("ui.installing.progress")
              : pluginRow.st === "failed" ? strings.t("ui.install.failed")
              : pluginRow.st === "blocked" ? strings.t("ui.local.changes.update.manually")
              : pluginRow.st === "diverged" ? strings.t("ui.local.commits.update.manually")
              : ""
            color: pluginRow.st === "updating" ? view.muted : pluginRow.tint
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
        }

        Item {
          id: action
          anchors.right: parent.right
          anchors.rightMargin: Style.space(4)
          anchors.verticalCenter: parent.verticalCenter
          width: actionButton.implicitWidth
          height: actionButton.implicitHeight

          PanelActionButton {
            id: actionButton
            anchors.fill: parent
            opacity: pluginRow.st !== "updating" ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }
            // Not while plugins are being checked: the check would overwrite
            // the install's progress when it finishes.
            enabled: !pluginRow.stuck && !pluginSection.checking
            iconText: pluginRow.st === "failed" ? "󰑐" : pluginRow.stuck ? "󰀪" : pluginRow.modelData.theme ? "󰇚" : "󰈈"
            foreground: pluginRow.st === "pending" ? view.fg : pluginRow.tint
            hoverColor: pluginRow.tint
            tooltipText: pluginRow.modelData.theme ? strings.t("themes.update").arg(pluginRow.modelData.name)
              : pluginRow.st === "failed" ? strings.t("ui.retry.install")
              : pluginRow.modelData.commits > 0 ? strings.tn("plugins.commits", pluginRow.modelData.commits).arg(Commons.I18n.formatNumber(pluginRow.modelData.commits))
              : strings.t("ui.install.update")
            onClicked: {
              if (!view.ctl) return
              if (pluginRow.modelData.theme) view.ctl.installThemes([pluginRow.modelData])
              else view.ctl.reviewPlugins([pluginRow.modelData])
            }
          }

          Text {
            id: rowSpinner
            anchors.centerIn: parent
            opacity: pluginRow.st === "updating" ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }
            textFormat: Text.PlainText
            text: "󰓦"
            color: pluginRow.tint
            font.family: Style.font.family
            font.pixelSize: Style.font.icon
            RotationAnimator on rotation {
              running: rowSpinner.visible && view.live && !Style.reduceMotion
              from: 0; to: 360
              duration: Style.duration(1200)
              easing.type: Easing.Linear
              loops: Animation.Infinite
              onRunningChanged: if (!running) rowSpinner.rotation = 0
            }
          }
        }
      }
    }
    ScrollFade { flick: pluginList }
    ScrollFade { flick: pluginList; atTop: true }
  }

  Button {
    width: parent.width
    visible: !!view.ctl && view.ctl.visiblePluginCount > 0
    enabled: !!view.ctl && view.ctl.pluginUpdatable.length > 0 && !view.ctl.pluginChecking
    bordered: true
    // Spins only when everything left is installing; otherwise it offers the rest.
    readonly property bool allBusy: !!view.ctl && view.ctl.pluginBusy && view.ctl.pluginUpdatable.length === 0
    readonly property int remaining: view.ctl ? view.ctl.pluginUpdatable.length : 0
    iconText: allBusy ? "󰓦" : "󰈈"
    iconSpinning: allBusy && view.live
    text: !view.ctl ? ""
      : allBusy ? strings.t("ui.installing.plugin.updates.progress")
      : view.ctl.pluginBusy ? strings.tn("plugins.more", remaining).arg(Commons.I18n.formatNumber(remaining))
      : strings.tn("plugins.install", remaining).arg(Commons.I18n.formatNumber(remaining))
    onClicked: if (view.ctl) view.ctl.reviewPlugins(view.ctl.pluginUpdatable)
  }

  Button {
    width: parent.width
    readonly property int remaining: view.ctl ? view.ctl.themeUpdatable.length : 0
    visible: !!view.ctl && view.ctl.themeCount > 0
    enabled: remaining > 0 && !pluginSection.checking
    bordered: true
    iconText: remaining ? "󰇚" : "󰓦"
    iconSpinning: remaining === 0 && view.live
    text: remaining ? strings.tn("themes.install", remaining).arg(Commons.I18n.formatNumber(remaining))
                    : strings.t("ui.installing.progress")
    onClicked: if (view.ctl) view.ctl.installThemes(view.ctl.themeUpdatable)
  }
}
