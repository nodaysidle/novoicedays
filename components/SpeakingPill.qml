import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Floating dictation HUD, after Hex's pill: one explicit look per state.
// Recording is a capsule with a live, auto-levelled waveform; transcribing
// and polishing collapse it into a small working orb; done blooms a check
// and leaves almost at once; an error widens it to say what went wrong.
OverlayWindow {
  id: overlay
  required property string language

  required property var bar
  required property int barSize
  required property bool isPrimaryInstance
  required property string dictationStatus
  required property string deliveryMethod
  required property string errorMessage
  required property real micLevel
  required property var strings

  readonly property string barPosition: (bar && bar.position) ? String(bar.position) : "top"
  readonly property bool isRecording: dictationStatus === "recording"
  readonly property bool isTranscribing: dictationStatus === "transcribing"
  readonly property bool isPolishing: dictationStatus === "polishing"
  readonly property bool isWorking: isTranscribing || isPolishing
  readonly property bool isDone: dictationStatus === "done"
  readonly property bool isError: dictationStatus === "error"
  readonly property bool copiedOnly: deliveryMethod === "clipboard" || deliveryMethod === "wl-copy"

  property bool pillActive: false
  property bool mapped: false
  property real wavePhase: 0.0
  property real silentSeconds: 0.0
  readonly property bool micMutedHint: isRecording && silentSeconds >= 2.5

  // Auto level: the meter's quiet-room floor is ~0.05, speech sits well above
  // it, so bars follow the voice relative to the room and the recent peak.
  property real noiseFloor: 0.05
  property real recentPeak: 0.25
  property real voiceLevel: 0.0
  readonly property int barCount: 18
  property var levels: []

  shown: isPrimaryInstance && mapped
  shownKeyboardFocus: WlrKeyboardFocus.None
  WlrLayershell.namespace: "novoicedays-pill"
  mask: Region {}

  function syncVisibility() {
    // Read the status string itself: when onDictationStatusChanged fires, the
    // isRecording/isDone/... bindings may not have re-evaluated yet.
    var s = dictationStatus
    if (!isPrimaryInstance) {
      pillActive = false
      mapped = false
      doneHideTimer.stop()
      errorHideTimer.stop()
      unmapTimer.stop()
      return
    }

    if (s === "recording" || s === "transcribing" || s === "polishing") {
      doneHideTimer.stop()
      errorHideTimer.stop()
      unmapTimer.stop()
      mapped = true
      pillActive = true
    } else if (s === "done") {
      errorHideTimer.stop()
      unmapTimer.stop()
      mapped = true
      pillActive = true
      doneBloom.restart()
      doneHideTimer.restart()
    } else if (s === "error" && errorMessage !== "") {
      doneHideTimer.stop()
      unmapTimer.stop()
      mapped = true
      pillActive = true
      errorHideTimer.restart()
    } else {
      beginHide()
    }
  }

  function beginHide() {
    if (!pillActive && !mapped) return
    pillActive = false
    unmapTimer.restart()
  }

  function resetMeter() {
    silentSeconds = 0.0
    voiceLevel = 0.0
    noiseFloor = 0.05
    recentPeak = 0.25
    var empty = []
    for (var i = 0; i < barCount; i++) empty.push(0.0)
    levels = empty
  }

  Component.onCompleted: resetMeter()
  onIsPrimaryInstanceChanged: syncVisibility()
  onDictationStatusChanged: {
    if (dictationStatus === "recording") resetMeter()
    syncVisibility()
  }
  onErrorMessageChanged: if (dictationStatus === "error") syncVisibility()

  Timer {
    id: doneHideTimer
    interval: 700
    repeat: false
    onTriggered: overlay.beginHide()
  }

  Timer {
    id: errorHideTimer
    interval: 4500
    repeat: false
    onTriggered: overlay.beginHide()
  }

  Timer {
    id: unmapTimer
    interval: 160
    repeat: false
    onTriggered: {
      if (!overlay.pillActive) overlay.mapped = false
    }
  }

  FrameAnimation {
    running: overlay.mapped && (overlay.isRecording || overlay.isWorking)
    onTriggered: {
      var dt = Math.min(frameTime, 0.1)
      if (overlay.isRecording) {
        var raw = Math.max(0.0, Math.min(1.0, overlay.micLevel))
        // Floor follows quiet stretches quickly and speech slowly; the peak
        // jumps to loud syllables and releases over a few seconds.
        if (raw < overlay.noiseFloor) overlay.noiseFloor += (raw - overlay.noiseFloor) * Math.min(1.0, dt * 4.0)
        else overlay.noiseFloor += (raw - overlay.noiseFloor) * Math.min(1.0, dt * 0.05)
        if (raw > overlay.recentPeak) overlay.recentPeak = raw
        else overlay.recentPeak = Math.max(overlay.noiseFloor + 0.18, overlay.recentPeak - dt * 0.08)
        var norm = (raw - overlay.noiseFloor - 0.015) / Math.max(0.12, overlay.recentPeak - overlay.noiseFloor)
        norm = Math.max(0.0, Math.min(1.0, norm))
        var alpha = norm > overlay.voiceLevel ? Math.min(1.0, dt * 22.0) : Math.min(1.0, dt * 9.0)
        overlay.voiceLevel += (norm - overlay.voiceLevel) * alpha
        overlay.wavePhase += dt * 3.0
        overlay.silentSeconds = raw < 0.015 ? overlay.silentSeconds + dt : 0.0
      } else {
        overlay.wavePhase += dt * (overlay.isTranscribing ? 4.2 : 3.0)
      }
    }
  }

  // The waveform scrolls: a new column enters on the right every 50 ms.
  Timer {
    interval: 50
    repeat: true
    running: overlay.mapped && overlay.isRecording
    onTriggered: {
      var next = overlay.levels.slice(1)
      next.push(overlay.voiceLevel)
      overlay.levels = next
    }
  }

  readonly property real pillHeight: Style.space(28)
  readonly property real barWidth: Math.max(2, Style.space(3))
  readonly property real barGap: Math.max(2, Style.space(2))
  readonly property real targetPillWidth: {
    if (isError) return Math.min(Style.space(260), errorRow.implicitWidth + Style.space(26))
    if (isWorking || isDone) return pillHeight
    if (micMutedHint) return mutedRow.implicitWidth + Style.space(28)
    return recordRow.implicitWidth + Style.space(26)
  }
  readonly property int edgeOffset: barSize + Style.space(6)

  BorderSurface {
    id: pill

    anchors.horizontalCenter: (overlay.barPosition === "top" || overlay.barPosition === "bottom") ? parent.horizontalCenter : undefined
    anchors.verticalCenter: (overlay.barPosition === "left" || overlay.barPosition === "right") ? parent.verticalCenter : undefined
    anchors.top: overlay.barPosition === "top" ? parent.top : undefined
    anchors.bottom: overlay.barPosition === "bottom" ? parent.bottom : undefined
    anchors.left: overlay.barPosition === "left" ? parent.left : undefined
    anchors.right: overlay.barPosition === "right" ? parent.right : undefined
    anchors.topMargin: overlay.barPosition === "top" ? overlay.edgeOffset : 0
    anchors.bottomMargin: overlay.barPosition === "bottom" ? overlay.edgeOffset : 0
    anchors.leftMargin: overlay.barPosition === "left" ? overlay.edgeOffset : 0
    anchors.rightMargin: overlay.barPosition === "right" ? overlay.edgeOffset : 0

    width: overlay.targetPillWidth
    height: overlay.pillHeight
    radius: height / 2

    color: Util.alpha(Commons.Color.background, 0.94)
    borderSpec: Border.surfaceSpec(
      "popups",
      "border",
      overlay.isError ? Qt.alpha(Commons.Color.urgent, 0.7)
        : overlay.isRecording ? Qt.alpha(Commons.Color.urgent, 0.25 + 0.45 * overlay.voiceLevel)
        : Qt.alpha(Commons.Color.accent, 0.55),
      1
    )

    opacity: overlay.pillActive ? 1.0 : 0.0
    scale: overlay.pillActive ? 1.0 : 0.95

    Behavior on width {
      NumberAnimation { duration: Style.duration(220); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }
    Behavior on opacity {
      NumberAnimation { duration: Style.duration(overlay.pillActive ? 180 : 120); easing.type: Easing.OutCubic }
    }
    Behavior on scale {
      NumberAnimation { duration: Style.duration(overlay.pillActive ? 180 : 120); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    // 1. RECORDING: pulsing red dot that glows with the voice + scrolling waveform
    Row {
      id: recordRow
      visible: overlay.isRecording && !overlay.micMutedHint
      anchors.centerIn: parent
      spacing: Style.space(9)

      Text {
        visible: overlay.language !== "auto"
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: overlay.language.toUpperCase()
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        color: Commons.Color.popups.text
      }

      Item {
        width: Style.space(8)
        height: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter

        Rectangle {
          anchors.centerIn: parent
          width: parent.width
          height: width
          radius: width / 2
          color: Commons.Color.urgent
          opacity: 0.18 + 0.4 * overlay.voiceLevel
          scale: 1.0 + 1.1 * overlay.voiceLevel
        }
        Rectangle {
          anchors.centerIn: parent
          width: parent.width
          height: width
          radius: width / 2
          color: Commons.Color.urgent
          opacity: 0.75 + 0.25 * Math.sin(overlay.wavePhase * 1.6)
        }
      }

      Row {
        anchors.verticalCenter: parent.verticalCenter
        spacing: overlay.barGap

        Repeater {
          model: overlay.barCount
          Rectangle {
            required property int index
            readonly property real v: overlay.levels.length > index ? overlay.levels[index] : 0.0
            // Older columns on the left fade slightly, like a trace.
            readonly property real age: 1.0 - index / (overlay.barCount - 1)
            width: overlay.barWidth
            radius: width / 2
            anchors.verticalCenter: parent.verticalCenter
            height: {
              var idle = 0.5 + 0.5 * Math.sin(overlay.wavePhase + index * 0.55)
              var floor = overlay.barWidth + Style.space(1) * idle
              return Math.round(floor + (overlay.pillHeight - Style.space(10) - floor) * v)
            }
            color: Commons.Color.popups.text
            opacity: (0.45 + 0.55 * v) * (1.0 - 0.35 * age)

            Behavior on height {
              NumberAnimation { duration: Style.duration(60); easing.type: Easing.OutCubic }
            }
          }
        }
      }
    }

    // 1b. RECORDING but silent for a while: say so instead of a flat line
    Row {
      id: mutedRow
      visible: overlay.micMutedHint
      anchors.centerIn: parent
      spacing: Style.space(6)

      Text {
        textFormat: Text.PlainText
        text: "󰍭"
        color: Commons.Color.warning
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        anchors.verticalCenter: parent.verticalCenter
      }
      Text {
        textFormat: Text.PlainText
        text: overlay.strings.t("pill.muted_mic")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    // 2. TRANSCRIBING / POLISHING: the capsule collapses into a working orb
    Item {
      id: orb
      visible: overlay.isWorking
      anchors.centerIn: parent
      width: Style.space(16)
      height: width

      Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: "transparent"
        border.width: 1.5
        border.color: Qt.alpha(Commons.Color.accent, 0.35)
      }

      // A dot travelling round the ring
      Rectangle {
        width: Style.space(4)
        height: width
        radius: width / 2
        color: Commons.Color.accent
        x: orb.width / 2 + (orb.width / 2 - 0.75) * Math.cos(overlay.wavePhase * 1.4) - width / 2
        y: orb.height / 2 + (orb.height / 2 - 0.75) * Math.sin(overlay.wavePhase * 1.4) - height / 2
      }

      Rectangle {
        visible: overlay.isTranscribing
        anchors.centerIn: parent
        width: Style.space(5)
        height: width
        radius: width / 2
        color: Commons.Color.accent
        opacity: 0.55 + 0.45 * Math.sin(overlay.wavePhase * 2.0)
      }

      Text {
        visible: overlay.isPolishing
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "✦"
        color: Commons.Color.accent
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        opacity: 0.6 + 0.4 * Math.sin(overlay.wavePhase * 1.6)
      }
    }

    // 3. DONE: a check (or clipboard when it was only copied) with a short bloom
    Item {
      visible: overlay.isDone
      anchors.fill: parent

      Rectangle {
        id: bloomRing
        anchors.centerIn: parent
        width: parent.height - Style.space(6)
        height: width
        radius: width / 2
        color: "transparent"
        border.width: 1.5
        border.color: Commons.Color.accent
        opacity: 0.0
      }

      Text {
        id: doneGlyph
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: overlay.copiedOnly ? "󰆏" : "󰄬"
        color: Commons.Color.accent
        font.family: Style.font.family
        font.pixelSize: Style.font.body + 2
      }
    }

    ParallelAnimation {
      id: doneBloom
      NumberAnimation { target: bloomRing; property: "scale"; from: 0.7; to: 1.45; duration: Style.duration(260); easing.type: Easing.OutCubic }
      NumberAnimation { target: bloomRing; property: "opacity"; from: 0.8; to: 0.0; duration: Style.duration(260); easing.type: Easing.OutCubic }
      NumberAnimation { target: doneGlyph; property: "scale"; from: 0.8; to: 1.0; duration: Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    // 4. ERROR: widen and say what went wrong
    Row {
      id: errorRow
      visible: overlay.isError
      anchors.centerIn: parent
      spacing: Style.space(6)

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "󰅖"
        color: Commons.Color.urgent
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, Style.space(210))
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: overlay.errorMessage
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
    }
  }
}
