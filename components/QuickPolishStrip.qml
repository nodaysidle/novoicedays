import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BorderSurface {
  id: strip

  required property var cfg
  required property var envInfo
  required property var strings

  signal selectProvider(string provider)
  signal selectPreset(string preset)
  signal openKeysTab()

  readonly property string currentProvider: (cfg && cfg.polish_provider) ? String(cfg.polish_provider) : "none"
  readonly property string currentPreset: (cfg && cfg.polish_preset) ? String(cfg.polish_preset) : "clean"
  readonly property bool hasDeepSeekKey: !!(envInfo && envInfo.keys && envInfo.keys.DEEPSEEK_API_KEY)
  readonly property bool hasAnthropicKey: !!(envInfo && envInfo.keys && envInfo.keys.ANTHROPIC_API_KEY)

  function hasKeyFor(provider) {
    if (provider === "deepseek") return hasDeepSeekKey
    if (provider === "anthropic") return hasAnthropicKey
    return true
  }

  function envVarFor(provider) {
    if (provider === "deepseek") return "DEEPSEEK_API_KEY"
    if (provider === "anthropic") return "ANTHROPIC_API_KEY"
    return ""
  }

  implicitHeight: contentCol.implicitHeight + Style.space(14)
  radius: Style.cornerRadius > 0 ? Style.space(6) : 0
  color: Qt.alpha(Commons.Color.popups.text, 0.04)
  borderSpec: Border.surfaceSpec("popups", "border", Qt.alpha(Commons.Color.popups.text, 0.12), 1)

  Column {
    id: contentCol
    anchors.fill: parent
    anchors.margins: Style.space(7)
    spacing: Style.space(6)

    // Row 1: Polish Provider segmented strip
    RowLayout {
      width: parent.width
      spacing: Style.space(6)

      Text {
        textFormat: Text.PlainText
        text: strip.strings.t("section.quick_polish")
        color: Commons.Color.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.bold: true
      }

      RowLayout {
        Layout.fillWidth: true
        spacing: Style.space(4)

        Repeater {
          model: [
            { value: "none", label: strip.strings.t("provider.none") },
            { value: "deepseek", label: strip.strings.t("provider.deepseek") },
            { value: "anthropic", label: strip.strings.t("provider.anthropic") }
          ]

          Button {
            required property var modelData
            readonly property bool keyAvailable: strip.hasKeyFor(modelData.value)

            Layout.fillWidth: true
            focusable: true
            bordered: true
            selected: strip.currentProvider === modelData.value
            text: keyAvailable ? modelData.label : (modelData.label + " 󰌾")
            fontSize: Style.font.caption
            verticalPadding: Style.space(3)
            horizontalPadding: Style.space(6)
            opacity: keyAvailable ? 1.0 : 0.55
            tooltipText: keyAvailable
              ? ""
              : strip.strings.t("banner.key_missing_tooltip").arg(strip.envVarFor(modelData.value))

            onClicked: {
              if (!keyAvailable) {
                strip.openKeysTab()
              } else {
                strip.selectProvider(modelData.value)
              }
            }
          }
        }
      }
    }

    // Row 2: Preset segmented strip (revealed when Polish is active)
    RowLayout {
      visible: strip.currentProvider !== "none"
      width: parent.width
      spacing: Style.space(6)

      Text {
        textFormat: Text.PlainText
        text: strip.strings.t("section.preset")
        color: Commons.Color.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.bold: true
      }

      RowLayout {
        Layout.fillWidth: true
        spacing: Style.space(4)

        Repeater {
          model: [
            { value: "clean", label: strip.strings.t("preset.clean") },
            { value: "concise", label: strip.strings.t("preset.concise") },
            { value: "email", label: strip.strings.t("preset.email") },
            { value: "code", label: strip.strings.t("preset.code") }
          ]

          Button {
            required property var modelData
            Layout.fillWidth: true
            focusable: true
            bordered: true
            selected: strip.currentPreset === modelData.value
            text: modelData.label
            fontSize: Style.font.caption
            verticalPadding: Style.space(3)
            horizontalPadding: Style.space(5)
            onClicked: strip.selectPreset(modelData.value)
          }
        }
      }
    }
  }
}
