import QtQuick
import qs.Commons
import qs.Commons as Commons

Item {
  id: root

  property color strokeColor: Commons.Color.accent
  property bool polishActive: false
  property bool needsSetup: false
  property bool showBadges: true
  property real markWidth: Style.space(15)
  property real markHeight: Style.space(10)

  implicitWidth: markWidth
  implicitHeight: markHeight

  Canvas {
    id: canvas
    anchors.fill: parent
    property color paintColor: root.strokeColor

    onPaintColorChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    Component.onCompleted: requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      ctx.clearRect(0, 0, width, height)
      ctx.strokeStyle = paintColor
      ctx.fillStyle = paintColor
      ctx.lineWidth = Math.max(1.35, width * 0.095)
      ctx.lineCap = "round"
      ctx.lineJoin = "round"

      var w = width
      var h = height
      var padY = h * 0.12
      var botY = h - padY
      var midY = h * 0.62

      // Geometric A
      ctx.beginPath()
      ctx.moveTo(w * 0.08, botY)
      ctx.lineTo(w * 0.28, padY)
      ctx.lineTo(w * 0.48, botY)
      ctx.stroke()

      // A crossbar
      ctx.beginPath()
      ctx.moveTo(w * 0.16, midY)
      ctx.lineTo(w * 0.39, midY)
      ctx.stroke()

      // Interlocking V
      ctx.beginPath()
      ctx.moveTo(w * 0.52, padY)
      ctx.lineTo(w * 0.72, botY)
      ctx.lineTo(w * 0.92, padY)
      ctx.stroke()

      // Voice-pulse dot above V valley
      ctx.beginPath()
      ctx.arc(w * 0.72, padY + h * 0.05, Math.max(1.0, w * 0.065), 0, Math.PI * 2)
      ctx.fill()
    }
  }

  // Subtle 3px polish-active indicator at bottom-right
  Rectangle {
    visible: root.showBadges && root.polishActive && !root.needsSetup
    width: 3
    height: 3
    radius: 1.5
    color: Commons.Color.accent
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.rightMargin: -1
    anchors.bottomMargin: -1
  }

  // Static setup-needed badge at top-right
  Rectangle {
    visible: root.showBadges && root.needsSetup
    width: Math.max(6, Math.round(root.markHeight * 0.56))
    height: width
    radius: width / 2
    color: Commons.Color.urgent
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.rightMargin: -2
    anchors.topMargin: -2

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: "!"
      color: Commons.Color.background
      font.family: Style.font.family
      font.pixelSize: Math.max(5, Math.round(parent.height * 0.78))
      font.bold: true
    }
  }
}
