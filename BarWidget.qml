import QtQuick
import qs.Ui
import qs.Commons

BarWidget {
  id: root
  moduleName: "io.github.devanshu.updatecheck"

  readonly property var panel: panelLoader.item
  readonly property int total: panel ? panel.total : 0
  readonly property bool checking: panel ? (panel.checking === true || panel.pluginChecking === true) : false
  readonly property bool installing: panel ? panel.pluginBusy === true : false

  function injectPanel() {
    if (!panel) return
    panel.bar = root.bar
    panel.anchorItem = button
    panel.hostWidget = root
    panel.settings = root.settings
  }

  readonly property bool opened: panel ? panel.opened === true : false
  readonly property bool popoutSwitchClosing: panel ? panel.popoutSwitchClosing === true : false

  function open() { if (panel) panel.open() }
  function close() { if (panel) panel.close() }
  function toggle() { if (panel) panel.toggle() }
  function closeForPopoutSwitch() {
    if (panel && panel.closeForPopoutSwitch) panel.closeForPopoutSwitch()
  }

  // "5 updates · Arch 2 · AUR 1 · Plugins 2"
  function tooltip() {
    if (checking) return "Checking for updates…"
    if (installing) return "Installing plugin updates…"
    if (panel && panel.errorMessage) return "Check failed · right-click to retry"
    if (total === 0 && panel && panel.incomplete) return "Check incomplete · right-click to retry"
    if (total === 0) return (panel && panel.checked ? "Up to date" : "Not checked yet") + " · right-click to check"
    var parts = [total + (total === 1 ? " update" : " updates")]
    var srcs = [["omarchy", "Omarchy"], ["arch", "Arch"], ["aur", "AUR"]]
    for (var i = 0; i < srcs.length; i++) {
      var n = panel.count(srcs[i][0])
      if (n > 0) parts.push(srcs[i][1] + " " + n)
    }
    var p = panel.pluginTotal - panel.pluginLocalCount
    if (p > 0) parts.push("Plugins " + p)
    if (panel.incomplete) parts.push("Check incomplete")
    return parts.join(" · ")
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: { root.injectPanel(); Qt.callLater(root.injectPanel) }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    // Three stacked layers, one per source, plus a plugin dot (see StackIcon.qml).
    iconComponent: Component {
      StackIcon {
        readonly property var panel: root.panel
        color: button.foreground
        archPending: !!panel && panel.count("arch") > 0
        omarchyPending: !!panel && panel.count("omarchy") > 0
        aurPending: !!panel && panel.count("aur") > 0
        pluginPending: !!panel && panel.pluginTotal - panel.pluginLocalCount > 0
        installing: root.installing
        checking: !!panel && panel.checking
        archDone: !!panel && panel.archDone
        aurDone: !!panel && panel.aurDone
      }
    }
    slotSize: Style.bar.statusSlot
    tooltipText: root.tooltip()
    // Left: open the flyout. Right: check without opening it, and get the
    // result as a notification.
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.LeftButton) root.toggle()
      else if (buttonCode === Qt.RightButton && root.panel && !root.checking) root.panel.checkAndNotify()
    }
  }
}
