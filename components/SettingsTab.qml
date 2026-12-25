import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Flickable {
  id: tab

  required property var cfg
  required property var envInfo
  required property string hotkeyFeedback
  required property bool hotkeyFeedbackError
  required property var strings

  property bool commandsExpanded: false
  signal applyHotkey(string hotkey)
  signal updateConfig(var updates)
  signal copyExportSnippet(string snippet)
  signal recheckEnvironment()

  readonly property bool textInputFocused: hotkeyField.activeFocus

  contentWidth: width
  onVisibleChanged: if (!visible) contentY = 0
  contentHeight: contentCol.implicitHeight
  implicitHeight: contentCol.implicitHeight
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  function syncFieldsFromConfig() {
    if (!hotkeyField.activeFocus && cfg) {
      hotkeyField.text = cfg.hotkey || "ALT + D"
    }
  }

  onCfgChanged: syncFieldsFromConfig()

  Column {
    id: contentCol
    width: parent.width
    spacing: Style.space(9)

    Dropdown {
      visible: tab.cfg.stt_model === "microsoft/mai-transcribe-2.5"
      width: parent.width
      label: tab.strings.t("section.style")
      options: [
        {value: "clean", label: tab.strings.t("style.clean")},
        {value: "verbatim", label: tab.strings.t("style.verbatim")}
      ]
      value: tab.cfg.transcribe_style || "clean"
      onChanged: value => tab.updateConfig({transcribe_style: value})
    }

    Dropdown {
      width: parent.width
      label: tab.strings.t("section.quick_polish")
      options: ["none", "clean", "concise", "email", "code"].map(p => ({
        value: p, label: p === "none" ? tab.strings.t("provider.none") : tab.strings.t("preset." + p)
      }))
      value: tab.cfg.polish_provider === "none" ? "none" : tab.cfg.polish_preset
      onChanged: value => tab.updateConfig(value === "none" ? {polish_provider: "none"}
        : {polish_provider: "openrouter", polish_preset: value})
    }

    Repeater {
      model: ["history_enabled", "retry_audio"]
      RowLayout {
        required property string modelData
        width: parent.width
        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: tab.strings.t("label." + modelData)
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          wrapMode: Text.Wrap
        }
        ToggleSwitch {
          checked: !!tab.cfg[modelData]
          onToggled: {
            var change = {}
            change[modelData] = !tab.cfg[modelData]
            tab.updateConfig(change)
          }
        }
      }
    }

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

    PanelSeparator { width: parent.width }

    // 1. Push-to-Talk Hotkey
    PanelSectionHeader {
      width: parent.width
      text: tab.strings.t("section.hotkey")
      color: Commons.Color.muted
    }

    RowLayout {
      width: parent.width
      spacing: Style.space(6)

      TextField {
        id: hotkeyField
        Layout.fillWidth: true
        text: (tab.cfg && tab.cfg.hotkey) ? tab.cfg.hotkey : "ALT + D"
        placeholderText: tab.strings.t("label.hotkey_placeholder")
        onAccepted: tab.applyHotkey(hotkeyField.text)
      }

      Button {
        focusable: true
        selected: true
        bordered: true
        text: tab.strings.t("action.apply_hotkey")
        onClicked: tab.applyHotkey(hotkeyField.text)
      }
    }

    // Quick hotkey preset chips (wrapping Flow prevents horizontal squeezing)
    Flow {
      width: parent.width
      spacing: Style.space(5)

      Repeater {
        model: ["ALT + D", "SUPER + D", "SUPER + R", "F11"]
        Button {
          required property string modelData
          focusable: true
          bordered: true
          fontSize: Style.font.caption
          verticalPadding: Style.space(3)
          horizontalPadding: Style.space(8)
          text: modelData
          selected: (tab.cfg.hotkey || "ALT + D") === modelData
          onClicked: {
            hotkeyField.text = modelData
            tab.applyHotkey(modelData)
          }
        }
      }
    }

    Text {
      visible: tab.hotkeyFeedback !== ""
      width: parent.width
      textFormat: Text.PlainText
      wrapMode: Text.Wrap
      text: tab.hotkeyFeedback
      color: tab.hotkeyFeedbackError ? Commons.Color.urgent : Commons.Color.accent
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }

    // 2. Text Injection Mode
    RowLayout {
      width: parent.width
      spacing: Style.space(6)

      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: tab.strings.t("label.paste_mode")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      Button {
        focusable: true
        bordered: true
        fontSize: Style.font.caption
        verticalPadding: Style.space(3)
        text: tab.strings.t("paste.wtype")
        selected: (tab.cfg.paste_mode || "wtype") === "wtype"
        onClicked: tab.updateConfig({ paste_mode: "wtype" })
      }

      Button {
        focusable: true
        bordered: true
        fontSize: Style.font.caption
        verticalPadding: Style.space(3)
        text: tab.strings.t("paste.clipboard")
        selected: (tab.cfg.paste_mode || "wtype") === "clipboard"
        onClicked: tab.updateConfig({ paste_mode: "clipboard" })
      }
    }

    PanelSeparator { width: parent.width }

    // 3. System & API Keys Checklist
    RowLayout {
      width: parent.width
      spacing: Style.space(6)

      PanelSectionHeader {
        Layout.fillWidth: true
        text: tab.strings.t("section.checks")
        color: Commons.Color.muted
      }

      Button {
        focusable: true
        bordered: true
        fontSize: Style.font.caption
        verticalPadding: Style.space(2)
        horizontalPadding: Style.space(7)
        text: tab.strings.t("action.recheck")
        onClicked: tab.recheckEnvironment()
      }
    }

    // System binaries status chips
    Flow {
      width: parent.width
      spacing: Style.space(6)

      Repeater {
        model: [
          { ok: !!(tab.envInfo && tab.envInfo.recorder), label: tab.strings.t("check.recorder"), critical: true },
          { ok: !!(tab.envInfo && tab.envInfo.wtype), label: tab.strings.t("check.wtype"), critical: false },
          { ok: !!(tab.envInfo && tab.envInfo.wl_copy), label: tab.strings.t("check.wl_copy"), critical: false }
        ]

        BorderSurface {
          required property var modelData
          implicitWidth: sysRow.implicitWidth + Style.space(12)
          implicitHeight: sysRow.implicitHeight + Style.space(6)
          radius: Style.cornerRadius > 0 ? Style.space(4) : 0
          color: Qt.alpha(Commons.Color.popups.text, 0.04)
          borderSpec: Border.surfaceSpec(
            "popups",
            "border",
            modelData.ok ? Qt.alpha(Commons.Color.accent, 0.25)
              : (modelData.critical ? Qt.alpha(Commons.Color.urgent, 0.45) : Qt.alpha(Commons.Color.warning, 0.35)),
            1
          )

          Row {
            id: sysRow
            anchors.centerIn: parent
            spacing: Style.space(4)

            Text {
              textFormat: Text.PlainText
              text: modelData.ok ? "󰄬" : "󰅖"
              color: modelData.ok ? Commons.Color.accent
                : (modelData.critical ? Commons.Color.urgent : Commons.Color.warning)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }

            Text {
              textFormat: Text.PlainText
              text: modelData.label
              color: modelData.ok ? Commons.Color.popups.text : Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }
        }
      }
    }

    // API Keys list with per-key Copy fish export
    Column {
      width: parent.width
      spacing: Style.space(5)

      Repeater {
        model: [
          { key: "OPENROUTER_API_KEY" }
        ]

        BorderSurface {
          id: keyRowCard
          required property var modelData
          readonly property bool present: !!(tab.envInfo && tab.envInfo.keys && tab.envInfo.keys[modelData.key])
          property bool copiedFlash: false

          width: parent.width
          implicitHeight: keyRow.implicitHeight + Style.space(8)
          radius: Style.cornerRadius > 0 ? Style.space(5) : 0
          color: Qt.alpha(Commons.Color.popups.text, 0.03)
          borderSpec: Border.surfaceSpec("popups", "border", Qt.alpha(Commons.Color.popups.text, 0.1), 1)

          Timer {
            id: keyCopyTimer
            interval: 1200
            repeat: false
            onTriggered: keyRowCard.copiedFlash = false
          }

          RowLayout {
            id: keyRow
            anchors.fill: parent
            anchors.leftMargin: Style.space(8)
            anchors.rightMargin: Style.space(6)
            spacing: Style.space(6)

            Text {
              textFormat: Text.PlainText
              text: keyRowCard.present ? "󰄬" : "○"
              color: keyRowCard.present ? Commons.Color.accent : Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }

            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              elide: Text.ElideRight
              text: keyRowCard.modelData.key
              color: keyRowCard.present ? Commons.Color.popups.text : Commons.Color.muted
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }

            Button {
              focusable: true
              bordered: true
              fontSize: Math.max(9, Style.font.caption - 1)
              verticalPadding: Style.space(2)
              horizontalPadding: Style.space(6)
              text: keyRowCard.copiedFlash
                ? ("󰄬 " + tab.strings.t("action.copied"))
                : tab.strings.t("action.copy_export")
              onClicked: {
                keyRowCard.copiedFlash = true
                keyCopyTimer.restart()
                tab.copyExportSnippet('set -Ux ' + keyRowCard.modelData.key + ' "your-key-here"')
              }
            }
          }
        }
      }
    }
  }
}
