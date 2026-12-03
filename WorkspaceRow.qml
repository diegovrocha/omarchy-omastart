import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// One workspace in the list: chevron, number badge, name, the apps it opens
// (while collapsed) and, under the cursor, its actions.
CursorSurface {
  id: row

  // The bar widget (BarWidget.qml) and this row's entry from its rows model.
  property var host: null
  property var entry: ({})
  readonly property bool hot: !!host && host.cursorVisible && host.cursorKey === entry.key
  readonly property int openApps: host ? host.workspaceOpenCount(entry.workspaceId) : 0
  readonly property int closedApps: Math.max(0, (entry.count || 0) - openApps)
  readonly property bool dotted: (entry.count || 0) <= 5

  implicitHeight: Math.max(Style.space(34), content.implicitHeight + Style.space(8))
  hasCursor: hot
  foreground: host ? host.foreground : Commons.Color.foreground

  MouseArea {
    id: mouseArea
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onPositionChanged: function(mouse) { if (row.host.pointerMoved(mouseArea, mouse)) row.host.setCursor(row.entry.key) }
    onClicked: {
      row.host.setCursor(row.entry.key)
      row.host.toggleExpanded(row.entry.workspaceId)
    }
  }

  RowLayout {
    id: content
    anchors.fill: parent
    anchors.leftMargin: Style.space(8)
    anchors.rightMargin: Style.space(6)
    spacing: Style.space(8)

    Text {
      textFormat: Text.PlainText
      text: row.entry.expanded ? "\u{F0140}" : (Commons.I18n.rightToLeft ? "\u{F0141}" : "\u{F0142}")
      color: row.entry.expanded ? row.host.foreground : row.host.dim
      font.family: row.host.fontFamily
      font.pixelSize: Style.font.body
      Layout.alignment: Qt.AlignVCenter
    }

    BorderSurface {
      Layout.alignment: Qt.AlignVCenter
      Layout.preferredWidth: Math.max(Style.space(22), badgeText.implicitWidth + Style.space(10))
      Layout.preferredHeight: Style.space(22)
      color: "transparent"
      borderSpec: Border.controlSpec("normal", row.host.foreground, Commons.Color.accent)
      radius: Style.cornerRadius

      Text {
        id: badgeText
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: Commons.I18n.formatNumber(row.entry.workspaceId)
        color: row.host.foreground
        font.family: row.host.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.bold: true
      }
    }

    Text {
      textFormat: Text.PlainText
      text: row.entry.label
      color: row.host.foreground
      font.family: row.host.fontFamily
      font.pixelSize: Style.font.body
      font.bold: true
      elide: Text.ElideRight
      Layout.alignment: Qt.AlignVCenter
      Layout.maximumWidth: content.width * 0.45
    }

    Text {
      textFormat: Text.PlainText
      text: row.entry.expanded ? "" : row.entry.summary
      color: row.host.dim
      font.family: row.host.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
      Layout.fillWidth: true
      Layout.minimumWidth: 0
      Layout.alignment: Qt.AlignVCenter
    }

    Text {
      visible: !row.hot && row.entry.monitor !== ""
      textFormat: Text.PlainText
      text: row.entry.monitor
      color: row.host.dim
      font.family: row.host.fontFamily
      font.pixelSize: Style.font.caption
      Layout.alignment: Qt.AlignVCenter
    }

    // ● open, ○ not open; a count instead past five apps.
    Row {
      visible: !row.hot && row.entry.count > 0
      Layout.alignment: Qt.AlignVCenter
      spacing: Style.space(2)

      Text {
        textFormat: Text.PlainText
        text: row.dotted ? "\u25CF".repeat(row.openApps) : row.host.num(row.openApps) + "/" + row.host.num(row.entry.count)
        color: row.host.foreground
        font.family: row.host.fontFamily
        font.pixelSize: Style.font.caption
      }

      Text {
        visible: row.dotted
        textFormat: Text.PlainText
        text: "\u25CB".repeat(row.closedApps)
        color: row.host.dim
        font.family: row.host.fontFamily
        font.pixelSize: Style.font.caption
      }
    }

    PanelActionButton {
      visible: row.hot
      enabled: row.entry.upId > 0
      iconText: "\u{F005D}"
      tooltipText: row.entry.upId > 0 ? row.host.fill(row.host.t("workspace.moveUp"), row.host.num(row.entry.upId)) : ""
      foreground: row.host.foreground
      hoverColor: row.host.foreground
      fontFamily: row.host.fontFamily
      Layout.alignment: Qt.AlignVCenter
      onClicked: row.host.moveWorkspace(row.entry.workspaceId, -1)
    }

    PanelActionButton {
      visible: row.hot
      enabled: row.entry.downId > 0
      iconText: "\u{F0045}"
      tooltipText: row.entry.downId > 0 ? row.host.fill(row.host.t("workspace.moveDown"), row.host.num(row.entry.downId)) : ""
      foreground: row.host.foreground
      hoverColor: row.host.foreground
      fontFamily: row.host.fontFamily
      Layout.alignment: Qt.AlignVCenter
      onClicked: row.host.moveWorkspace(row.entry.workspaceId, 1)
    }

    PanelActionButton {
      visible: row.hot && row.entry.count > 0
      iconText: "\u{F040A}"
      tooltipText: row.host.t("workspace.open")
      foreground: row.host.foreground
      hoverColor: row.host.foreground
      fontFamily: row.host.fontFamily
      Layout.alignment: Qt.AlignVCenter
      onClicked: row.host.launchWorkspace(row.entry.workspaceId)
    }

    PanelActionButton {
      visible: row.hot
      iconText: "\u{F03EB}"
      tooltipText: row.host.t("workspace.edit")
      foreground: row.host.foreground
      hoverColor: row.host.foreground
      fontFamily: row.host.fontFamily
      Layout.alignment: Qt.AlignVCenter
      onClicked: row.host.openWorkspaceEditor(row.entry.workspaceId)
    }

    PanelActionButton {
      visible: row.hot
      iconText: "\u{F0156}"
      tooltipText: row.host.t("workspace.remove")
      foreground: row.host.foreground
      hoverColor: row.host.urgent
      fontFamily: row.host.fontFamily
      Layout.alignment: Qt.AlignVCenter
      onClicked: row.host.askRemoveWorkspace(row.entry.workspaceId)
    }
  }
}
