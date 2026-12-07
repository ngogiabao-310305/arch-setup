pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Plugins

DashTabComponent {
    id: root

    readonly property string launcherPath: decodeURIComponent(Qt.resolvedUrl("launch-update.sh").toString().replace(/^file:\/\//, ""))

    focusTarget: updateButton

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(parent.width - Theme.spacingL * 2, 420)
        height: content.implicitHeight + Theme.spacingL * 2
        radius: Theme.cornerRadius
        color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 1)

        Column {
            id: content
            anchors.centerIn: parent
            width: parent.width - Theme.spacingL * 2
            spacing: Theme.spacingM

            DButton {
                id: updateButton
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(content.width, 270)
                maximumWidth: content.width
                text: "Update Arch Linux"
                iconName: "system_update_alt"
                buttonHeight: Theme.buttonHeightM

                onClicked: Quickshell.execDetached(["/usr/bin/bash", root.launcherPath, "arch"])
            }

            DButton {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(content.width, 270)
                maximumWidth: content.width
                text: "Update Kali Linux"
                iconName: "desktop_windows"
                variant: "tonal"
                buttonHeight: Theme.buttonHeightM

                onClicked: Quickshell.execDetached(["/usr/bin/bash", root.launcherPath, "kali"])
            }

            StyledText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                color: Theme.surfaceText
                font.pixelSize: Theme.fontSizeMedium
                text: "Review pending updates before installing."
            }
        }
    }
}
