import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Services.Mpris
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    id: diMediaRoot
    required property Item di
    anchors.fill: parent

    readonly property var player: di ? (di.activePlayer ?? null) : null
    readonly property bool trackInfoVisible: di ? (di.mediaTrackInfoVisible ?? false) : false

    // Thanh tiến trình chỉ hiện khi player thật sự cho phép seek
    readonly property bool showProgress: {
        const p = diMediaRoot.player;
        if (!p) return false;
        return (p.canSeek ?? false)
            && (p.positionSupported ?? false)
            && ((p.length ?? 0) > 0);
    }
    readonly property real progressRatio: {
        if (!diMediaRoot.showProgress) return 0;
        const len = diMediaRoot.player?.length ?? 0;
        if (len <= 0) return 0;
        return Math.max(0, Math.min(1, diMediaRoot.livePosition / len));
    }
    property real livePosition: 0

    onPlayerChanged: diMediaRoot.livePosition = diMediaRoot.player?.position ?? 0

    Timer {
        interval: 500
        repeat: true
        running: diMediaRoot.showProgress && (diMediaRoot.player?.isPlaying ?? false)
        onTriggered: diMediaRoot.livePosition = diMediaRoot.player?.position ?? 0
    }

    Connections {
        target: diMediaRoot.player

        function onPositionChanged() {
            diMediaRoot.livePosition = diMediaRoot.player?.position ?? 0
        }
        function onLengthChanged() {
            diMediaRoot.livePosition = diMediaRoot.player?.position ?? 0
        }
        function onTrackTitleChanged() {
            diMediaRoot.livePosition = diMediaRoot.player?.position ?? 0
        }
    }

    Component.onCompleted: diMediaRoot.livePosition = diMediaRoot.player?.position ?? 0

    Rectangle {
        id: mediaMask
        anchors.fill: parent
        color: "transparent"
        radius: height / 2

        layer.enabled: true
        layer.effect: OpacityMask {
            maskSource: Rectangle {
                width: mediaMask.width
                height: mediaMask.height
                radius: mediaMask.radius
            }
        }

        // Bấm vào phần trống của island (ảnh bìa, tên bài...) để mở media controls.
        // Các nút prev/play/next và thanh tua nằm trên nên vẫn nhận click riêng.
        MouseArea {
            id: islandClickArea
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            cursorShape: Qt.PointingHandCursor
            onPressed: (event) => {
                if (event.button === Qt.LeftButton)
                    GlobalStates.mediaControlsOpen = !GlobalStates.mediaControlsOpen
            }
        }

        Rectangle {
            id: artMask
            width: root.isMaterial ? root.pillHeight : root.pillHeight - 8
            height: root.isMaterial ? root.pillHeight : root.pillHeight - 8
            anchors {
                left: parent.left
                leftMargin: root.isMaterial ? 0 : 4
                verticalCenter: parent.verticalCenter
            }
            radius: root.isMaterial ? Appearance.rounding?.full : Appearance.rounding?.small ?? 8
            color: Appearance.colors.colLayer1
            clip: true
            scale: diMediaRoot.trackInfoVisible ? 1.04 : 1.0

            Behavior on scale {
                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
            }

            layer.enabled: true
            layer.effect: OpacityMask {
                maskSource: Rectangle {
                    width: artMask.width
                    height: artMask.height
                    radius: artMask.radius
                }
            }

            StyledImage {
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                source: root.activePlayer?.trackArtUrl ?? ""
                sourceSize.width: artMask.width * 2
                sourceSize.height: artMask.height * 2
                visible: (root.activePlayer?.trackArtUrl ?? "") !== ""
            }

            MaterialSymbol {
                anchors.centerIn: parent
                text: "music_note"
                iconSize: 14
                color: Appearance.colors.colOnLayer1
                visible: (root.activePlayer?.trackArtUrl ?? "") === ""
            }
        }

        StyledText {
            id: trackTitleMetrics
            visible: false
            text: root.activePlayer?.trackTitle ?? ""
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Font.DemiBold
        }
        StyledText {
            id: trackArtistMetrics
            visible: false
            text: root.activePlayer?.trackArtist ?? ""
            font.pixelSize: Appearance.font.pixelSize.smallest
        }

        ColumnLayout {
            id: trackInfoColumn
            anchors {
                left: artMask.right
                leftMargin: 8
                verticalCenter: parent.verticalCenter
                right: mediaControlsRow.visible ? mediaControlsRow.left
                    : (visualizerCanvas.visible ? visualizerCanvas.left
                    : (islandVisualizer.visible ? islandVisualizer.left : parent.right))
                rightMargin: 8
            }
            spacing: root.isMaterial ? -2 : -4
            opacity: root.mediaTrackInfoVisible ? 1 : 0
            y: diMediaRoot.trackInfoVisible ? 0 : 3
            scale: diMediaRoot.trackInfoVisible ? 1.0 : 0.97

            Behavior on opacity {
                NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
            }
            Behavior on y {
                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
            }
            Behavior on scale {
                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
            }

            StyledText {
                Layout.fillWidth: true
                text: root.activePlayer?.trackTitle ?? ""
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.weight: Font.DemiBold
                color: Appearance.colors.colOnLayer0
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
                maximumLineCount: 1
            }
            StyledText {
                Layout.fillWidth: true
                text: root.activePlayer?.trackArtist ?? ""
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: Appearance.colors.colOnLayer0
                opacity: 0.7
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
                maximumLineCount: 1
            }

            readonly property real widestLineWidth: Math.max(trackTitleMetrics.implicitWidth, trackArtistMetrics.implicitWidth)

            readonly property real computedContentWidth: artMask.width
                + (root.isMaterial ? 14 : 8)
                + trackInfoColumn.widestLineWidth
                + 12
                + (mediaControlsRow.visible ? mediaControlsRow.implicitWidth
                    : (visualizerCanvas.visible ? visualizerCanvas.width
                    : (islandVisualizer.visible ? islandVisualizer.width : 0)))
                + (root.isMaterial ? 0 : 4)
                + 10

            onComputedContentWidthChanged: root.mediaTextContentWidth = trackInfoColumn.computedContentWidth
            Component.onCompleted: root.mediaTextContentWidth = trackInfoColumn.computedContentWidth
        }

        WaveVisualizer {
            id: visualizerCanvas
            anchors {
                right: mediaControlsRow.visible ? mediaControlsRow.left : parent.right
                rightMargin: mediaControlsRow.visible ? 6 : 10
                verticalCenter: parent.verticalCenter
            }
            width: root.isMaterial ? 60 : 50
            height: root.isMaterial ? root.pillHeight * 1.5 : root.pillHeight * 0.85
            live: root.activePlayer?.isPlaying
            points: GlobalStates.visualizerPoints
            maxVisualizerValue: 1000
            smoothing: 2
            color: Appearance.colors.colOnLayer0
            visible: Config.options.bar.dynamicIsland.visualizerStyle === "wave"
        }

        Visualizer {
            id: islandVisualizer
            anchors {
                right: parent.right
                rightMargin: 10
                verticalCenter: parent.verticalCenter
            }
            height: root.isMaterial ? root.pillHeight * 1.5 : root.pillHeight * 0.85
            vertical: false
            isMaterial: false
            barCount: 5
            dotSize: 3
            dotSpacing: 3
            maxBarHeight: root.isMaterial ? root.pillHeight * 1.5 : root.pillHeight * 0.85
            barColor: Appearance.colors.colOnLayer0
            visible: !Config.options.bar.dynamicIsland.showMediaControls
                && Config.options.bar.dynamicIsland.visualizerStyle === "dots"
        }

        RowLayout {
            id: mediaControlsRow
            anchors {
                right: parent.right
                rightMargin: root.isMaterial ? 4 : 8
                verticalCenter: parent.verticalCenter
            }
            spacing: root.isMaterial ? -1 : -3
            visible: Config.options.bar.dynamicIsland.showMediaControls

            Item {
                id: previousButton
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: 24
                implicitHeight: 24
                opacity: (diMediaRoot.player?.canGoPrevious ?? false) ? 1 : 0.35
                scale: previousMouse.pressed ? 0.82 : (previousMouse.containsMouse ? 1.15 : 1.0)

                Behavior on scale {
                    NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
                }
                Behavior on opacity {
                    NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                }

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "skip_previous"
                    fill: 1
                    iconSize: root.isMaterial ? 20 : 18
                    color: Appearance.colors.colOnLayer0
                }

                MouseArea {
                    id: previousMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: diMediaRoot.player?.canGoPrevious ?? false
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: diMediaRoot.player?.previous()
                }
            }

            Item {
                id: playPauseButton
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: 26
                implicitHeight: 26
                scale: playPauseMouse.pressed ? 0.82 : (playPauseMouse.containsMouse ? 1.12 : 1.0)

                Behavior on scale {
                    NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
                }

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "pause"
                    fill: 1
                    iconSize: root.isMaterial ? 20 : 18
                    color: Appearance.colors.colOnLayer0
                    opacity: (diMediaRoot.player?.isPlaying ?? false) ? 1 : 0
                    scale: (diMediaRoot.player?.isPlaying ?? false) ? 1.0 : 0.8

                    Behavior on opacity {
                        NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                    }
                    Behavior on scale {
                        NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                    }
                }

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "play_arrow"
                    fill: 1
                    iconSize: root.isMaterial ? 20 : 18
                    color: Appearance.colors.colOnLayer0
                    opacity: (diMediaRoot.player?.isPlaying ?? false) ? 0 : 1
                    scale: (diMediaRoot.player?.isPlaying ?? false) ? 0.8 : 1.0

                    Behavior on opacity {
                        NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                    }
                    Behavior on scale {
                        NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                    }
                }

                MouseArea {
                    id: playPauseMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: diMediaRoot.player?.togglePlaying()
                }
            }

            Item {
                id: nextButton
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: 24
                implicitHeight: 24
                opacity: (diMediaRoot.player?.canGoNext ?? false) ? 1 : 0.35
                scale: nextMouse.pressed ? 0.82 : (nextMouse.containsMouse ? 1.15 : 1.0)

                Behavior on scale {
                    NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
                }
                Behavior on opacity {
                    NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                }

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "skip_next"
                    fill: 1
                    iconSize: root.isMaterial ? 20 : 18
                    color: Appearance.colors.colOnLayer0
                }

                MouseArea {
                    id: nextMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: diMediaRoot.player?.canGoNext ?? false
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: diMediaRoot.player?.next()
                }
            }
        }

        // Thanh tiến trình + tua nhạc (chỉ hiện khi player hỗ trợ seek)
        Item {
            id: progressHit
            // Neo theo cụm prev/play/next để thanh tua nằm cân dưới các nút,
            // không chạy hết pill và đè lên ảnh bìa.
            anchors {
                horizontalCenter: mediaControlsRow.visible ? mediaControlsRow.horizontalCenter : parent.horizontalCenter
                bottom: parent.bottom
                bottomMargin: 1
            }
            width: mediaControlsRow.visible ? mediaControlsRow.width : Math.min(parent.width - 12, 120)
            height: 10
            visible: diMediaRoot.showProgress

            Rectangle {
                id: progressTrack
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                height: (progressMouse.containsMouse || progressMouse.pressed) ? 4 : 2
                radius: height / 2
                color: Qt.rgba(1, 1, 1, 0.18)
            }

            Rectangle {
                id: progressFill
                anchors {
                    left: progressTrack.left
                    verticalCenter: progressTrack.verticalCenter
                }
                width: progressTrack.width * diMediaRoot.progressRatio
                height: progressTrack.height
                radius: progressTrack.radius
                color: Qt.rgba(1, 1, 1, 0.9)

                Behavior on width {
                    NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
                }
            }

            MouseArea {
                id: progressMouse
                anchors.fill: parent
                hoverEnabled: true
                preventStealing: true
                cursorShape: Qt.PointingHandCursor

                function seekTo(mouseX) {
                    const p = diMediaRoot.player;
                    if (!p || !diMediaRoot.showProgress || progressTrack.width <= 0) return;
                    const ratio = Math.max(0, Math.min(1, mouseX / progressTrack.width));
                    const target = ratio * (p.length ?? 0);
                    p.position = target;
                    diMediaRoot.livePosition = target;
                }

                onPressed: (mouse) => seekTo(mouse.x)
                onPositionChanged: (mouse) => {
                    if (pressed) seekTo(mouse.x);
                }
                onReleased: (mouse) => seekTo(mouse.x)
            }
        }
    }
}