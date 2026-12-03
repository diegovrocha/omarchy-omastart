import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// "+ Add app to …" under an expanded workspace, or "+ New workspace" at the
// end of the list.
Item {
  id: slot

  property var host: null
  property var entry: ({})
  readonly property bool hot: !!host && host.cursorVisible && host.cursorKey === entry.key
  readonly property bool nested: entry.kind === "addApp"

  implicitHeight: surface.height

  CursorSurface {
    id: surface
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: slot.nested ? Style.space(38) : 0
    height: Style.space(30)
    hasCursor: slot.hot
    bordered: !slot.nested
    foreground: slot.host ? slot.host.foreground : Commons.Color.foreground

    MouseArea {
      id: mouseArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onPositionChanged: function(mouse) { if (slot.host.pointerMoved(mouseArea, mouse)) slot.host.setCursor(slot.entry.key) }
      onClicked: slot.host.activateKey(slot.entry.key)
    }

    Row {
      anchors.left: parent.left
      anchors.leftMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(8)

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "\u{F0415}"
        color: slot.hot ? slot.host.foreground : slot.host.dim
        font.family: slot.host.fontFamily
        font.pixelSize: Style.font.body
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: slot.nested ? slot.host.fill(slot.host.t("app.add"), slot.entry.label) : slot.host.t("workspace.new")
        color: slot.hot ? slot.host.foreground : slot.host.dim
        font.family: slot.host.fontFamily
        font.pixelSize: Style.font.bodySmall
      }
    }
  }
}
