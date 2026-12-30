import QtQuick
import QtQuick.Shapes
import qs.Commons

// The bar icon: three stacked layers, one per package source. Bottom is Arch
// (the base system), middle is Omarchy (built on it), top is AUR (extras).
//
// - A layer turns solid when its source has updates; the rest stay outlines.
// - A dot at the top right means plugin updates are waiting.
// - While checking, the layers still being checked pulse in a wave from the
//   bottom up; a layer holds steady once its source has finished.
// - While plugin updates install, the dot pulses.
//
// Drawn on a 24×24 grid with 2-unit round strokes, like Material icons.
Item {
  id: icon

  property color color: "white"
  property bool archPending: false
  property bool omarchyPending: false
  property bool aurPending: false
  property bool pluginPending: false
  property bool installing: false
  property bool checking: false
  property bool archDone: false
  property bool aurDone: false
  // Set false when the icon sits in a hidden window (the flyout hero), so
  // its pulse animations don't tick while nothing can be seen. The bar
  // icon leaves it true.
  property bool active: true

  width: 24
  height: 24

  // Chevron layer centred at y = c: a line when hollow, a thin band when solid.
  function chevronLine(c) {
    return "M3.5," + (c - 4.25) + "L12," + c + "L20.5," + (c - 4.25)
  }
  function chevronBand(c) {
    var t = 1.0
    return "M3.5," + (c - 4.25 - t) + "L12," + (c - t) + "L20.5," + (c - 4.25 - t)
      + "L20.5," + (c - 4.25 + t) + "L12," + (c + t) + "L3.5," + (c - 4.25 + t) + "Z"
  }
  readonly property string diamond: "M12,2L20.5,6.25L12,10.5L3.5,6.25Z"

  // Fixed footprint, so the bar's optical centring doesn't shift as layers
  // change between outline and solid, fade while pulsing, or the dot shows.
  Rectangle {
    x: 2.5
    y: 1
    width: 19
    height: 21.4
    color: "transparent"
  }

  // Shared by the layers and the dot: a wave while active, then an eased
  // return to full opacity rather than a jump.
  component Pulse: SequentialAnimation {
    id: pulse
    required property Item target
    property int delay: 0
    loops: Animation.Infinite
    onRunningChanged: if (!running) target.opacity = 1
    PauseAnimation { duration: Style.duration(pulse.delay) }
    NumberAnimation { target: pulse.target; property: "opacity"; to: 0.3; duration: Style.duration(240); easing.type: Easing.OutCubic }
    NumberAnimation { target: pulse.target; property: "opacity"; to: 1; duration: Style.duration(240); easing.type: Easing.OutCubic }
    PauseAnimation { duration: Style.duration(520 - pulse.delay) }
  }

  component Layer: Item {
    id: layer
    property string outlinePath: ""
    property string solidPath: ""
    property bool solid: false
    property bool pulsing: false
    property int delay: 0
    anchors.fill: parent

    // Disabled while pulsing so it doesn't fight the wave; picks up the
    // final reset to 1 so the layer settles smoothly.
    Behavior on opacity {
      enabled: !layer.pulsing
      NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
    }
    Pulse { target: layer; delay: layer.delay; running: layer.pulsing && icon.active && !Style.reduceMotion }

    // Only one of the two shapes exists outside the short crossfade, so an
    // idle icon is three shapes, not six.
    Shape {
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer
      opacity: layer.solid ? 0 : 1
      visible: opacity > 0
      Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
      ShapePath {
        strokeColor: icon.color
        strokeWidth: 2
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        joinStyle: ShapePath.RoundJoin
        PathSvg { path: layer.outlinePath }
      }
    }
    Shape {
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer
      opacity: layer.solid ? 1 : 0
      visible: opacity > 0
      Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
      ShapePath {
        strokeColor: icon.color
        strokeWidth: 2
        fillColor: icon.color
        capStyle: ShapePath.RoundCap
        joinStyle: ShapePath.RoundJoin
        PathSvg { path: layer.solidPath }
      }
    }
  }

  Layer {  // Arch
    outlinePath: icon.chevronLine(21)
    solidPath: icon.chevronBand(21)
    solid: icon.archPending && !icon.checking
    pulsing: icon.checking && !icon.archDone
    delay: 0
  }
  Layer {  // Omarchy (checked together with Arch)
    outlinePath: icon.chevronLine(15.5)
    solidPath: icon.chevronBand(15.5)
    solid: icon.omarchyPending && !icon.checking
    pulsing: icon.checking && !icon.archDone
    delay: 200
  }
  Layer {  // AUR
    outlinePath: icon.diamond
    solidPath: icon.diamond
    solid: icon.aurPending && !icon.checking
    pulsing: icon.checking && !icon.aurDone
    delay: 400
  }

  // Plugin updates. Sits in the corner the diamond leaves free.
  // The pulse runs on the inner fill, leaving the outer opacity binding intact.
  Item {
    id: dot
    readonly property bool shown: (icon.pluginPending || icon.installing) && !icon.checking
    x: 19.5
    y: 0.5
    width: 4.5
    height: 4.5
    scale: shown ? 1 : 0.96
    opacity: shown ? 1 : 0
    visible: opacity > 0
    Behavior on scale { NumberAnimation { duration: Style.duration(dot.shown ? 180 : 120); easing.type: Easing.OutCubic } }
    Behavior on opacity { NumberAnimation { duration: Style.duration(dot.shown ? 180 : 120); easing.type: Easing.OutCubic } }

    // A Shape, not a rounded Rectangle: at this size the Rectangle comes out
    // blocky, while the curve renderer keeps it a clean anti-aliased circle.
    Shape {
      id: dotFill
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer
      ShapePath {
        strokeColor: "transparent"
        fillColor: icon.color
        PathAngleArc { centerX: dot.width / 2; centerY: dot.height / 2; radiusX: dot.width / 2; radiusY: dot.height / 2; startAngle: 0; sweepAngle: 360 }
      }
      Behavior on opacity {
        enabled: !icon.installing
        NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
      }
      Pulse { target: dotFill; running: icon.installing && dot.shown && icon.active && !Style.reduceMotion }
    }
  }
}
