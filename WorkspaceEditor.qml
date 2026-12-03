import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Inline form to add a workspace or change its number, name and monitor.
BorderSurface {
  id: editor

  property var host: null
  readonly property var seed: host ? host.editorSeed : ({})
  property string monitor: seed && seed.monitor ? seed.monitor : ""

  implicitHeight: form.implicitHeight + contentTopInset + contentBottomInset
  color: "transparent"
  borderSpec: Border.controlSpec("normal", host ? host.foreground : Commons.Color.foreground, Commons.Color.accent)
  padding: Style.space(12)
  radius: Style.cornerRadius

  function submit() {
    editor.host.saveWorkspaceEditor(editor.host.numberFrom(numberField), labelField.text, editor.monitor)
  }

  Keys.onEscapePressed: editor.host.closeEditor()
  Keys.onReturnPressed: editor.submit()
  Keys.onEnterPressed: editor.submit()

  Component.onCompleted: Qt.callLater(function() { labelField.forceActiveFocus() })

  Column {
    id: form
    x: editor.contentLeftInset
    y: editor.contentTopInset
    width: editor.width - editor.contentLeftInset - editor.contentRightInset
    spacing: Style.space(10)

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: editor.seed.title || ""
      color: editor.host.foreground
      font.family: editor.host.fontFamily
      font.pixelSize: Style.font.body
      font.bold: true
      elide: Text.ElideRight
    }

    RowLayout {
      width: parent.width
      spacing: Style.space(8)

      NumberField {
        id: numberField
        Layout.alignment: Qt.AlignBottom
        label: editor.host.t("editor.number")
        value: editor.seed.workspaceId || 1
        from: 1
        to: 99
        fieldWidth: Style.space(84)
        foreground: editor.host.foreground
        fontFamily: editor.host.fontFamily
      }

      Column {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignBottom
        spacing: Style.spacing.labelGap

        Text {
          textFormat: Text.PlainText
          text: editor.host.t("editor.label")
          color: editor.host.dim
          font.family: editor.host.fontFamily
          font.pixelSize: Style.font.bodySmall
        }

        TextField {
          id: labelField
          width: parent.width
          text: editor.seed.label || ""
          placeholderText: editor.host.fill(editor.host.t("workspace.untitled"), editor.seed.workspaceId || 1)
          foreground: editor.host.foreground
          font.family: editor.host.fontFamily
          font.pixelSize: Style.font.body
          maximumLength: 40
          onAccepted: editor.submit()
          Keys.onEscapePressed: editor.host.closeEditor()
        }
      }
    }

    Column {
      width: parent.width
      spacing: Style.spacing.labelGap

      Text {
        textFormat: Text.PlainText
        text: editor.host.t("editor.monitor")
        color: editor.host.dim
        font.family: editor.host.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      ButtonGroup {
        width: parent.width
        options: editor.host.monitorOptions(editor.seed.monitor || "")
        value: editor.monitor
        foreground: editor.host.foreground
        fontFamily: editor.host.fontFamily
        onChanged: function(value) { editor.monitor = value }
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: editor.host.t("editor.monitorHint")
        color: editor.host.dim
        font.family: editor.host.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }
    }

    Text {
      visible: editor.host.editorError !== ""
      width: parent.width
      textFormat: Text.PlainText
      text: editor.host.editorError
      color: editor.host.urgent
      font.family: editor.host.fontFamily
      font.pixelSize: Style.font.bodySmall
      wrapMode: Text.WordWrap
    }

    Item {
      width: parent.width
      implicitHeight: buttons.implicitHeight

      Row {
        id: buttons
        anchors.right: parent.right
        spacing: Style.space(8)

        Button {
          text: editor.host.t("editor.cancel")
          foreground: editor.host.foreground
          fontFamily: editor.host.fontFamily
          bordered: true
          onClicked: editor.host.closeEditor()
        }

        Button {
          text: editor.host.t("editor.save")
          foreground: editor.host.foreground
          fontFamily: editor.host.fontFamily
          bordered: true
          selected: true
          onClicked: editor.submit()
        }
      }
    }
  }
}
