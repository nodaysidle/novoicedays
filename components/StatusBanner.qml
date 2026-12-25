import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Column {
  id: banners

  required property bool canRetry
  required property bool needsSetup
  required property var envInfo
  required property string errorMessage
  required property string errorCode
  required property var strings

  signal copyExportSnippet(string snippet)
  signal recheckEnvironment()
  signal retryDictation()
  signal openKeysTab()
  signal dismissError()

  property bool copiedFlash: false

  readonly property bool hasError: errorMessage !== ""
  readonly property bool showSetupBanner: needsSetup && !hasError
  readonly property bool missingRecorder: !(envInfo && envInfo.recorder)
  readonly property bool missingDelivery: !envInfo.wtype && !envInfo.wl_copy
  readonly property bool isKeyError: errorCode === "missing_key" || errorCode === "auth"

  visible: hasError || showSetupBanner
  spacing: Style.space(6)

  Timer {
    id: copyFlashTimer
    interval: 1200
    repeat: false
    onTriggered: banners.copiedFlash = false
  }

  // Actionable Setup Banner
  BorderSurface {
    visible: banners.showSetupBanner
    width: parent.width
    implicitHeight: setupCol.implicitHeight + Style.space(14)
    radius: Style.cornerRadius > 0 ? Style.space(6) : 0
    color: Qt.alpha(Commons.Color.warning, 0.12)
    borderSpec: Border.surfaceSpec("popups", "border", Qt.alpha(Commons.Color.warning, 0.45), 1)

    Column {
      id: setupCol
      anchors.fill: parent
      anchors.margins: Style.space(7)
      spacing: Style.space(6)

      RowLayout {
        width: parent.width
        spacing: Style.space(6)

        Text {
          textFormat: Text.PlainText
          text: "󰀪"
          color: Commons.Color.warning
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: banners.strings.t("banner.setup_title")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
        }
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        text: banners.missingRecorder
          ? banners.strings.t("banner.setup_missing_recorder")
          : banners.missingDelivery ? banners.strings.t("banner.setup_missing_delivery")
          : banners.strings.t("banner.setup_missing_key")
        color: Commons.Color.muted
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }

      RowLayout {
        width: parent.width
        spacing: Style.space(6)

        Button {
          visible: !banners.missingRecorder && !banners.missingDelivery
          focusable: true
          bordered: true
          fontSize: Style.font.caption
          verticalPadding: Style.space(3)
          text: banners.copiedFlash ? ("󰄬 " + banners.strings.t("action.copied")) : banners.strings.t("action.copy_export")
          onClicked: {
            banners.copiedFlash = true
            copyFlashTimer.restart()
            banners.copyExportSnippet('set -Ux OPENROUTER_API_KEY "your-key-here"')
          }
        }

        Button {
          focusable: true
          bordered: true
          selected: true
          fontSize: Style.font.caption
          verticalPadding: Style.space(3)
          text: banners.strings.t("action.recheck")
          onClicked: banners.recheckEnvironment()
        }

        Item { Layout.fillWidth: true }
      }
    }
  }

  // Dismissible Error Banner
  BorderSurface {
    visible: banners.hasError
    width: parent.width
    implicitHeight: errCol.implicitHeight + Style.space(14)
    radius: Style.cornerRadius > 0 ? Style.space(6) : 0
    color: Qt.alpha(Commons.Color.urgent, 0.13)
    borderSpec: Border.surfaceSpec("popups", "border", Qt.alpha(Commons.Color.urgent, 0.48), 1)

    Column {
      id: errCol
      anchors.fill: parent
      anchors.margins: Style.space(7)
      spacing: Style.space(6)

      RowLayout {
        width: parent.width
        spacing: Style.space(6)

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          wrapMode: Text.Wrap
          text: banners.errorMessage
          color: Commons.Color.urgent
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        Button {
          focusable: true
          text: "󰅖"
          fontSize: Style.font.caption
          verticalPadding: Style.space(2)
          horizontalPadding: Style.space(4)
          tooltipText: banners.strings.t("action.dismiss")
          onClicked: banners.dismissError()
        }
      }

      RowLayout {
        width: parent.width
        spacing: Style.space(6)

        Button {
          focusable: true
          bordered: true
          fontSize: Style.font.caption
          verticalPadding: Style.space(3)
          text: banners.canRetry ? banners.strings.t("action.retry")
            : banners.isKeyError ? banners.strings.t("action.open_keys") : banners.strings.t("action.record_again")
          onClicked: {
            if (banners.isKeyError && !banners.canRetry) banners.openKeysTab()
            else banners.retryDictation()
          }
        }

        Item { Layout.fillWidth: true }
      }
    }
  }
}
