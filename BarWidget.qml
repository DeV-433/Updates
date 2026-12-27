import QtQuick
import qs.Ui
import qs.Commons
import qs.Commons as Commons

BarWidget {
  id: root
  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }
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

  function tooltip() {
    if (checking) {
      var live = []
      if (!panel.checking) live.push(panel.errorMessage ? strings.t("tooltip.failed")
        : panel.systemTotal ? strings.tn("tooltip.updates", panel.systemTotal).arg(Commons.I18n.formatNumber(panel.systemTotal))
        : panel.archFailed || panel.aurFailed ? strings.t("ui.check.incomplete") : strings.t("system.clean"))
      if (!panel.pluginsChecking && panel.visiblePluginCount) live.push(strings.t("plugins.available"))
      if (!panel.themesChecking && panel.themeCount) live.push(strings.t("themes.available"))
      live.push(strings.t("ui.checking.for.updates.progress"))
      return live.join(" · ")
    }
    if (installing) return strings.t("ui.installing.plugin.updates.progress")
    if (!total && panel && panel.errorMessage) return strings.t("tooltip.failed")
    if (total === 0 && panel && panel.incomplete) return strings.t("tooltip.incomplete")
    if (total === 0) return panel && panel.checked ? strings.t("tooltip.clean") : strings.t("tooltip.unchecked")
    var parts = panel.systemTotal ? [strings.tn("tooltip.updates", panel.systemTotal).arg(Commons.I18n.formatNumber(panel.systemTotal))] : []
    var srcs = [["omarchy", "Omarchy"], ["arch", "Arch"], ["aur", "AUR"]]
    for (var i = 0; i < srcs.length; i++) {
      var n = panel.count(srcs[i][0])
      if (n > 0) parts.push(srcs[i][1] + " " + Commons.I18n.formatNumber(n))
    }
    var p = panel.visiblePluginCount
    if (p > 0) parts.push(strings.t("plugins.available"))
    if (panel.themeCount > 0) parts.push(strings.t("themes.available"))
    if (panel.errorMessage || panel.incomplete) parts.push(strings.t("ui.check.incomplete"))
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
    onTooltipHoveredChanged: if (tooltipHovered && root.panel) root.panel.prepare()
    // Left: open the flyout. Right: check without opening it, and get the
    // result as a notification.
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.LeftButton) root.toggle()
      else if (buttonCode === Qt.RightButton && root.panel && !root.checking) root.panel.checkAndNotify()
    }
  }
}
