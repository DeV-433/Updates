import QtQuick
import QtQuick.Controls as Controls
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons

Item {
  id: review
  required property var ctl
  signal cancelled()
  signal accepted(var approvals)
  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  implicitHeight: Style.space(500)
  readonly property var rows: ctl.reviewRows
  property int position: 0
  property var approvals: []
  readonly property var current: rows[position] || null
  readonly property bool summary: rows.length > 0 && !current
  readonly property bool batch: rows.length > 1
  property var result: null
  property var exitCode: null
  property var output: null
  readonly property bool loading: exitCode === null || output === null
  readonly property color accentColor: Commons.Color.accent
  readonly property color greenColor: ctl.paletteColor("green", accentColor)
  readonly property color redColor: ctl.paletteColor("red", Commons.Color.urgent)
  property var files: []
  readonly property var lines: {
    if (summary) return approvals.map(a => a.id + "\n" + a.target + "\n")
    var out = []
    for (var i = 0; i < files.length; i++) {
      var file = files[i]
      if (file[0].folded) out.push(file[0])
      else for (var j = 0; j < file.length; j++) out.push(file[j])
    }
    return out
  }

  Component.onCompleted: loadPatch()

  function loadPatch() {
    result = null
    output = null
    exitCode = null
    files = []
    patch.command = [ctl.backendPath("review-plugin"), current.id, current.target]
    patch.running = true
  }
  Process {
    id: patch
    stdout: StdioCollector {
      onStreamFinished: { review.output = text; review.finishPatch() }
    }
    onExited: function(code) { review.exitCode = code; review.finishPatch() }
  }
  function finishPatch() {
    if (loading || exitCode !== 0 || !current) return
    var raw = output
    // Release the raw JSON copy once consumed so large patches aren't held twice.
    output = ""
    var data
    try { data = JSON.parse(raw) } catch (_) { return }
    if (!data || data.target !== current.target || typeof data.base !== "string"
        || !/^[0-9a-f]{40}([0-9a-f]{24})?$/.test(data.base)
        || data.base.length !== current.target.length || data.base === data.target
        || typeof data.diff !== "string" || !data.diff.startsWith("diff --git ")) return
    // Each path needs its own text hunk, even in a mixed patch.
    if (data.diff.includes("\x00") || /^(index .*|(?:new file|deleted file|old|new) mode) 160000$/m.test(data.diff)) return
    // Make directional overrides and nonprinting ASCII visible in source code.
    data.diff = data.diff.replace(/[\x01-\x08\x0b-\x1f\x7f\u202a-\u202e\u2066-\u2069]/g,
      function(c) { return "\\u" + ("0000" + c.charCodeAt(0).toString(16)).slice(-4) })
    var sections = data.diff.slice(11).split("\ndiff --git ")
    var hunk = /\n@@ -\d+(,\d+)? \+\d+(,\d+)? @@[^\n]*\n(?: [^\n]*\n)*[+-]/
    if (sections.some(section => !hunk.test(section))) return
    // Split once. Keep source lines as strings and allocate one header per file.
    files = sections.map(function(section, index) {
      var body = section.split("\n")
      body[0] = { index: index, title: body[0], folded: false }
      return body
    })
    result = { id: current.id, base: data.base, target: data.target }
    list.positionViewAtBeginning()
  }
  function scroll(direction) {
    list.contentY = Math.max(list.originY, Math.min(list.originY + list.contentHeight - list.height,
      list.contentY + direction * Style.space(64)))
  }
  function toggleFile(file) {
    var y = list.contentY - list.originY
    files[file.index][0] = { index: file.index, title: file.title, folded: !file.folded }
    filesChanged()
    list.forceLayout()
    list.contentY = list.originY + y
    list.returnToBounds()
  }
  function decide(approve) {
    if (!current || loading || (approve && !result)) return
    if (approve) approvals.push(result)
    if (++position < rows.length) return loadPatch()
    if (!approvals.length) return cancelled()
    if (!batch) return accepted(approvals)
    files = []
    list.positionViewAtBeginning()
  }

  component Label: Text {
    width: parent.width
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
    color: review.ctl.foreground
    textFormat: Text.PlainText
    wrapMode: Text.WrapAnywhere
  }

  Column {
    id: heading
    width: parent.width
    spacing: Style.space(5)
    Label {
      font.bold: true
      font.pixelSize: Style.font.body
      color: Commons.Color.accent
      text: review.summary ? strings.t("review.approved")
        : strings.t("review.title") + (review.batch ? "  " + (review.position + 1) + "/" + review.rows.length : "")
    }
    Label { font.bold: true; visible: !!review.current; text: review.current?.id ?? "" }
    Label {
      visible: !!review.current
      text: review.current ? (review.result ? review.result.base.slice(0, 10) + " → " : "") + review.current.target : ""
    }
    Label {
      text: strings.t("review.warning")
      wrapMode: Text.Wrap
      color: Commons.Color.warning
    }
  }
  ListView {
    id: list
    anchors.top: heading.bottom
    anchors.bottom: actions.top
    anchors.margins: Style.space(12)
    width: parent.width
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    reuseItems: true
    model: review.lines.length
    LayoutMirroring.enabled: false
    LayoutMirroring.childrenInherit: true
    Controls.ScrollBar.vertical: Controls.ScrollBar {}
    delegate: Label {
      required property int index
      readonly property var line: review.lines[index] ?? ""
      width: list.width - Style.space(14)
      font.bold: typeof line !== "string"
      topPadding: font.bold ? Style.space(6) : 0
      bottomPadding: topPadding
      horizontalAlignment: Text.AlignLeft
      text: font.bold ? (line.folded ? "▸ " : "▾ ") + line.title : line
      color: font.bold || text.startsWith("@@") ? review.accentColor
        : text.startsWith("+") ? review.greenColor
        : text.startsWith("-") ? review.redColor
        : review.ctl.foreground
      MouseArea {
        anchors.fill: parent
        enabled: parent.font.bold
        cursorShape: Qt.PointingHandCursor
        onClicked: review.toggleFile(parent.line)
      }
    }
  }
  Label {
    anchors.centerIn: list
    visible: !review.summary && !review.result
    horizontalAlignment: Text.AlignHCenter
    wrapMode: Text.Wrap
    text: review.loading ? strings.t("review.loading") : strings.t("review.error")
  }
  // A double click on Approve must not approve the next plugin or install a batch.
  Timer { id: clickGuard; interval: 450 }
  Row {
    id: actions
    width: parent.width
    anchors.bottom: parent.bottom
    spacing: Style.space(6)
    Button { id: cancel; text: strings.t("review.cancel"); onClicked: review.cancelled() }
    Button {
      id: skip
      visible: review.batch && !review.summary
      enabled: !review.loading
      text: strings.t("review.skip")
      onClicked: review.decide(false)
    }
    Button {
      width: parent.width - cancel.width - parent.spacing - (skip.visible ? skip.width + parent.spacing : 0)
      bordered: true
      enabled: !clickGuard.running && (review.summary || !!review.result)
      text: review.summary ? strings.t("review.install")
        : review.batch ? strings.t("review.approve") : strings.t("review.accept")
      onClicked: {
        clickGuard.restart()
        if (review.summary) review.accepted(review.approvals)
        else review.decide(true)
      }
    }
  }
}
