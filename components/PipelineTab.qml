import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Flickable {
  id: tab

  required property var cfg
  required property var envInfo
  required property var modelsCatalog
  required property var strings

  signal updateConfig(var updates)

  readonly property bool textInputFocused: hintsField.activeFocus
  property bool commandsExpanded: false
  property bool hintsSavedFlash: false

  contentWidth: width
  contentHeight: contentCol.implicitHeight
  implicitHeight: contentCol.implicitHeight
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  function syncFieldsFromConfig() {
    if (!hintsField.activeFocus && cfg) {
      hintsField.text = (cfg.hints || []).join(", ")
    }
  }

  onCfgChanged: syncFieldsFromConfig()

  function sttModelOptionsFor(provider) {
    var map = modelsCatalog && modelsCatalog.stt ? modelsCatalog.stt : null
    if (map && map[provider]) return map[provider]
    return [{ value: "voxtral-mini-transcribe-3", label: "Voxtral Mini Transcribe 3" }]
  }

  function polishModelOptionsFor(provider) {
    var map = modelsCatalog && modelsCatalog.polish ? modelsCatalog.polish : null
    if (map && map[provider]) return map[provider]
    return [{ value: "none", label: strings.t("provider.none") }]
  }

  function saveHints() {
    tab.updateConfig({ hints: hintsField.text })
    tab.hintsSavedFlash = true
    savedTimer.restart()
  }

  Timer {
    id: savedTimer
    interval: 1400
    repeat: false
    onTriggered: tab.hintsSavedFlash = false
  }

  Column {
    id: contentCol
    width: parent.width
    spacing: Style.space(9)

    // 1. Speech-to-Text provider + model
    PanelSectionHeader {
      width: parent.width
      text: tab.strings.t("section.stt")
      color: Commons.Color.muted
    }

    RowLayout {
      width: parent.width
      spacing: Style.space(6)

      Button {
        readonly property bool hasKey: !!(tab.envInfo && tab.envInfo.keys && tab.envInfo.keys.MISTRAL_API_KEY)
        Layout.fillWidth: true
        focusable: true
        bordered: true
        selected: (tab.cfg.stt_provider || "mistral") === "mistral"
        text: (hasKey ? "● " : "○ ") + tab.strings.t("provider.mistral")
        onClicked: {
          var models = tab.sttModelOptionsFor("mistral")
          tab.updateConfig({ stt_provider: "mistral", stt_model: models[0].value })
        }
      }

      Button {
        readonly property bool hasKey: !!(tab.envInfo && tab.envInfo.keys && tab.envInfo.keys.DEEPGRAM_API_KEY)
        Layout.fillWidth: true
        focusable: true
        bordered: true
        selected: (tab.cfg.stt_provider || "mistral") === "deepgram"
        text: (hasKey ? "● " : "○ ") + tab.strings.t("provider.deepgram")
        onClicked: {
          var models = tab.sttModelOptionsFor("deepgram")
          tab.updateConfig({ stt_provider: "deepgram", stt_model: models[0].value })
        }
      }
    }

    Flow {
      width: parent.width
      spacing: Style.space(5)

      Repeater {
        model: tab.sttModelOptionsFor(tab.cfg.stt_provider || "mistral")
        Button {
          required property var modelData
          focusable: true
          bordered: true
          fontSize: Style.font.caption
          verticalPadding: Style.space(3)
          text: modelData.label
          selected: (tab.cfg.stt_model || "") === modelData.value
          onClicked: tab.updateConfig({ stt_model: modelData.value })
        }
      }
    }

    // 2. Polish model (only when Polish provider != none)
    Column {
      visible: (tab.cfg.polish_provider || "none") !== "none"
      width: parent.width
      spacing: Style.space(6)

      PanelSectionHeader {
        width: parent.width
        text: tab.strings.t("section.polish_model")
        color: Commons.Color.muted
      }

      Flow {
        width: parent.width
        spacing: Style.space(5)

        Repeater {
          model: tab.polishModelOptionsFor(tab.cfg.polish_provider || "none")
          Button {
            required property var modelData
            focusable: true
            bordered: true
            fontSize: Style.font.caption
            verticalPadding: Style.space(3)
            text: modelData.label
            selected: (tab.cfg.polish_model || "") === modelData.value
            onClicked: tab.updateConfig({ polish_model: modelData.value })
          }
        }
      }
    }

    // 3. Language chips
    PanelSectionHeader {
      width: parent.width
      text: tab.strings.t("section.language")
      color: Commons.Color.muted
    }

    Flow {
      width: parent.width
      spacing: Style.space(5)

      Repeater {
        model: [
          { value: "auto", label: tab.strings.t("lang.auto") },
          { value: "en", label: "EN" },
          { value: "it", label: "IT" },
          { value: "sl", label: "SL" },
          { value: "de", label: "DE" },
          { value: "fr", label: "FR" },
          { value: "es", label: "ES" }
        ]

        Button {
          required property var modelData
          focusable: true
          bordered: true
          fontSize: Style.font.caption
          verticalPadding: Style.space(3)
          horizontalPadding: Style.space(7)
          text: modelData.label
          selected: (tab.cfg.language || "auto") === modelData.value
          onClicked: tab.updateConfig({ language: modelData.value })
        }
      }
    }

    PanelSeparator { width: parent.width }

    // 4. Voice commands toggle + collapsible cheat sheet
    RowLayout {
      width: parent.width
      spacing: Style.space(8)

      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: tab.strings.t("label.voice_commands")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      ToggleSwitch {
        checked: tab.cfg.voice_commands !== false
        onToggled: tab.updateConfig({ voice_commands: !(tab.cfg.voice_commands !== false) })
      }
    }

    Column {
      visible: tab.cfg.voice_commands !== false
      width: parent.width
      spacing: Style.space(5)

      Button {
        focusable: true
        fontSize: Style.font.caption
        verticalPadding: Style.space(2)
        horizontalPadding: Style.space(4)
        foreground: Commons.Color.muted
        text: tab.commandsExpanded
          ? (tab.strings.t("action.hide_commands") + " ▴")
          : (tab.strings.t("action.show_commands") + " ▾")
        onClicked: tab.commandsExpanded = !tab.commandsExpanded
      }

      BorderSurface {
        visible: tab.commandsExpanded
        width: parent.width
        implicitHeight: cheatText.implicitHeight + Style.space(12)
        radius: Style.cornerRadius > 0 ? Style.space(5) : 0
        color: Qt.alpha(Commons.Color.popups.text, 0.03)
        borderSpec: Border.surfaceSpec("popups", "border", Qt.alpha(Commons.Color.popups.text, 0.1), 1)

        Text {
          id: cheatText
          anchors.fill: parent
          anchors.margins: Style.space(6)
          textFormat: Text.PlainText
          wrapMode: Text.Wrap
          text: tab.strings.t("commands.hint")
          color: Commons.Color.muted
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }
    }

    // 5. Spelling & phrase hints
    PanelSectionHeader {
      width: parent.width
      text: tab.strings.t("section.hints")
      color: Commons.Color.muted
    }

    RowLayout {
      width: parent.width
      spacing: Style.space(6)

      TextField {
        id: hintsField
        Layout.fillWidth: true
        text: (tab.cfg && tab.cfg.hints ? tab.cfg.hints : []).join(", ")
        placeholderText: tab.strings.t("label.hints_placeholder")
        onAccepted: tab.saveHints()
      }

      Button {
        focusable: true
        bordered: true
        selected: tab.hintsSavedFlash
        text: tab.hintsSavedFlash
          ? ("󰄬 " + tab.strings.t("action.saved"))
          : tab.strings.t("action.save")
        onClicked: tab.saveHints()
      }
    }
  }
}
