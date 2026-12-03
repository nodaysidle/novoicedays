import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "arch.novoicedays"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  property bool popupOpen: false
  property string activeTab: "history"

  property string dictationStatus: "idle" // idle | recording | processing | done | error
  property int recordingStartedAt: 0
  property int elapsedSeconds: 0
  property string lastText: ""
  property string errorMessage: ""
  property string hotkeyFeedback: ""

  property var cfg: ({
    setup_completed: false,
    stt_provider: "mistral",
    stt_model: "voxtral-mini-transcribe-3-0",
    polish_provider: "none",
    polish_model: "none",
    language: "auto",
    hotkey: "SUPER + D",
    paste_mode: "wtype",
    voice_commands: true,
    history_enabled: true,
    hints: ["Omarchy", "Quickshell", "Hyprland", "NovoiceDays"]
  })

  property var envInfo: ({
    recorder: true,
    wtype: true,
    wl_copy: true,
    keys: {
      MISTRAL_API_KEY: false,
      DEEPGRAM_API_KEY: false,
      ANTHROPIC_API_KEY: false,
      DEEPSEEK_API_KEY: false
    },
    ready: false
  })

  property var historyItems: []
  property var modelsCatalog: ({
    stt: {
      mistral: [
        { value: "voxtral-mini-transcribe-3-0", label: "Voxtral Mini 3.0 (Fastest)" },
        { value: "voxtral-mini-latest", label: "Voxtral Mini (Latest)" },
        { value: "voxtral-small-transcribe-3-0", label: "Voxtral Small 3.0" }
      ],
      deepgram: [
        { value: "nova-3", label: "Nova-3" },
        { value: "nova-2", label: "Nova-2" }
      ]
    },
    polish: {
      none: [{ value: "none", label: "Off (Raw + Voice Commands)" }],
      anthropic: [
        { value: "claude-haiku-5-5", label: "Claude Haiku 5.5 (Fast)" },
        { value: "claude-sonnet-5-5", label: "Claude Sonnet 5.5" }
      ],
      deepseek: [{ value: "deepseek-chat", label: "DeepSeek Chat (Fast)" }]
    }
  })

  readonly property string scriptPath: Qt.resolvedUrl("novoicedays.py").toString().replace(/^file:\/\//, "")
  property bool statusLoaded: false
  readonly property bool needsSetup: statusLoaded && !envInfo.ready
  readonly property bool isRecording: dictationStatus === "recording"
  readonly property bool isProcessing: dictationStatus === "processing"
  readonly property bool isError: dictationStatus === "error"
  readonly property bool pillVisible: isRecording || isProcessing || dictationStatus === "done" || isError
  property real wavePhase: 0

  function close() {
    popupOpen = false
  }

  function open() {
    popupOpen = true
    refreshStatus()
  }

  function neutralizeMarkup(str) {
    if (!str) return ""
    return String(str).replace(/</g, "\u2039").replace(/>/g, "\u203a")
  }

  function formatDuration(sec) {
    var s = Math.max(0, Math.floor(sec))
    var m = Math.floor(s / 60)
    var rem = s % 60
    return m + ":" + (rem < 10 ? "0" + rem : String(rem))
  }

  function formatTimestamp(ts) {
    if (!ts) return ""
    var d = new Date(ts * 1000)
    return d.toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), Locale.ShortFormat)
  }

  function barLabelText() {
    if (isRecording) return "󰑊 " + formatDuration(elapsedSeconds)
    if (isProcessing) return "󰔟"
    if (dictationStatus === "done") return "󰄬"
    if (isError || !envInfo.ready) return "󰍭"
    return "󰍬"
  }

  function barTooltipText() {
    if (isRecording) return neutralizeMarkup(strings.t("tooltip.recording").arg(formatDuration(elapsedSeconds)))
    if (isProcessing) return neutralizeMarkup(strings.t("tooltip.processing"))
    if (isError && errorMessage !== "") return neutralizeMarkup(errorMessage)
    return neutralizeMarkup(strings.t("tooltip.idle").arg(cfg.hotkey || "SUPER + D"))
  }

  function sttModelOptionsFor(provider) {
    var map = modelsCatalog && modelsCatalog.stt ? modelsCatalog.stt : null
    if (map && map[provider]) return map[provider]
    return [{ value: "nova-3", label: "Nova-3" }]
  }

  function polishModelOptionsFor(provider) {
    var map = modelsCatalog && modelsCatalog.polish ? modelsCatalog.polish : null
    if (map && map[provider]) return map[provider]
    return [{ value: "none", label: "Off" }]
  }

  function refreshStatus() {
    if (statusProc.running) return
    statusProc.command = ["python3", root.scriptPath, "status"]
    statusProc.running = true
  }

  property var actionQueue: []

  function runBackend(args, onDoneCallback) {
    actionQueue.push({ args: args, cb: onDoneCallback || null })
    drainActionQueue()
  }

  function drainActionQueue() {
    if (actionProc.running || actionQueue.length === 0) return
    var next = actionQueue.shift()
    actionProc.pendingCallback = next.cb
    actionProc.command = ["python3", root.scriptPath].concat(next.args)
    actionProc.running = true
  }

  function updateConfig(updates) {
    runBackend(["set-config", "--json", JSON.stringify(updates)], function(res) {
      if (res && res.config) root.cfg = res.config
      refreshStatus()
    })
  }

  function applyHotkey(hk) {
    hotkeyFeedback = ""
    runBackend(["set-hotkey", hk], function(res) {
      if (res && res.ok) {
        hotkeyFeedback = "Bound: " + res.hotkey + (res.reloaded ? " (Hyprland reloaded)" : "")
        refreshStatus()
      } else {
        hotkeyFeedback = (res && res.error) ? res.error : "Failed to set hotkey"
      }
    })
  }

  function toggleDictation() {
    if (isRecording) {
      dictationStatus = "processing"
      runBackend(["stop"], function() { refreshStatus() })
    } else if (!isProcessing) {
      runBackend(["start"], function() { refreshStatus() })
    }
  }

  function cancelDictation() {
    runBackend(["cancel"], function() { refreshStatus() })
  }

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  ShellIpc {
    target: "arch.novoicedays"
    function refreshState() {
      root.broadcast("refreshStatus")
    }
    function toggle() {
      root.toggleDictation()
    }
    function open() {
      root.open()
    }
    function close() {
      root.close()
    }
  }

  Process {
    id: statusProc
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var data = JSON.parse(this.text)
          if (data.config) root.cfg = data.config
          if (data.env) root.envInfo = data.env
          if (data.history) root.historyItems = data.history
          if (data.models) root.modelsCatalog = data.models
          if (data.state) {
            root.dictationStatus = data.state.status || "idle"
            root.recordingStartedAt = data.state.started_at || 0
            root.lastText = data.state.last_text || ""
            root.errorMessage = data.state.error || ""
            if (root.dictationStatus === "recording" && root.recordingStartedAt > 0) {
              root.elapsedSeconds = Math.max(0, Math.floor(Date.now() / 1000) - root.recordingStartedAt)
            } else {
              root.elapsedSeconds = 0
            }
            if (root.dictationStatus === "done" || root.dictationStatus === "error") {
              doneResetTimer.restart()
            }
          }
          root.statusLoaded = true
          if (data.config) {
            if (typeof hintsField !== "undefined" && hintsField && !hintsField.activeFocus) {
              hintsField.text = (data.config.hints || []).join(", ")
            }
            if (typeof hotkeyField !== "undefined" && hotkeyField && !hotkeyField.activeFocus) {
              hotkeyField.text = data.config.hotkey || "ALT + D"
            }
          }
        } catch (e) {}
      }
    }
  }

  Process {
    id: actionProc
    property var pendingCallback: null
    stdout: StdioCollector {
      onStreamFinished: {
        var parsed = null
        try {
          parsed = JSON.parse(this.text)
        } catch (e) {}
        var cb = actionProc.pendingCallback
        actionProc.pendingCallback = null
        if (cb) cb(parsed)
        root.drainActionQueue()
      }
    }
  }

  FrameAnimation {
    running: root.isRecording
    onTriggered: root.wavePhase += frameTime * 7.0
  }

  Timer {
    id: recTimer
    interval: 500
    repeat: true
    running: root.isRecording
    onTriggered: {
      if (root.recordingStartedAt > 0) {
        root.elapsedSeconds = Math.max(0, Math.floor(Date.now() / 1000) - root.recordingStartedAt)
      }
    }
  }

  Timer {
    id: doneResetTimer
    interval: 2200
    repeat: false
    onTriggered: {
      if (root.dictationStatus === "done" || root.dictationStatus === "error") {
        root.dictationStatus = "idle"
        root.errorMessage = ""
      }
    }
  }

  Component.onCompleted: {
    refreshStatus()
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: ""
    labelVisible: false
    hasVisualContent: true
    fixedWidth: root.isRecording ? Style.space(62) : (root.isProcessing ? Style.space(40) : Style.bar.iconSlot)
    active: root.isRecording || root.isError
    tooltipText: root.barTooltipText()
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.toggleDictation()
      } else {
        root.popupOpen = !root.popupOpen
        if (root.popupOpen) root.refreshStatus()
      }
    }

    Row {
      anchors.centerIn: parent
      spacing: Style.space(4)
      scale: button.pressScale

      // Innovative geometric AV monogram in theme accent green, sized to match bar icons
      Canvas {
        id: avLogo
        width: Style.space(15)
        height: Style.space(10)
        anchors.verticalCenter: parent.verticalCenter
        property color strokeColor: (root.isRecording || root.isError) ? Commons.Color.urgent : Commons.Color.accent
        onStrokeColorChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Component.onCompleted: requestPaint()

        onPaint: {
          var ctx = getContext("2d")
          ctx.clearRect(0, 0, width, height)
          ctx.strokeStyle = strokeColor
          ctx.fillStyle = strokeColor
          ctx.lineWidth = Math.max(1.35, width * 0.095)
          ctx.lineCap = "round"
          ctx.lineJoin = "round"

          var w = width
          var h = height
          var padY = h * 0.12
          var botY = h - padY
          var midY = h * 0.62

          // Interlocking geometric A + V monogram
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

          // V interlocking beside A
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

      Text {
        visible: root.isRecording || root.isProcessing
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.isRecording ? root.formatDuration(root.elapsedSeconds) : "…"
        color: root.isRecording ? Commons.Color.urgent : Commons.Color.accent
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.bold: true
      }
    }
  }

  // Slim, longer rounded floating pill below the bar: muted accent waves only, no text
  OverlayWindow {
    id: speakingPillWindow
    shown: root.isRecording || root.isProcessing
    shownKeyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "novoicedays-pill"
    mask: Region {}

    BorderSurface {
      id: speakingPill
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.top: parent.top
      anchors.topMargin: root.barSize + Style.space(6)
      width: Style.space(96)
      height: Style.space(18)
      color: Util.alpha(Commons.Color.background, 0.92)
      borderSpec: Border.surfaceSpec("popups", "border", Qt.alpha(Commons.Color.accent, 0.35), 1)
      radius: Math.round(height / 2)
      opacity: (root.isRecording || root.isProcessing) ? 1 : 0
      scale: (root.isRecording || root.isProcessing) ? 1 : 0.95

      Behavior on opacity {
        NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
      }
      Behavior on scale {
        NumberAnimation {
          duration: Style.duration(160)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
      }

      Row {
        id: waveRow
        anchors.centerIn: parent
        spacing: Style.space(4)

        Repeater {
          model: 11
          Rectangle {
            required property int index
            width: 1.5
            height: {
              if (root.isProcessing) {
                return Style.space(3)
              }
              var t = root.wavePhase
              var envelope = Math.sin(((index + 1) / 12.0) * Math.PI)
              var wave = 0.5 + 0.5 * Math.sin(t + index * 0.85) * Math.cos(t * 0.55 - index * 0.35)
              return Style.space(2.5) + Style.space(8.5) * wave * envelope
            }
            radius: 0.75
            anchors.verticalCenter: parent.verticalCenter
            color: Qt.alpha(Commons.Color.accent, root.isProcessing ? 0.4 : 0.75)
          }
        }
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(420))
    contentHeight: popup.fittedContentHeight(mainScroll.contentHeight, Style.space(640))

    Flickable {
      id: mainScroll
      width: parent.width
      height: parent.height
      contentWidth: width
      contentHeight: mainColumn.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds

    Column {
      id: mainColumn
      width: parent.width
      spacing: Style.space(10)

      // Header Row
      RowLayout {
        width: parent.width
        spacing: Style.space(8)

        Text {
          textFormat: Text.PlainText
          text: "󰍬 " + strings.t("app.name")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }

        Rectangle {
          radius: Style.cornerRadius > 0 ? Style.space(4) : 0
          color: root.isRecording ? Qt.alpha(Commons.Color.urgent, 0.2)
               : root.isError ? Qt.alpha(Commons.Color.urgent, 0.2)
               : Qt.alpha(Commons.Color.accent, 0.16)
          implicitWidth: statusPillText.implicitWidth + Style.space(12)
          implicitHeight: statusPillText.implicitHeight + Style.space(4)

          Text {
            id: statusPillText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.isRecording ? (strings.t("status.recording") + " " + root.formatDuration(root.elapsedSeconds))
                : root.isProcessing ? strings.t("status.processing")
                : root.dictationStatus === "done" ? strings.t("status.done")
                : root.isError ? strings.t("status.error")
                : root.needsSetup ? strings.t("status.setup")
                : strings.t("status.idle")
            color: root.isRecording || root.isError ? Commons.Color.urgent : Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
          }
        }

        Item { Layout.fillWidth: true }

        Button {
          visible: root.isRecording
          text: strings.t("action.cancel")
          bordered: true
          onClicked: root.cancelDictation()
        }

        Button {
          text: root.isRecording ? strings.t("action.stop") : strings.t("action.dictate")
          active: root.isRecording
          bordered: true
          onClicked: root.toggleDictation()
        }
      }

      // Error banner if present
      Rectangle {
        visible: root.errorMessage !== ""
        width: parent.width
        implicitHeight: errText.implicitHeight + Style.space(10)
        radius: Style.cornerRadius > 0 ? Style.space(6) : 0
        color: Qt.alpha(Commons.Color.urgent, 0.14)
        border.width: 1
        border.color: Qt.alpha(Commons.Color.urgent, 0.5)

        Text {
          id: errText
          anchors.fill: parent
          anchors.margins: Style.space(5)
          textFormat: Text.PlainText
          wrapMode: Text.Wrap
          text: root.errorMessage
          color: Commons.Color.urgent
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }

      PanelSeparator { width: parent.width }

      // MAIN TABBED VIEW
      Column {
        id: mainView
        width: parent.width
        spacing: Style.space(8)

        // Tab Bar
        RowLayout {
          width: parent.width
          spacing: Style.space(4)

          Button {
            Layout.fillWidth: true
            text: strings.t("tab.dictate")
            selected: root.activeTab === "history"
            bordered: true
            onClicked: root.activeTab = "history"
          }
          Button {
            Layout.fillWidth: true
            text: strings.t("tab.models")
            selected: root.activeTab === "models"
            bordered: true
            onClicked: root.activeTab = "models"
          }
          Button {
            Layout.fillWidth: true
            text: strings.t("tab.hotkey")
            selected: root.activeTab === "hotkey"
            bordered: true
            onClicked: root.activeTab = "hotkey"
          }
        }

        // TAB 1: HISTORY & LATEST TRANSCRIPT
        Column {
          visible: root.activeTab === "history"
          width: parent.width
          spacing: Style.space(8)

          RowLayout {
            width: parent.width
            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: strings.t("label.history_enabled")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }
            ToggleSwitch {
              checked: root.cfg.history_enabled !== false
              onToggled: root.updateConfig({ history_enabled: !(root.cfg.history_enabled !== false) })
            }
          }

          // Latest transcript card
          Rectangle {
            visible: root.lastText !== ""
            width: parent.width
            implicitHeight: latestCol.implicitHeight + Style.space(12)
            radius: Style.cornerRadius > 0 ? Style.space(6) : 0
            color: Qt.alpha(Commons.Color.accent, 0.08)
            border.width: 1
            border.color: Qt.alpha(Commons.Color.accent, 0.3)

            Column {
              id: latestCol
              anchors.fill: parent
              anchors.margins: Style.space(6)
              spacing: Style.space(6)

              RowLayout {
                width: parent.width
                Text {
                  Layout.fillWidth: true
                  textFormat: Text.PlainText
                  text: strings.t("label.last_transcript")
                  color: Commons.Color.accent
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }
                Button {
                  text: strings.t("action.copy")
                  bordered: true
                  onClicked: root.runBackend(["copy-text", root.lastText], null)
                }
                Button {
                  text: strings.t("action.type_again")
                  bordered: true
                  onClicked: {
                    root.close()
                    root.runBackend(["type-text", root.lastText], null)
                  }
                }
              }

              Text {
                width: parent.width
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 4
                elide: Text.ElideRight
                text: root.lastText
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
              }
            }
          }

          RowLayout {
            width: parent.width
            PanelSectionHeader {
              Layout.fillWidth: true
              text: strings.t("label.recent_history")
            }
            Button {
              visible: root.historyItems.length > 0
              text: strings.t("action.clear")
              bordered: true
              onClicked: root.runBackend(["clear-history"], function() { root.refreshStatus() })
            }
          }

          Text {
            visible: root.historyItems.length === 0
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: root.cfg.history_enabled === false
              ? strings.t("empty.history_off")
              : strings.t("empty.history").arg(root.cfg.hotkey || "SUPER + D")
            color: Qt.darker(Commons.Color.popups.text, 1.45)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }

          ListView {
            visible: root.historyItems.length > 0
            width: parent.width
            height: Math.min(Style.space(220), contentHeight)
            clip: true
            spacing: Style.space(6)
            model: root.historyItems
            delegate: Rectangle {
              required property var modelData
              width: ListView.view.width
              implicitHeight: histCol.implicitHeight + Style.space(10)
              radius: Style.cornerRadius > 0 ? Style.space(6) : 0
              color: Qt.alpha(Commons.Color.popups.text, 0.05)
              border.width: 1
              border.color: Qt.alpha(Commons.Color.popups.text, 0.12)

              Column {
                id: histCol
                anchors.fill: parent
                anchors.margins: Style.space(5)
                spacing: Style.space(4)

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  wrapMode: Text.Wrap
                  maximumLineCount: 3
                  elide: Text.ElideRight
                  text: String(modelData.text || "")
                  color: Commons.Color.popups.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                }

                RowLayout {
                  width: parent.width
                  spacing: Style.space(6)
                  Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: root.formatTimestamp(modelData.timestamp) + " · " + String(modelData.provider || "")
                    color: Qt.darker(Commons.Color.popups.text, 1.5)
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                  }
                  Button {
                    text: "󰆏"
                    tooltipText: strings.t("action.copy")
                    onClicked: root.runBackend(["copy-text", String(modelData.text || "")], null)
                  }
                  Button {
                    text: "󰩺"
                    onClicked: root.runBackend(["delete-history", String(modelData.id || "")], function() { root.refreshStatus() })
                  }
                }
              }
            }
          }
        }

        // TAB 2: MODELS, VOICE COMMANDS & HINTS
        Column {
          visible: root.activeTab === "models"
          width: parent.width
          spacing: Style.space(8)

          PanelSectionHeader {
            width: parent.width
            text: strings.t("setup.stt")
          }

          RowLayout {
            width: parent.width
            spacing: Style.space(6)
            Button {
              Layout.fillWidth: true
              text: "Mistral"
              selected: (root.cfg.stt_provider || "mistral") === "mistral"
              bordered: true
              onClicked: {
                var models = root.sttModelOptionsFor("mistral")
                root.updateConfig({ stt_provider: "mistral", stt_model: models[0].value })
              }
            }
            Button {
              Layout.fillWidth: true
              text: "Deepgram"
              selected: (root.cfg.stt_provider || "mistral") === "deepgram"
              bordered: true
              onClicked: {
                var models = root.sttModelOptionsFor("deepgram")
                root.updateConfig({ stt_provider: "deepgram", stt_model: models[0].value })
              }
            }
          }

          Flow {
            width: parent.width
            spacing: Style.space(6)
            Repeater {
              model: root.sttModelOptionsFor(root.cfg.stt_provider || "mistral")
              Button {
                required property var modelData
                text: modelData.label
                selected: (root.cfg.stt_model || "") === modelData.value
                bordered: true
                onClicked: root.updateConfig({ stt_model: modelData.value })
              }
            }
          }

          PanelSectionHeader {
            width: parent.width
            text: strings.t("setup.polish")
          }

          RowLayout {
            width: parent.width
            spacing: Style.space(6)
            Repeater {
              model: [
                { value: "none", label: "Off" },
                { value: "anthropic", label: "Anthropic" },
                { value: "deepseek", label: "DeepSeek" }
              ]
              Button {
                required property var modelData
                Layout.fillWidth: true
                text: modelData.label
                selected: (root.cfg.polish_provider || "none") === modelData.value
                bordered: true
                onClicked: {
                  var models = root.polishModelOptionsFor(modelData.value)
                  root.updateConfig({ polish_provider: modelData.value, polish_model: models[0].value })
                }
              }
            }
          }

          Flow {
            visible: (root.cfg.polish_provider || "none") !== "none"
            width: parent.width
            spacing: Style.space(6)
            Repeater {
              model: root.polishModelOptionsFor(root.cfg.polish_provider || "none")
              Button {
                required property var modelData
                text: modelData.label
                selected: (root.cfg.polish_model || "") === modelData.value
                bordered: true
                onClicked: root.updateConfig({ polish_model: modelData.value })
              }
            }
          }

          PanelSectionHeader {
            width: parent.width
            text: strings.t("label.language")
          }

          Flow {
            width: parent.width
            spacing: Style.space(6)
            Repeater {
              model: [
                { value: "auto", label: "Auto" },
                { value: "en", label: "EN" },
                { value: "it", label: "IT" },
                { value: "sl", label: "SL" },
                { value: "de", label: "DE" },
                { value: "fr", label: "FR" },
                { value: "es", label: "ES" }
              ]
              Button {
                required property var modelData
                text: modelData.label
                selected: (root.cfg.language || "auto") === modelData.value
                bordered: true
                onClicked: root.updateConfig({ language: modelData.value })
              }
            }
          }

          RowLayout {
            width: parent.width
            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: strings.t("label.voice_commands")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }
            ToggleSwitch {
              checked: root.cfg.voice_commands !== false
              onToggled: root.updateConfig({ voice_commands: !(root.cfg.voice_commands !== false) })
            }
          }

          Text {
            visible: root.cfg.voice_commands !== false
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: strings.t("commands.hint")
            color: Qt.darker(Commons.Color.popups.text, 1.45)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }

          PanelSectionHeader {
            width: parent.width
            text: strings.t("label.hints")
          }

          RowLayout {
            width: parent.width
            spacing: Style.space(6)
            TextField {
              id: hintsField
              Layout.fillWidth: true
              text: (root.cfg.hints || []).join(", ")
              placeholderText: "Omarchy, Quickshell, omarky -> Omarchy"
              onAccepted: root.updateConfig({ hints: hintsField.text })
            }
            Button {
              text: "Save"
              bordered: true
              onClicked: root.updateConfig({ hints: hintsField.text })
            }
          }
        }

        // TAB 3: HOTKEY & SETUP
        Column {
          visible: root.activeTab === "hotkey"
          width: parent.width
          spacing: Style.space(8)

          PanelSectionHeader {
            width: parent.width
            text: strings.t("label.hotkey")
          }

          RowLayout {
            width: parent.width
            spacing: Style.space(6)
            TextField {
              id: hotkeyField
              Layout.fillWidth: true
              text: root.cfg.hotkey || "SUPER + D"
              placeholderText: "SUPER + D"
              onAccepted: root.applyHotkey(hotkeyField.text)
            }
            Button {
              text: strings.t("action.apply_hotkey")
              selected: true
              bordered: true
              onClicked: root.applyHotkey(hotkeyField.text)
            }
          }

          // Quick preset chips
          RowLayout {
            width: parent.width
            spacing: Style.space(4)
            Repeater {
              model: ["ALT + D", "SUPER + R", "SUPER + SHIFT + D", "F11"]
              Button {
                required property string modelData
                Layout.fillWidth: true
                text: modelData
                selected: (root.cfg.hotkey || "") === modelData
                bordered: true
                onClicked: {
                  hotkeyField.text = modelData
                  root.applyHotkey(modelData)
                }
              }
            }
          }

          Text {
            visible: root.hotkeyFeedback !== ""
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: root.hotkeyFeedback
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }

          RowLayout {
            width: parent.width
            spacing: Style.space(6)
            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: strings.t("label.paste_mode")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }
            Button {
              text: "wtype"
              selected: (root.cfg.paste_mode || "wtype") === "wtype"
              bordered: true
              onClicked: root.updateConfig({ paste_mode: "wtype" })
            }
            Button {
              text: "Clipboard"
              selected: (root.cfg.paste_mode || "wtype") === "clipboard"
              bordered: true
              onClicked: root.updateConfig({ paste_mode: "clipboard" })
            }
          }

          PanelSeparator { width: parent.width }

          PanelSectionHeader {
            width: parent.width
            text: strings.t("setup.checks")
          }

          GridLayout {
            width: parent.width
            columns: 2
            columnSpacing: Style.space(10)
            rowSpacing: Style.space(4)

            Text {
              textFormat: Text.PlainText
              text: (root.envInfo.recorder ? "󰄬 " : "󰅖 ") + "Audio (pw-record)"
              color: root.envInfo.recorder ? Commons.Color.accent : Commons.Color.urgent
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
            Text {
              textFormat: Text.PlainText
              text: (root.envInfo.wtype ? "󰄬 " : "󰅖 ") + "Typing (wtype)"
              color: root.envInfo.wtype ? Commons.Color.accent : Commons.Color.urgent
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
            Text {
              textFormat: Text.PlainText
              text: (root.envInfo.keys && root.envInfo.keys.DEEPGRAM_API_KEY ? "󰄬 " : "○ ") + "DEEPGRAM_API_KEY"
              color: (root.envInfo.keys && root.envInfo.keys.DEEPGRAM_API_KEY) ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.5)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
            Text {
              textFormat: Text.PlainText
              text: (root.envInfo.keys && root.envInfo.keys.MISTRAL_API_KEY ? "󰄬 " : "○ ") + "MISTRAL_API_KEY"
              color: (root.envInfo.keys && root.envInfo.keys.MISTRAL_API_KEY) ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.5)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
            Text {
              textFormat: Text.PlainText
              text: (root.envInfo.keys && root.envInfo.keys.ANTHROPIC_API_KEY ? "󰄬 " : "○ ") + "ANTHROPIC_API_KEY"
              color: (root.envInfo.keys && root.envInfo.keys.ANTHROPIC_API_KEY) ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.5)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
            Text {
              textFormat: Text.PlainText
              text: (root.envInfo.keys && root.envInfo.keys.DEEPSEEK_API_KEY ? "󰄬 " : "○ ") + "DEEPSEEK_API_KEY"
              color: (root.envInfo.keys && root.envInfo.keys.DEEPSEEK_API_KEY) ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.5)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }
        }
      }
    }
    }
  }
}
