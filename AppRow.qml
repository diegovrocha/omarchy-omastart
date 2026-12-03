import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// One app inside an expanded workspace: its name over its command, and under
// the cursor the open, edit and remove actions.
Item {
  id: slot

  property var host: null
  property var entry: ({})
  readonly property bool hot: !!host && host.cursorVisible && host.cursorKey === entry.key
  readonly property bool appOpen: !!host && host.isAppOpen(entry)

  implicitHeight: surface.height

  CursorSurface {
    id: surface
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: Style.space(38)
    height: Math.max(Style.space(36), texts.implicitHeight + Style.space(10))
    hasCursor: slot.hot
    foreground: slot.host ? slot.host.foreground : Commons.Color.foreground

    MouseArea {
      id: mouseArea
      anchors.fill: parent
      hoverEnabled: true
      onPositionChanged: function(mouse) { if (slot.host.pointerMoved(mouseArea, mouse)) slot.host.setCursor(slot.entry.key) }
      onClicked: slot.host.setCursor(slot.entry.key)
      onDoubleClicked: slot.host.launchApp(slot.entry.workspaceId, slot.entry.index)
    }

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(6)
      spacing: Style.space(4)

      Text {
        Layout.alignment: Qt.AlignVCenter
        textFormat: Text.PlainText
        text: slot.appOpen ? "\u25CF" : "\u25CB"
        color: slot.appOpen ? slot.host.foreground : slot.host.dim
        font.family: slot.host.fontFamily
        font.pixelSize: Style.font.caption
      }

      Column {
        id: texts
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.alignment: Qt.AlignVCenter
        spacing: Style.space(1)

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: slot.entry.name
          color: slot.host.foreground
          font.family: slot.host.fontFamily
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: slot.entry.cmd
          color: slot.host.dim
          font.family: slot.host.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }

      PanelActionButton {
        visible: slot.hot
        enabled: !slot.entry.first
        iconText: "\u{F005D}"
        tooltipText: slot.host.t("app.moveUp")
        foreground: slot.host.foreground
        hoverColor: slot.host.foreground
        fontFamily: slot.host.fontFamily
        Layout.alignment: Qt.AlignVCenter
        onClicked: slot.host.moveApp(slot.entry.workspaceId, slot.entry.index, -1)
      }

      PanelActionButton {
        visible: slot.hot
        enabled: !slot.entry.last
        iconText: "\u{F0045}"
        tooltipText: slot.host.t("app.moveDown")
        foreground: slot.host.foreground
        hoverColor: slot.host.foreground
        fontFamily: slot.host.fontFamily
        Layout.alignment: Qt.AlignVCenter
        onClicked: slot.host.moveApp(slot.entry.workspaceId, slot.entry.index, 1)
      }

      PanelActionButton {
        visible: slot.hot
        iconText: "\u{F040A}"
        tooltipText: slot.host.t("app.open")
        foreground: slot.host.foreground
        hoverColor: slot.host.foreground
        fontFamily: slot.host.fontFamily
        Layout.alignment: Qt.AlignVCenter
        onClicked: slot.host.launchApp(slot.entry.workspaceId, slot.entry.index)
      }

      PanelActionButton {
        visible: slot.hot
        iconText: "\u{F03EB}"
        tooltipText: slot.host.t("app.edit")
        foreground: slot.host.foreground
        hoverColor: slot.host.foreground
        fontFamily: slot.host.fontFamily
        Layout.alignment: Qt.AlignVCenter
        onClicked: slot.host.openAppEditor(slot.entry.workspaceId, slot.entry.index)
      }

      PanelActionButton {
        visible: slot.hot
        iconText: "\u{F0156}"
        tooltipText: slot.host.t("app.remove")
        foreground: slot.host.foreground
        hoverColor: slot.host.urgent
        fontFamily: slot.host.fontFamily
        Layout.alignment: Qt.AlignVCenter
        onClicked: slot.host.askRemoveApp(slot.entry.workspaceId, slot.entry.index)
      }
    }
  }
}
