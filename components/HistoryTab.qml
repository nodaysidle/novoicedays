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

  required property var models
  signal correct(var item)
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
    var model = tab.models.find(m => m.value === item.model)
    var lang = String(item.language || "").toLowerCase().split("-")[0]
    var shortLang = ({eng:"en", english:"en", slv:"sl", slovenian:"sl", ita:"it", italian:"it"})[lang] || lang
    if (shortLang) parts.push(shortLang === "auto" ? strings.t("lang.auto") : shortLang.toUpperCase())
    var stt = model ? model.label : providerLabel(item.provider)
    if (stt) parts.push(stt)
    if (item.polish && item.polish !== "none") {
      var pol = "✦"
      var pre = presetLabel(item.polish_preset)
      parts.push(pre ? (pol + " · " + pre) : pol)
    }
    if (item.words && Number(item.words) > 0) {
      parts.push(strings.t("label.words_short").arg(String(item.words)))
    }
    return parts.join(" · ")
  }

  RowLayout {
    visible: tab.historyItems.length > 0
    Layout.fillWidth: true
    Text {
      Layout.fillWidth: true
      textFormat: Text.PlainText
      text: tab.cfg.history_enabled ? tab.strings.t("history.local") : tab.strings.t("empty.history_off")
      color: Commons.Color.muted
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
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

    delegate: Item {
      id: rowCard
      required property var modelData
      property bool expanded: false
      property bool copiedFlash: false
      readonly property string itemId: String(modelData.id || "")
      width: ListView.view.width
      implicitHeight: itemCol.implicitHeight + Style.space(12)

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

        RowLayout {
          width: parent.width
          spacing: Style.space(2)
          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            elide: Text.ElideRight
            text: tab.metadataLine(rowCard.modelData)
            color: Commons.Color.muted
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
          Button {
            focusable: true
            fontSize: Style.font.caption
            horizontalPadding: Style.space(4)
            verticalPadding: Style.space(2)
            text: tab.strings.t("action.correct")
            foreground: Commons.Color.accent
            onClicked: tab.correct(rowCard.modelData)
          }
          Button {
            focusable: true
            fontSize: Style.font.caption
            verticalPadding: Style.space(2)
            horizontalPadding: Style.space(5)
            text: "󰌌"
            tooltipText: tab.strings.t("action.type_again")
            onClicked: tab.typeHistoryItem(rowCard.itemId)
          }

          Button {
            focusable: true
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

        Text {
          width: parent.width
          textFormat: Text.PlainText
          wrapMode: Text.Wrap
          maximumLineCount: rowCard.expanded ? 10000 : 3
          elide: Text.ElideRight
          text: String(rowCard.modelData.text || "")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: rowCard.expanded = !rowCard.expanded
          }
        }
        PanelSeparator { width: parent.width }
      }
    }
  }
}
