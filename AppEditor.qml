import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Inline form for an app. A new app starts with a search of the installed
// apps (what Omarchy's menu lists): Return adds the highlighted one with its
// name, command and window class. "Type the command by hand", Tab, or
// editing an app shows the fields instead. Escape cancels.
BorderSurface {
  id: editor

  property var host: null
  readonly property var seed: host ? host.editorSeed : ({})
  property bool manual: !!(seed && seed.cmd)
  property int selected: 0
  readonly property var results: manual || !host ? [] : host.searchApps(searchField.text)

  onResultsChanged: selected = 0

  implicitHeight: form.implicitHeight + contentTopInset + contentBottomInset
  color: "transparent"
  borderSpec: Border.controlSpec("normal", host ? host.foreground : Commons.Color.foreground, Commons.Color.accent)
  padding: Style.space(12)
  radius: Style.cornerRadius

  function pick(index) {
    var app = editor.results[index]
    if (!app) return
    editor.host.saveAppEditor(app.name, app.cmd, editor.seed.workspaceId || 1, app.cls)
  }

  function submit() {
    if (!editor.manual) {
      editor.pick(editor.selected)
      return
    }
    editor.host.saveAppEditor(nameField.text, cmdField.text, editor.host.numberFrom(workspaceField), classField.text)
  }

  function goManual() {
    editor.manual = true
    Qt.callLater(function() { nameField.forceActiveFocus() })
  }

  Keys.onEscapePressed: editor.host.closeEditor()
  Keys.onReturnPressed: editor.submit()
  Keys.onEnterPressed: editor.submit()

  Component.onCompleted: Qt.callLater(function() {
    if (!editor.manual) searchField.forceActiveFocus()
    else if (editor.seed.name) cmdField.forceActiveFocus()
    else nameField.forceActiveFocus()
  })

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

    // --- Pick an installed app.

    Column {
      visible: !editor.manual
      width: parent.width
      spacing: Style.space(8)

      TextField {
        id: searchField
        width: parent.width
        placeholderText: editor.host.t("picker.search")
        foreground: editor.host.foreground
        font.family: editor.host.fontFamily
        font.pixelSize: Style.font.body
        maximumLength: 60
        onAccepted: editor.pick(editor.selected)
        Keys.onEscapePressed: editor.host.closeEditor()
        Keys.onDownPressed: editor.selected = Math.min(editor.results.length - 1, editor.selected + 1)
        Keys.onUpPressed: editor.selected = Math.max(0, editor.selected - 1)
        Keys.onTabPressed: editor.goManual()
      }

      Column {
        width: parent.width
        spacing: Style.space(2)

        Repeater {
          model: editor.results

          delegate: CursorSurface {
            id: result
            required property var modelData
            required property int index

            width: parent.width
            height: Style.space(40)
            hasCursor: index === editor.selected
            foreground: editor.host.foreground

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onPositionChanged: editor.selected = result.index
              onClicked: editor.pick(result.index)
            }

            Row {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.leftMargin: Style.space(8)
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(10)

              Item {
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(24)
                height: Style.space(24)

                Image {
                  id: appIcon
                  anchors.fill: parent
                  source: editor.host.iconSource(result.modelData.icon)
                  sourceSize.width: 48
                  sourceSize.height: 48
                  fillMode: Image.PreserveAspectFit
                  asynchronous: true
                  visible: status === Image.Ready
                }

                Text {
                  anchors.centerIn: parent
                  visible: appIcon.status !== Image.Ready
                  textFormat: Text.PlainText
                  text: result.modelData.name.charAt(0).toUpperCase()
                  color: editor.host.dim
                  font.family: editor.host.fontFamily
                  font.pixelSize: Style.font.body
                  font.bold: true
                }
              }

              Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - Style.space(34)
                spacing: Style.space(1)

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  text: result.modelData.name
                  color: editor.host.foreground
                  font.family: editor.host.fontFamily
                  font.pixelSize: Style.font.body
                  elide: Text.ElideRight
                }

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  text: result.modelData.cmd
                  color: editor.host.dim
                  font.family: editor.host.fontFamily
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                }
              }
            }
          }
        }
      }

      Text {
        visible: editor.results.length === 0
        width: parent.width
        textFormat: Text.PlainText
        text: editor.host.t("picker.none")
        color: editor.host.dim
        font.family: editor.host.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      Item {
        width: parent.width
        implicitHeight: Math.max(manualButton.implicitHeight, cancelPick.implicitHeight)

        Button {
          id: manualButton
          anchors.left: parent.left
          text: editor.host.t("picker.manual")
          foreground: editor.host.foreground
          fontFamily: editor.host.fontFamily
          onClicked: editor.goManual()
        }

        Button {
          id: cancelPick
          anchors.right: parent.right
          text: editor.host.t("editor.cancel")
          foreground: editor.host.foreground
          fontFamily: editor.host.fontFamily
          bordered: true
          onClicked: editor.host.closeEditor()
        }
      }
    }

    // --- Or type it.

    RowLayout {
      visible: editor.manual
      width: parent.width
      spacing: Style.space(8)

      Column {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignBottom
        spacing: Style.spacing.labelGap

        Text {
          textFormat: Text.PlainText
          text: editor.host.t("editor.name")
          color: editor.host.dim
          font.family: editor.host.fontFamily
          font.pixelSize: Style.font.bodySmall
        }

        TextField {
          id: nameField
          width: parent.width
          text: editor.seed.name || ""
          placeholderText: editor.host.t("editor.name")
          foreground: editor.host.foreground
          font.family: editor.host.fontFamily
          font.pixelSize: Style.font.body
          maximumLength: 60
          onAccepted: editor.submit()
          Keys.onEscapePressed: editor.host.closeEditor()
        }
      }

      NumberField {
        id: workspaceField
        Layout.alignment: Qt.AlignBottom
        label: editor.host.t("editor.workspace")
        value: editor.seed.workspaceId || 1
        from: 1
        to: 99
        fieldWidth: Style.space(84)
        foreground: editor.host.foreground
        fontFamily: editor.host.fontFamily
      }
    }

    Column {
      visible: editor.manual
      width: parent.width
      spacing: Style.spacing.labelGap

      Text {
        textFormat: Text.PlainText
        text: editor.host.t("editor.command")
        color: editor.host.dim
        font.family: editor.host.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      TextField {
        id: cmdField
        width: parent.width
        text: editor.seed.cmd || ""
        placeholderText: editor.host.t("editor.commandPlaceholder")
        foreground: editor.host.foreground
        font.family: editor.host.fontFamily
        font.pixelSize: Style.font.body
        maximumLength: 1000
        onAccepted: editor.submit()
        Keys.onEscapePressed: editor.host.closeEditor()
      }
    }

    Column {
      visible: editor.manual
      width: parent.width
      spacing: Style.spacing.labelGap

      Text {
        textFormat: Text.PlainText
        text: editor.host.t("editor.class")
        color: editor.host.dim
        font.family: editor.host.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      TextField {
        id: classField
        width: parent.width
        text: editor.seed.cls || ""
        foreground: editor.host.foreground
        font.family: editor.host.fontFamily
        font.pixelSize: Style.font.body
        maximumLength: 120
        onAccepted: editor.submit()
        Keys.onEscapePressed: editor.host.closeEditor()
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: editor.host.t("editor.classHint")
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
      visible: editor.manual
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
