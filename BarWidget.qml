import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "./components"

BarWidget {
  id: root
  moduleName: "arch.novoicedays"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  property bool popupOpen: false
  property string activeTab: "history" // history | pipeline | keys

  property string dictationStatus: "idle" // idle | recording | transcribing | polishing | done | error
  property int recordingStartedAt: 0
  property int elapsedSeconds: 0
  property string stageProvider: ""
  property string polishPreset: "clean"
  property string deliveryMethod: ""
  property string lastText: ""
  property string errorMessage: ""
  property string errorCode: "none"
  property string hotkeyFeedback: ""
  property bool hotkeyFeedbackError: false
  property real micLevel: 0.0

  property bool startPending: false
  property bool stopPending: false
  property bool isPrimaryInstance: true

  property var cfg: ({
    setup_completed: false,
    stt_provider: "mistral",
    stt_model: "voxtral-mini-transcribe-3",
    polish_provider: "none",
    polish_model: "none",
    polish_preset: "clean",
    language: "auto",
    hotkey: "ALT + D",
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
        { value: "voxtral-mini-transcribe-3", label: "Voxtral Mini Transcribe 3" }
      ],
      deepgram: [
        { value: "nova-3", label: "Nova-3" },
        { value: "nova-2", label: "Nova-2" }
      ]
    },
    polish: {
      none: [{ value: "none", label: "Off" }],
      anthropic: [
        { value: "claude-haiku-4-5-20251001", label: "Claude Haiku 4.5 (Fast)" },
        { value: "claude-sonnet-4-5-20250929", label: "Claude Sonnet 4.5" }
      ],
      deepseek: [{ value: "deepseek-chat", label: "DeepSeek Chat (Fast)" }]
    }
  })

  readonly property string scriptPath: Qt.resolvedUrl("novoicedays.py").toString().replace(/^file:\/\//, "")
  property bool statusLoaded: false
  readonly property bool needsSetup: statusLoaded && !envInfo.ready
  readonly property bool isRecording: dictationStatus === "recording"
  readonly property bool isTranscribing: dictationStatus === "transcribing"
  readonly property bool isPolishing: dictationStatus === "polishing"
  readonly property bool isBusy: isTranscribing || isPolishing
  readonly property bool isDone: dictationStatus === "done"
  readonly property bool isError: dictationStatus === "error"
  readonly property bool polishActive: (cfg && cfg.polish_provider && cfg.polish_provider !== "none") ? true : false
  readonly property bool anyTextInputFocused: pipelineTab.textInputFocused || hotkeyKeysTab.textInputFocused

  function computeIsPrimary() {
    if (!bar || typeof bar.moduleWidgets !== "function") return true
    var items = bar.moduleWidgets(moduleName)
    return !items || items.length === 0 || items[0] === root
  }

  onBarChanged: isPrimaryInstance = computeIsPrimary()
  onPopupOpenChanged: {
    if (popupOpen) {
      refreshStatus()
      Qt.callLater(function() { popupScope.forceActiveFocus() })
    }
  }

  function close() {
    popupOpen = false
  }

  function open() {
    popupOpen = true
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

  function barTooltipText() {
    if (isRecording) {
      return neutralizeMarkup(strings.t("tooltip.recording").arg(formatDuration(elapsedSeconds)))
    }
    if (isTranscribing) {
      var sttName = providerDisplayName(stageProvider || cfg.stt_provider) || strings.t("provider.mistral")
      return neutralizeMarkup(strings.t("tooltip.transcribing").arg(sttName))
    }
    if (isPolishing) {
      var polName = providerDisplayName(stageProvider || cfg.polish_provider) || strings.t("section.quick_polish")
      var preName = presetDisplayName(polishPreset || cfg.polish_preset)
      return neutralizeMarkup(strings.t("tooltip.polishing").arg(polName).arg(preName))
    }
    if (isError && errorMessage !== "") {
      return neutralizeMarkup(errorMessage)
    }
    if (needsSetup) {
      return neutralizeMarkup(strings.t("tooltip.setup"))
    }
    return neutralizeMarkup(strings.t("tooltip.idle").arg(cfg.hotkey || "ALT + D"))
  }

  function polishModelOptionsFor(provider) {
    var map = modelsCatalog && modelsCatalog.polish ? modelsCatalog.polish : null
    if (map && map[provider]) return map[provider]
    return [{ value: "none", label: strings.t("provider.none") }]
  }

  // A refresh that arrives mid-read is queued, not dropped: the state can change
  // while a read runs (stop writes "transcribing" ~100 ms after the recorder dies).
  property bool statusRefreshPending: false

  function refreshStatus() {
    isPrimaryInstance = computeIsPrimary()
    if (statusProc.running) {
      statusRefreshPending = true
      return
    }
    statusRefreshPending = false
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
      root.broadcast("refreshStatus")
    })
  }

  function selectPolishProvider(provider) {
    var models = polishModelOptionsFor(provider)
    updateConfig({
      polish_provider: provider,
      polish_model: models && models.length > 0 ? models[0].value : "none"
    })
  }

  function applyHotkey(hk) {
    hotkeyFeedback = ""
    hotkeyFeedbackError = false
    runBackend(["set-hotkey", "--", String(hk || "")], function(res) {
      if (res && res.ok) {
        hotkeyFeedbackError = false
        hotkeyFeedback = res.reloaded
          ? strings.t("feedback.hotkey_reloaded").arg(res.hotkey)
          : strings.t("feedback.hotkey_bound").arg(res.hotkey)
        root.broadcast("refreshStatus")
      } else {
        hotkeyFeedbackError = true
        hotkeyFeedback = (res && res.error) ? String(res.error) : strings.t("feedback.hotkey_failed")
      }
    })
  }

  function toggleDictation() {
    if (isRecording) {
      if (stopPending || stopProc.running) return
      stopPending = true
      dictationStatus = "transcribing"
      stageProvider = (cfg && cfg.stt_provider) ? String(cfg.stt_provider) : "mistral"
      stopProc.command = ["python3", root.scriptPath, "stop"]
      stopProc.running = true
    } else if (!isBusy && !startPending) {
      startPending = true
      errorMessage = ""
      errorCode = "none"
      runBackend(["start"], function() {
        root.startPending = false
        root.broadcast("refreshStatus")
      })
    }
  }

  function cancelDictation() {
    startPending = false
    stopPending = false
    runBackend(["cancel"], function() {
      root.broadcast("refreshStatus")
    })
  }

  function dismissError() {
    errorMessage = ""
    errorCode = "none"
    if (isError) dictationStatus = "idle"
    runBackend(["dismiss-error"], function() {
      root.broadcast("refreshStatus")
    })
  }

  function cyclePolish() {
    runBackend(["cycle-polish"], function() {
      root.broadcast("refreshStatus")
    })
  }

  function pasteLast() {
    if (historyItems && historyItems.length > 0 && historyItems[0].id) {
      root.close()
      runBackend(["type-text", "--delay-ms", "150", "--history-id", String(historyItems[0].id)], null)
    }
  }

  function copySnippet(snippet) {
    Quickshell.execDetached(["wl-copy", "--", String(snippet || "")])
  }

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  ShellIpc {
    target: "arch.novoicedays"
    function refreshState() { root.broadcast("refreshStatus") }
    function toggle() { root.toggleDictation() }
    function cancel() { root.cancelDictation() }
    function cyclePolish() { root.cyclePolish() }
    function pasteLast() { root.pasteLast() }
    function open() { root.open() }
    function close() { root.close() }
  }

  function assignIfChanged(prop, value) {
    if (JSON.stringify(root[prop]) !== JSON.stringify(value)) root[prop] = value
  }

  // Fast status reader
  Process {
    id: statusProc
    onExited: if (root.statusRefreshPending) root.refreshStatus()
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var data = JSON.parse(this.text)
          if (data.config) root.assignIfChanged("cfg", data.config)
          if (data.env) root.assignIfChanged("envInfo", data.env)
          if (data.history) root.assignIfChanged("historyItems", data.history)
          if (data.models) root.assignIfChanged("modelsCatalog", data.models)
          if (data.state) {
            root.dictationStatus = data.state.status || "idle"
            root.recordingStartedAt = data.state.started_at || 0
            root.stageProvider = data.state.stage_provider || ""
            root.polishPreset = data.state.polish_preset || (root.cfg.polish_preset || "clean")
            root.deliveryMethod = data.state.delivery_method || ""
            root.lastText = data.state.last_text || ""
            root.errorMessage = data.state.error || ""
            root.errorCode = data.state.error_code || "none"
            if (root.dictationStatus === "recording" && root.recordingStartedAt > 0) {
              root.elapsedSeconds = Math.max(0, Math.floor(Date.now() / 1000) - root.recordingStartedAt)
            } else {
              root.elapsedSeconds = 0
            }
            if (root.dictationStatus === "done") {
              doneResetTimer.restart()
            } else {
              doneResetTimer.stop()
            }
          }
          root.statusLoaded = true
          pipelineTab.syncFieldsFromConfig()
          hotkeyKeysTab.syncFieldsFromConfig()
        } catch (e) {}
      }
    }
  }

  // Dedicated non-blocking stop Process (long-running STT + polish network I/O)
  Process {
    id: stopProc
    stdout: StdioCollector {
      onStreamFinished: {
        root.stopPending = false
        root.broadcast("refreshStatus")
      }
    }
    onRunningChanged: {
      if (!running && root.stopPending) {
        root.stopPending = false
        root.broadcast("refreshStatus")
      }
    }
  }

  // Fast serialized action Process (start, cancel, copy, type, set-config, set-hotkey, etc.)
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

  // Single-instance live mic RMS stream while recording
  Process {
    id: levelProc
    running: root.isPrimaryInstance && root.isRecording
    command: ["python3", root.scriptPath, "watch-level"]
    stdout: SplitParser {
      onRead: function(line) {
        var val = parseFloat(String(line).trim())
        if (isFinite(val)) {
          root.micLevel = Math.max(0.0, Math.min(1.0, val))
        }
      }
    }
    onRunningChanged: {
      if (!running) root.micLevel = 0.0
    }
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

  // Auto-reset ONLY "done" back to "idle"; errors persist until dismissed
  Timer {
    id: doneResetTimer
    interval: 1700
    repeat: false
    onTriggered: {
      if (root.dictationStatus === "done") {
        root.dictationStatus = "idle"
        if (root.isPrimaryInstance) root.runBackend(["dismiss-error"], null)
      }
    }
  }

  Component.onCompleted: {
    isPrimaryInstance = computeIsPrimary()
    refreshStatus()
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: ""
    labelVisible: false
    hasVisualContent: true
    // Strictly Left + Right only — never bind MiddleButton (used by Kurek)
    pressFeedbackButtons: Qt.LeftButton | Qt.RightButton
    fixedWidth: root.vertical ? -1
      : (root.isRecording ? Style.space(66)
        : (root.isBusy ? Style.space(52)
          : ((root.isDone || root.isError) ? Style.space(44) : Style.bar.iconSlot)))
    active: root.isRecording || root.isError
    tooltipText: root.barTooltipText()

    Behavior on fixedWidth {
      enabled: !root.vertical
      NumberAnimation {
        duration: Style.duration(180)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }

    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.toggleDictation()
      } else if (mouseButton === Qt.LeftButton) {
        root.popupOpen = !root.popupOpen
      }
    }

    Row {
      anchors.centerIn: parent
      spacing: Style.space(4)
      scale: button.pressScale

      AvMonogram {
        anchors.verticalCenter: parent.verticalCenter
        markWidth: Style.space(15)
        markHeight: Style.space(10)
        strokeColor: (root.isRecording || root.isError) ? Commons.Color.urgent
          : (root.needsSetup ? Commons.Color.muted : Commons.Color.accent)
        opacity: root.needsSetup ? 0.72 : (button.tooltipHovered || root.isRecording || root.isBusy ? 1.0 : 0.88)
        polishActive: root.polishActive
        needsSetup: root.needsSetup
      }

      Text {
        visible: !root.vertical && (root.isRecording || root.isBusy || root.isDone || root.isError)
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.isRecording ? root.formatDuration(root.elapsedSeconds)
          : root.isTranscribing ? "STT"
          : root.isPolishing ? "✦"
          : root.isDone ? ((root.deliveryMethod === "clipboard" || root.deliveryMethod === "wl-copy") ? "󰆏" : "󰄬")
          : root.isError ? "󰅖"
          : ""
        color: (root.isRecording || root.isError) ? Commons.Color.urgent : Commons.Color.accent
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.bold: true
      }
    }
  }

  // Calm, single-instance, bar-edge-aware floating pill
  SpeakingPill {
    id: speakingPill
    bar: root.bar
    barSize: root.barSize
    isPrimaryInstance: root.isPrimaryInstance
    dictationStatus: root.dictationStatus
    deliveryMethod: root.deliveryMethod
    errorMessage: root.errorMessage
    micLevel: root.micLevel
    strings: strings
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(436))
    contentHeight: popup.fittedContentHeight(popupLayout.implicitHeight, Style.space(620))

    FocusScope {
      id: popupScope
      width: parent.width
      height: parent.height
      focus: root.popupOpen

      Keys.onEscapePressed: function(event) {
        if (root.isRecording) {
          root.cancelDictation()
        } else {
          root.close()
        }
        event.accepted = true
      }

      Keys.onPressed: function(event) {
        if (root.anyTextInputFocused) return
        if (event.key === Qt.Key_1) {
          root.activeTab = "history"
          event.accepted = true
        } else if (event.key === Qt.Key_2) {
          root.activeTab = "pipeline"
          event.accepted = true
        } else if (event.key === Qt.Key_3) {
          root.activeTab = "keys"
          event.accepted = true
        }
      }

      ColumnLayout {
        id: popupLayout
        anchors.fill: parent
        spacing: Style.space(10)

        // Header Row with cohesive AvMonogram brand mark
        RowLayout {
          Layout.fillWidth: true
          spacing: Style.space(8)

          AvMonogram {
            markWidth: Style.space(20)
            markHeight: Style.space(13)
            showBadges: false
            strokeColor: (root.isRecording || root.isError) ? Commons.Color.urgent : Commons.Color.accent
          }

          Text {
            textFormat: Text.PlainText
            text: strings.t("app.name")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }

          Rectangle {
            radius: Style.cornerRadius > 0 ? Style.space(4) : 0
            color: (root.isRecording || root.isError) ? Qt.alpha(Commons.Color.urgent, 0.18)
              : root.needsSetup ? Qt.alpha(Commons.Color.warning, 0.18)
              : Qt.alpha(Commons.Color.accent, 0.15)
            implicitWidth: statusPillText.implicitWidth + Style.space(12)
            implicitHeight: statusPillText.implicitHeight + Style.space(4)

            Text {
              id: statusPillText
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: root.isRecording ? (strings.t("status.recording") + " " + root.formatDuration(root.elapsedSeconds))
                : root.isTranscribing ? strings.t("status.transcribing")
                : root.isPolishing ? strings.t("status.polishing")
                : root.isDone ? ((root.deliveryMethod === "clipboard" || root.deliveryMethod === "wl-copy")
                  ? strings.t("status.copied") : strings.t("status.done"))
                : root.isError ? strings.t("status.error")
                : root.needsSetup ? strings.t("status.setup")
                : strings.t("status.idle")
              color: (root.isRecording || root.isError) ? Commons.Color.urgent
                : root.needsSetup ? Commons.Color.warning
                : Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
            }
          }

          Item { Layout.fillWidth: true }

          Button {
            visible: root.isRecording || root.isBusy
            focusable: true
            bordered: true
            fontSize: Style.font.caption
            verticalPadding: Style.space(3)
            text: strings.t("action.cancel")
            onClicked: root.cancelDictation()
          }

          Button {
            focusable: true
            bordered: true
            enabled: !root.isBusy
            opacity: root.isBusy ? 0.5 : 1.0
            active: root.isRecording
            accent: root.isRecording ? Commons.Color.urgent : Commons.Color.accent
            fontSize: Style.font.caption
            verticalPadding: Style.space(3)
            text: root.isRecording ? strings.t("action.stop") : strings.t("action.dictate")
            onClicked: root.toggleDictation()
          }
        }

        // Actionable Setup & Dismissible Error Banners
        StatusBanner {
          Layout.fillWidth: true
          needsSetup: root.needsSetup
          envInfo: root.envInfo
          errorMessage: root.errorMessage
          errorCode: root.errorCode
          strings: strings
          onCopyExportSnippet: function(snippet) { root.copySnippet(snippet) }
          onRecheckEnvironment: root.refreshStatus()
          onRetryDictation: root.toggleDictation()
          onOpenKeysTab: root.activeTab = "keys"
          onDismissError: root.dismissError()
        }

        // Always-visible Quick Polish & Preset Strip
        QuickPolishStrip {
          Layout.fillWidth: true
          cfg: root.cfg
          envInfo: root.envInfo
          strings: strings
          onSelectProvider: function(provider) { root.selectPolishProvider(provider) }
          onSelectPreset: function(preset) { root.updateConfig({ polish_preset: preset }) }
          onOpenKeysTab: root.activeTab = "keys"
        }

        PanelSeparator { Layout.fillWidth: true }

        // Segmented Tab Bar (1 / 2 / 3 keyboard shortcuts)
        RowLayout {
          Layout.fillWidth: true
          spacing: Style.space(4)

          Button {
            Layout.fillWidth: true
            focusable: true
            bordered: true
            selected: root.activeTab === "history"
            text: strings.t("tab.history")
            onClicked: root.activeTab = "history"
          }

          Button {
            Layout.fillWidth: true
            focusable: true
            bordered: true
            selected: root.activeTab === "pipeline"
            text: strings.t("tab.pipeline")
            onClicked: root.activeTab = "pipeline"
          }

          Button {
            Layout.fillWidth: true
            focusable: true
            bordered: true
            selected: root.activeTab === "keys"
            text: strings.t("tab.keys")
            onClicked: root.activeTab = "keys"
          }
        }

        // Tab 1: History (own ListView, zero nested Flickable)
        HistoryTab {
          id: historyTab
          visible: root.activeTab === "history"
          Layout.fillWidth: true
          Layout.fillHeight: true
          cfg: root.cfg
          historyItems: root.historyItems
          strings: strings
          onToggleHistoryEnabled: function(enabled) { root.updateConfig({ history_enabled: enabled }) }
          onClearHistory: root.runBackend(["clear-history"], function() { root.broadcast("refreshStatus") })
          onCopyHistoryItem: function(historyId) {
            root.runBackend(["copy-text", "--history-id", historyId], null)
          }
          onTypeHistoryItem: function(historyId) {
            root.close()
            root.runBackend(["type-text", "--delay-ms", "150", "--history-id", historyId], null)
          }
          onDeleteHistoryItem: function(historyId) {
            root.runBackend(["delete-history", historyId], function() { root.broadcast("refreshStatus") })
          }
        }

        // Tab 2: Pipeline (STT, Polish Model, Language, Voice Commands, Hints)
        PipelineTab {
          id: pipelineTab
          visible: root.activeTab === "pipeline"
          Layout.fillWidth: true
          Layout.fillHeight: true
          Layout.preferredHeight: Math.min(Style.space(350), implicitHeight)
          cfg: root.cfg
          envInfo: root.envInfo
          modelsCatalog: root.modelsCatalog
          strings: strings
          onUpdateConfig: function(updates) { root.updateConfig(updates) }
        }

        // Tab 3: Hotkey & Keys
        HotkeyKeysTab {
          id: hotkeyKeysTab
          visible: root.activeTab === "keys"
          Layout.fillWidth: true
          Layout.fillHeight: true
          Layout.preferredHeight: Math.min(Style.space(350), implicitHeight)
          cfg: root.cfg
          envInfo: root.envInfo
          hotkeyFeedback: root.hotkeyFeedback
          hotkeyFeedbackError: root.hotkeyFeedbackError
          strings: strings
          onApplyHotkey: function(hk) { root.applyHotkey(hk) }
          onUpdateConfig: function(updates) { root.updateConfig(updates) }
          onCopyExportSnippet: function(snippet) { root.copySnippet(snippet) }
          onRecheckEnvironment: root.refreshStatus()
        }
      }
    }
  }
}
