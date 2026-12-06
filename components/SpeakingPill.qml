import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

OverlayWindow {
  id: overlay

  required property var bar
  required property int barSize
  required property bool isPrimaryInstance
  required property string dictationStatus
  required property string stageProvider
  required property string polishPreset
  required property string deliveryMethod
  required property string errorMessage
  required property real micLevel
  required property var strings

  readonly property string barPosition: (bar && bar.position) ? String(bar.position) : "top"
  readonly property bool isRecording: dictationStatus === "recording"
  readonly property bool isTranscribing: dictationStatus === "transcribing"
  readonly property bool isPolishing: dictationStatus === "polishing"
  readonly property bool isDone: dictationStatus === "done"
  readonly property bool isError: dictationStatus === "error"

  property bool pillActive: false
  property bool mapped: false
  property real smoothedLevel: 0.0
  property real wavePhase: 0.0
  property real silentSeconds: 0.0
  readonly property bool micMutedHint: isRecording && silentSeconds >= 2.5

  // Keep OverlayWindow mapped until 200ms exit fade finishes
  shown: isPrimaryInstance && mapped
  shownKeyboardFocus: WlrKeyboardFocus.None
  WlrLayershell.namespace: "novoicedays-pill"
  mask: Region {}

  function syncVisibility() {
    if (!isPrimaryInstance) {
      pillActive = false
      mapped = false
      doneHideTimer.stop()
      errorHideTimer.stop()
      unmapTimer.stop()
      return
    }

    if (isRecording || isTranscribing || isPolishing) {
      doneHideTimer.stop()
      errorHideTimer.stop()
      unmapTimer.stop()
      mapped = true
      pillActive = true
    } else if (isDone) {
      errorHideTimer.stop()
      unmapTimer.stop()
      mapped = true
      pillActive = true
      doneHideTimer.restart()
    } else if (isError && errorMessage !== "") {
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

  onIsPrimaryInstanceChanged: syncVisibility()
  onDictationStatusChanged: {
    if (isRecording) {
      silentSeconds = 0.0
      smoothedLevel = 0.0
    }
    syncVisibility()
  }
  onErrorMessageChanged: if (isError) syncVisibility()

  Timer {
    id: doneHideTimer
    interval: 1500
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
    interval: 210
    repeat: false
    onTriggered: {
      if (!overlay.pillActive) overlay.mapped = false
    }
  }

  // Smooth 60fps animation for calm waveform, traveling dots, and breathing sparkle
  FrameAnimation {
    running: overlay.mapped && (overlay.isRecording || overlay.isTranscribing || overlay.isPolishing)
    onTriggered: {
      if (overlay.isRecording) {
        // Calm EMA smoothing so the waveform flows smoothly without jitter
        var target = Math.max(0.0, Math.min(1.0, overlay.micLevel))
        var alpha = target > overlay.smoothedLevel ? 0.28 : 0.14
        overlay.smoothedLevel = overlay.smoothedLevel + (target - overlay.smoothedLevel) * alpha
        overlay.wavePhase += frameTime * 3.6
        if (target < 0.015) {
          overlay.silentSeconds += frameTime
        } else {
          overlay.silentSeconds = 0.0
        }
      } else if (overlay.isTranscribing) {
        overlay.wavePhase += frameTime * 5.2
      } else if (overlay.isPolishing) {
        overlay.wavePhase += frameTime * 3.8
      }
    }
  }

  function providerDisplayName(code) {
    if (code === "mistral") return strings.t("provider.mistral")
    if (code === "deepgram") return strings.t("provider.deepgram")
    if (code === "deepseek") return strings.t("provider.deepseek")
    if (code === "anthropic") return strings.t("provider.anthropic")
    return ""
  }

  function presetDisplayName(code) {
    if (code === "concise") return strings.t("preset.concise")
    if (code === "email") return strings.t("preset.email")
    if (code === "code") return strings.t("preset.code")
    return strings.t("preset.clean")
  }

  readonly property real targetPillWidth: {
    if (isError) return Math.min(Style.space(220), Math.max(Style.space(132), errorRow.implicitWidth + Style.space(20)))
    if (isDone) return Math.max(Style.space(96), doneRow.implicitWidth + Style.space(20))
    if (isPolishing) return Math.max(Style.space(116), polishRow.implicitWidth + Style.space(20))
    if (isTranscribing) return Math.max(Style.space(108), transcribeRow.implicitWidth + Style.space(20))
    return micMutedHint ? Style.space(116) : Style.space(104)
  }

  readonly property real targetPillHeight: isError ? Style.space(24) : Style.space(21)
  readonly property int edgeOffset: barSize + Style.space(6)

  BorderSurface {
    id: pill

    // Dynamic bar-edge-aware anchoring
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
    height: overlay.targetPillHeight
    radius: Math.round(height / 2)

    color: Util.alpha(Commons.Color.background, 0.88)
    borderSpec: Border.surfaceSpec(
      "popups",
      "border",
      overlay.isError ? Qt.alpha(Commons.Color.urgent, 0.55)
        : overlay.isDone ? Qt.alpha(Commons.Color.accent, 0.45)
        : Qt.alpha(Commons.Color.accent, 0.26),
      1
    )

    opacity: overlay.pillActive ? 1.0 : 0.0
    scale: overlay.pillActive ? 1.0 : 0.94

    Behavior on width {
      NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
    }
    Behavior on height {
      NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
    }
    Behavior on opacity {
      NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
    }
    Behavior on scale {
      NumberAnimation {
        duration: Style.duration(180)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }

    // 1. RECORDING: Calm RMS-reactive 11-bar waveform + optional muted-mic hint
    Row {
      visible: overlay.isRecording
      anchors.centerIn: parent
      spacing: Style.space(5)

      // Subtle leading recording dot
      Rectangle {
        width: 4
        height: 4
        radius: 2
        anchors.verticalCenter: parent.verticalCenter
        color: overlay.micMutedHint ? Commons.Color.warning : Commons.Color.urgent
        opacity: overlay.micMutedHint ? 0.85 : (0.55 + 0.45 * Math.sin(overlay.wavePhase * 1.4))
      }

      Row {
        visible: !overlay.micMutedHint
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(3)

        Repeater {
          model: 11
          Rectangle {
            required property int index
            width: 1.5
            radius: 0.75
            anchors.verticalCenter: parent.verticalCenter
            height: {
              var env = Math.sin(((index + 1) / 12.0) * Math.PI)
              var gentle = 0.5 + 0.5 * Math.sin(overlay.wavePhase + index * 0.65)
              var energy = Math.min(1.0, overlay.smoothedLevel * 2.2)
              var baseFloor = Style.space(2.2) + Style.space(1.4) * gentle * env
              var dynamicLift = Style.space(9.0) * energy * (0.45 + 0.55 * gentle) * env
              return Math.min(Style.space(12), baseFloor + dynamicLift)
            }
            color: Qt.alpha(Commons.Color.accent, 0.55 + 0.35 * Math.min(1.0, overlay.smoothedLevel * 2.0))
          }
        }
      }

      Row {
        visible: overlay.micMutedHint
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(4)

        Text {
          textFormat: Text.PlainText
          text: "󰍭"
          color: Commons.Color.warning
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter
        }
        Text {
          textFormat: Text.PlainText
          text: overlay.strings.t("pill.muted_mic")
          color: Commons.Color.muted
          font.family: Style.font.family
          font.pixelSize: Math.max(9, Style.font.caption - 1)
          anchors.verticalCenter: parent.verticalCenter
        }
      }
    }

    // 2. TRANSCRIBING: Gentle traveling wave across 7 dots + provider micro-caption
    Row {
      id: transcribeRow
      visible: overlay.isTranscribing
      anchors.centerIn: parent
      spacing: Style.space(6)

      Row {
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(2.5)
        Repeater {
          model: 7
          Rectangle {
            required property int index
            width: 3
            height: 3
            radius: 1.5
            anchors.verticalCenter: parent.verticalCenter
            color: Commons.Color.accent
            opacity: {
              var wave = 0.5 + 0.5 * Math.sin(overlay.wavePhase - index * 0.55)
              return 0.22 + 0.72 * wave
            }
          }
        }
      }

      Text {
        visible: text !== ""
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: overlay.providerDisplayName(overlay.stageProvider) || overlay.strings.t("status.transcribing")
        color: Commons.Color.muted
        font.family: Style.font.family
        font.pixelSize: Math.max(9, Style.font.caption - 1)
      }
    }

    // 3. POLISHING: Calm breathing sparkle + provider & preset tag
    Row {
      id: polishRow
      visible: overlay.isPolishing
      anchors.centerIn: parent
      spacing: Style.space(5)

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "✦"
        color: Commons.Color.accent
        opacity: 0.45 + 0.55 * (0.5 + 0.5 * Math.sin(overlay.wavePhase))
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: {
          var prov = overlay.providerDisplayName(overlay.stageProvider)
          var preset = overlay.presetDisplayName(overlay.polishPreset)
          return prov ? (prov + " · " + preset) : preset
        }
        color: Commons.Color.muted
        font.family: Style.font.family
        font.pixelSize: Math.max(9, Style.font.caption - 1)
      }
    }

    // 4. DONE: Brief Typed / Copied confirmation
    Row {
      id: doneRow
      visible: overlay.isDone
      anchors.centerIn: parent
      spacing: Style.space(5)

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: (overlay.deliveryMethod === "clipboard" || overlay.deliveryMethod === "wl-copy") ? "󰆏" : "󰄬"
        color: Commons.Color.accent
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: (overlay.deliveryMethod === "clipboard" || overlay.deliveryMethod === "wl-copy")
          ? overlay.strings.t("status.copied")
          : overlay.strings.t("status.done")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Math.max(9, Style.font.caption - 1)
      }
    }

    // 5. ERROR: Compact single-line elided error toast
    Row {
      id: errorRow
      visible: overlay.isError
      anchors.centerIn: parent
      spacing: Style.space(5)

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "󰅖"
        color: Commons.Color.urgent
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, Style.space(184))
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: overlay.errorMessage
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Math.max(9, Style.font.caption - 1)
      }
    }
  }
}
