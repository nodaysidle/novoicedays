import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

ColumnLayout {
  id: tab

  required property var cfg
  required property var historyItems
  required property var strings

  signal toggleHistoryEnabled(bool enabled)
  signal clearHistory()
  signal copyHistoryItem(string historyId)
  signal typeHistoryItem(string historyId)
  signal deleteHistoryItem(string historyId)

  property bool confirmClear: false

  spacing: Style.space(8)

  Timer {
    id: confirmClearTimer
    interval: 3000
    repeat: false
    onTriggered: tab.confirmClear = false
  }

  function formatTimestamp(ts) {
    if (!ts) return ""
    var d = new Date(ts * 1000)
    return d.toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), Locale.ShortFormat)
  }

  function providerLabel(code) {
    if (code === "mistral") return strings.t("provider.mistral")
    if (code === "deepgram") return strings.t("provider.deepgram")
    if (code === "deepseek") return strings.t("provider.deepseek")
    if (code === "anthropic") return strings.t("provider.anthropic")
    return code ? String(code) : ""
  }

  function presetLabel(code) {
    if (code === "concise") return strings.t("preset.concise")
    if (code === "email") return strings.t("preset.email")
    if (code === "code") return strings.t("preset.code")
    if (code === "clean") return strings.t("preset.clean")
    return ""
  }

  function metadataLine(item) {
    var parts = []
    var ts = formatTimestamp(item.timestamp)
    if (ts) parts.push(ts)
    var stt = providerLabel(item.provider)
    if (stt) parts.push(stt)
    if (item.polish && item.polish !== "none") {
      var pol = providerLabel(item.polish)
      var pre = presetLabel(item.polish_preset)
      parts.push(pre ? (pol + " · " + pre) : pol)
    }
    if (item.words && Number(item.words) > 0) {
      parts.push(strings.t("label.words_short").arg(String(item.words)))
    }
    return parts.join(" · ")
  }

  // Controls row: privacy toggle + guarded clear button
  RowLayout {
    Layout.fillWidth: true
    spacing: Style.space(8)

    Text {
      Layout.fillWidth: true
      textFormat: Text.PlainText
      elide: Text.ElideRight
      text: tab.strings.t("label.history_enabled")
      color: Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }

    ToggleSwitch {
      checked: tab.cfg.history_enabled !== false
      onToggled: tab.toggleHistoryEnabled(!(tab.cfg.history_enabled !== false))
    }

    Button {
      visible: tab.historyItems.length > 0
      focusable: true
      bordered: true
      active: tab.confirmClear
      accent: tab.confirmClear ? Commons.Color.urgent : Commons.Color.accent
      fontSize: Style.font.caption
      verticalPadding: Style.space(3)
      horizontalPadding: Style.space(7)
      text: tab.confirmClear ? tab.strings.t("action.confirm_clear") : tab.strings.t("action.clear")
      onClicked: {
        if (!tab.confirmClear) {
          tab.confirmClear = true
          confirmClearTimer.restart()
        } else {
          tab.confirmClear = false
          confirmClearTimer.stop()
          tab.clearHistory()
        }
      }
    }
  }

  // Empty state
  BorderSurface {
    visible: tab.historyItems.length === 0
    Layout.fillWidth: true
    implicitHeight: emptyText.implicitHeight + Style.space(20)
    radius: Style.cornerRadius > 0 ? Style.space(6) : 0
    color: Qt.alpha(Commons.Color.popups.text, 0.03)
    borderSpec: Border.surfaceSpec("popups", "border", Qt.alpha(Commons.Color.popups.text, 0.1), 1)

    Text {
      id: emptyText
      anchors.fill: parent
      anchors.margins: Style.space(10)
      textFormat: Text.PlainText
      wrapMode: Text.Wrap
      horizontalAlignment: Text.AlignHCenter
      text: tab.cfg.history_enabled === false
        ? tab.strings.t("empty.history_off")
        : tab.strings.t("empty.history").arg(tab.cfg.hotkey || "ALT + D")
      color: Commons.Color.muted
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
  }

  // Deduplicated scrollable history ListView (no outer Flickable!)
  ListView {
    id: listView
    visible: tab.historyItems.length > 0
    Layout.fillWidth: true
    Layout.fillHeight: true
    Layout.preferredHeight: Math.min(Style.space(300), Math.max(Style.space(96), contentHeight))
    clip: true
    spacing: Style.space(6)
    boundsBehavior: Flickable.StopAtBounds
    model: tab.historyItems

    delegate: BorderSurface {
      id: rowCard
      required property var modelData
      required property int index

      property bool expanded: false
      property bool copiedFlash: false
      readonly property bool isLatest: index === 0
      readonly property string itemId: String(modelData.id || "")

      width: ListView.view ? ListView.view.width : 0
      implicitHeight: itemCol.implicitHeight + Style.space(14)
      radius: Style.cornerRadius > 0 ? Style.space(6) : 0
      color: isLatest
        ? Qt.alpha(Commons.Color.accent, 0.07)
        : Qt.alpha(Commons.Color.popups.text, 0.04)
      borderSpec: Border.surfaceSpec(
        "popups",
        "border",
        isLatest ? Qt.alpha(Commons.Color.accent, 0.34) : Qt.alpha(Commons.Color.popups.text, 0.12),
        1
      )

      Timer {
        id: rowCopyTimer
        interval: 1200
        repeat: false
        onTriggered: rowCard.copiedFlash = false
      }

      Column {
        id: itemCol
        anchors.fill: parent
        anchors.margins: Style.space(7)
        spacing: Style.space(5)

        // Clickable transcript text (click to expand / collapse)
        Item {
          width: parent.width
          implicitHeight: transcriptText.implicitHeight

          Text {
            id: transcriptText
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            maximumLineCount: rowCard.expanded ? 0 : 3
            elide: Text.ElideRight
            text: String(rowCard.modelData.text || "")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: rowCard.expanded = !rowCard.expanded
          }
        }

        // Metadata + action buttons row
        RowLayout {
          width: parent.width
          spacing: Style.space(5)

          Rectangle {
            visible: rowCard.isLatest
            radius: Style.cornerRadius > 0 ? Style.space(3) : 0
            color: Qt.alpha(Commons.Color.accent, 0.18)
            implicitWidth: latestTag.implicitWidth + Style.space(8)
            implicitHeight: latestTag.implicitHeight + Style.space(2)

            Text {
              id: latestTag
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: tab.strings.t("label.latest")
              color: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Style.font.caption - 1)
              font.bold: true
            }
          }

          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            elide: Text.ElideRight
            text: tab.metadataLine(rowCard.modelData)
            color: Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Math.max(9, Style.font.caption - 1)
          }

          Button {
            focusable: true
            bordered: true
            fontSize: Style.font.caption
            verticalPadding: Style.space(2)
            horizontalPadding: Style.space(6)
            text: tab.strings.t("action.type_again")
            tooltipText: tab.strings.t("action.type_again")
            onClicked: tab.typeHistoryItem(rowCard.itemId)
          }

          Button {
            focusable: true
            bordered: true
            fontSize: Style.font.caption
            verticalPadding: Style.space(2)
            horizontalPadding: Style.space(5)
            text: rowCard.copiedFlash ? "󰄬" : "󰆏"
            foreground: rowCard.copiedFlash ? Commons.Color.accent : Commons.Color.popups.text
            tooltipText: rowCard.copiedFlash ? tab.strings.t("action.copied") : tab.strings.t("action.copy")
            onClicked: {
              rowCard.copiedFlash = true
              rowCopyTimer.restart()
              tab.copyHistoryItem(rowCard.itemId)
            }
          }

          Button {
            focusable: true
            fontSize: Style.font.caption
            verticalPadding: Style.space(2)
            horizontalPadding: Style.space(4)
            text: "󰩺"
            tooltipText: tab.strings.t("action.delete")
            onClicked: tab.deleteHistoryItem(rowCard.itemId)
          }
        }
      }
    }
  }
}
