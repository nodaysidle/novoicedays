import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

ColumnLayout {
  id: tab
  required property var cfg
  required property var strings
  property var source: null
  property bool editing: false
  property bool saving: false
  property string error: ""
  readonly property bool textInputFocused: heard.activeFocus || preferred.activeFocus
  signal remember(string heard, string preferred, string itemId)
  signal removeHint(string hint)
  spacing: Style.space(8)

  function reset() {
    source = null
    heard.clear()
    preferred.clear()
    error = ""
    editing = false
  }

  function startCorrection(item) {
    reset()
    source = item
    editing = true
    Qt.callLater(function() { heard.forceActiveFocus() })
  }

  function submit() {
    if (!save.enabled) return
    saving = true
    remember(heard.text.trim(), preferred.text.trim(), source ? source.id : "")
  }

  Text {
    visible: !tab.editing
    Layout.fillWidth: true
    textFormat: Text.PlainText
    text: tab.strings.t("vocab.help")
    color: Commons.Color.muted
    wrapMode: Text.Wrap
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
  }
  Button {
    visible: !tab.editing
    focusable: true
    bordered: true
    text: tab.strings.t("vocab.add")
    onClicked: tab.startCorrection(null)
  }
  Flickable {
    id: quote
    visible: !!tab.source
    Layout.fillWidth: true
    Layout.preferredHeight: Math.min(Style.space(86), contentHeight)
    contentHeight: original.implicitHeight
    contentWidth: width
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    TextEdit {
      id: original
      width: quote.width
      readOnly: true
      selectByMouse: true
      wrapMode: TextEdit.Wrap
      textFormat: TextEdit.PlainText
      text: tab.source ? tab.source.text : ""
      color: Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      onSelectedTextChanged: if (selectedText) heard.text = selectedText.trim()
    }
  }
  TextField {
    id: heard
    visible: tab.editing
    Layout.fillWidth: true
    maximumLength: 80
    placeholderText: tab.strings.t(tab.source ? "vocab.heard" : "vocab.optional")
    onAccepted: preferred.forceActiveFocus()
  }
  TextField {
    id: preferred
    visible: tab.editing
    Layout.fillWidth: true
    maximumLength: 80
    placeholderText: tab.strings.t("vocab.preferred")
    onAccepted: tab.submit()
  }
  Text {
    visible: !!tab.error
    Layout.fillWidth: true
    textFormat: Text.PlainText
    text: tab.error
    wrapMode: Text.Wrap
    color: Commons.Color.urgent
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
  }
  RowLayout {
    visible: tab.editing
    Button {
      id: save
      focusable: true
      selected: true
      enabled: !tab.saving && !!preferred.text.trim() && (!tab.source || !!heard.text.trim())
      opacity: enabled ? 1 : 0.5
      text: tab.strings.t("vocab.remember")
      onClicked: tab.submit()
    }
    Button {
      focusable: true
      enabled: !tab.saving
      text: tab.strings.t("action.cancel")
      onClicked: tab.reset()
    }
  }
  ListView {
    Layout.fillWidth: true
    Layout.fillHeight: true
    clip: true
    model: tab.cfg.hints
    boundsBehavior: Flickable.StopAtBounds
    delegate: RowLayout {
      required property string modelData
      width: ListView.view.width
      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: modelData.replace("->", "→")
        wrapMode: Text.Wrap
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }
      Button {
        focusable: true
        text: "󰩺"
        tooltipText: tab.strings.t("action.delete")
        onClicked: tab.removeHint(modelData)
      }
    }
  }
}
