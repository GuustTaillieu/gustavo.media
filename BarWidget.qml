import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs.Ui
import qs.Commons
import "LyricsService.js" as LyricsService

BarWidget {
  id: root
  moduleName: "gustavo.media"

  readonly property var mediaService: bar?.shell?.serviceFor("gustavo.media")
    || bar?.shell?.serviceFor("omarchy.media")
    || bar?.shell?.firstPartyServiceFor("omarchy.media")
  readonly property var activePlayer: (mediaService && mediaService.activePlayer)
    ? mediaService.activePlayer
    : (Mpris.players && Mpris.players.values && Mpris.players.values.length > 0 ? Mpris.players.values[0] : null)
  readonly property var sourcePlayers: (mediaService && mediaService.sourcePlayers && mediaService.sourcePlayers.length > 0)
    ? mediaService.sourcePlayers
    : (Mpris.players ? Mpris.players.values : [])

  readonly property bool hasMedia: activePlayer !== null && (activePlayer.trackTitle || activePlayer.trackArtist)
  readonly property string playIcon: activePlayer && activePlayer.isPlaying ? "󰏤" : "󰐊"
  readonly property string title: {
    if (!activePlayer) return ""
    if (activePlayer.trackTitle) return activePlayer.trackTitle
    if (activePlayer.metadata && activePlayer.metadata["xesam:title"]) return activePlayer.metadata["xesam:title"]
    return ""
  }
  readonly property string artist: {
    if (!activePlayer) return ""
    if (activePlayer.trackArtist) return activePlayer.trackArtist
    if (activePlayer.metadata && activePlayer.metadata["xesam:artist"]) {
      var a = activePlayer.metadata["xesam:artist"]
      return Array.isArray(a) ? a.join(", ") : String(a)
    }
    return ""
  }
  readonly property string album: activePlayer && activePlayer.trackAlbum ? activePlayer.trackAlbum : ""

  property bool popupOpen: false
  function close() { popupOpen = false }

  readonly property real screenWidth: {
    if (root.bar && root.bar.barWindow && root.bar.barWindow.width) return root.bar.barWindow.width
    if (root.bar && root.bar.screen && root.bar.screen.width) return root.bar.screen.width
    if (root.bar && root.bar.monitor && root.bar.monitor.width) return root.bar.monitor.width
    if (root.bar && root.bar.width) return root.bar.width
    return 1920
  }

  // Flexible width limit adapted for 4K / ultrawide displays
  readonly property real maxLabelWidth: {
    var userLyricsMax = root.setting("maxLyricsWidth", 0)
    var userTitleMax = root.setting("maxTitleWidth", 0)

    if (root.lyricsMode) {
      if (userLyricsMax > 0) return Style.space(userLyricsMax)
      // 4K displays (~3840px horizontal) or ultrawide: generous width for lyrics
      if (root.screenWidth >= 3200) return Style.space(680)
      // 1440p displays (~2560px horizontal):
      if (root.screenWidth >= 2400) return Style.space(520)
      // 1080p and standard displays:
      return Style.space(380)
    } else {
      if (userTitleMax > 0) return Style.space(userTitleMax)
      // 4K displays:
      if (root.screenWidth >= 3200) return Style.space(420)
      // 1440p displays:
      if (root.screenWidth >= 2400) return Style.space(320)
      // 1080p and standard displays:
      return Style.space(240)
    }
  }

  // Lyrics state
  property bool lyricsMode: false
  property var lyricsData: null
  property bool lyricsLoading: false
  property real activePositionMs: 0
  readonly property int activeLineIndex: root.lyricsData && root.lyricsData.hasSynced
    ? LyricsService.findActiveLineIndex(root.lyricsData.syncedLines, root.activePositionMs)
    : -1
  readonly property string currentLyricLine: LyricsService.getActiveLyricText(root.lyricsData, root.activePositionMs)
  readonly property string activeTrackKey: (root.title || "") + "::" + (root.artist || "")

  readonly property string displayText: {
    if (!root.hasMedia) return "No media"
    if (root.lyricsMode) {
      if (root.lyricsLoading && !root.lyricsData) return "Loading lyrics..."
      if (root.lyricsData && root.lyricsData.isInstrumental) return "♪ Instrumental ♪"
      if (root.lyricsData && !root.lyricsData.success) return "No lyrics available"
      if (root.currentLyricLine) return root.currentLyricLine
      if (root.lyricsLoading) return "Loading lyrics..."
      return "..."
    }
    return root.title + (root.artist ? " · " + root.artist : "")
  }

  property string fetchingKey: ""

  Process {
    id: lyricsProcess
    command: ["/home/gustavo/.config/omarchy/plugins/gustavo.media/get_lyrics", root.title, root.artist]
    stdout: StdioCollector {
      id: lyricsStdout
      waitForEnd: true
      onStreamFinished: root.handleProcessOutput(lyricsStdout.text)
    }
    onExited: function(code) {
      if (code !== 0 && root.lyricsLoading) {
        root.lyricsLoading = false
        if (root.lyricsMode) fallbackTimer.restart()
      }
    }
  }

  // Real CAVA Audio Visualizer Process
  // Ultra-lightweight: runs ONLY when playback is active to guarantee 0% idle CPU
  property var cavaValues: [0, 0, 0, 0]

  function resetCavaValues() {
    cavaValues = [0, 0, 0, 0]
  }

  function handleCavaOutput(line) {
    if (!line) return
    var parts = line.trim().split(";")
    if (parts.length < 4) return
    var v0 = Math.min(100, Math.max(0, parseInt(parts[0], 10) || 0)) / 100.0
    var v1 = Math.min(100, Math.max(0, parseInt(parts[1], 10) || 0)) / 100.0
    var v2 = Math.min(100, Math.max(0, parseInt(parts[2], 10) || 0)) / 100.0
    var v3 = Math.min(100, Math.max(0, parseInt(parts[3], 10) || 0)) / 100.0

    // Direct 4-band spectrum: Bass, Low-Mid, High-Mid, Treble (compact, non-mirrored)
    root.cavaValues = [v0, v1, v2, v3]
  }

  readonly property bool cavaShouldRun: root.hasMedia && root.activePlayer && root.activePlayer.isPlaying

  Process {
    id: cavaProcess
    command: ["cava", "-p", "/home/gustavo/.config/omarchy/plugins/gustavo.media/cava.conf"]
    running: root.cavaShouldRun
    stdout: SplitParser {
      onRead: function(line) {
        root.handleCavaOutput(line)
      }
    }
    onExited: function(exitCode, exitStatus) {
      root.resetCavaValues()
    }
  }

  onCavaShouldRunChanged: {
    if (!root.cavaShouldRun) {
      root.resetCavaValues()
    }
  }

  function startLyricsFetch() {
    if (!root.hasMedia || (!root.title && !root.artist)) {
      root.lyricsData = null
      root.lyricsLoading = false
      return
    }

    var key = (root.title || "").toLowerCase() + "::" + (root.artist || "").toLowerCase()
    root.fetchingKey = key

    if (LyricsService.hasCached(key)) {
      root.lyricsData = LyricsService.getCached(key)
      root.lyricsLoading = false
      return
    }

    root.lyricsLoading = true
    lyricsProcess.running = false
    lyricsProcess.running = true
  }

  function handleProcessOutput(responseText) {
    if (!responseText || !responseText.trim()) {
      root.lyricsLoading = false
      return
    }

    try {
      var json = JSON.parse(responseText)
      if (json && json.success) {
        LyricsService.setCache(root.fetchingKey, json)
        root.lyricsData = json
        root.lyricsLoading = false
        return
      }
    } catch (e) {}

    root.lyricsLoading = false
    root.lyricsData = {
      success: false,
      reason: "not_found",
      isInstrumental: false,
      hasSynced: false,
      syncedLines: [],
      plainLines: [],
      trackTitle: root.title,
      artistName: root.artist
    }
    if (root.lyricsMode) fallbackTimer.restart()
  }

  onActiveTrackKeyChanged: {
    root.activePositionMs = 0
    root.lyricsData = null
    fallbackTimer.stop()
    startLyricsFetch()
  }

  onLyricsModeChanged: {
    if (root.lyricsMode && !root.lyricsData && !root.lyricsLoading) {
      startLyricsFetch()
    }
  }

  Component.onCompleted: startLyricsFetch()

  function syncPosition() {
    if (!root.activePlayer) return
    var raw = root.activePlayer.position || 0
    if (raw > 1000000) root.activePositionMs = raw / 1000
    else if (raw > 1000) root.activePositionMs = raw
    else root.activePositionMs = raw * 1000
  }

  // Track position updates from MPRIS player
  Connections {
    target: root.activePlayer
    function onPositionChanged() { root.syncPosition() }
    function onPlaybackStateChanged() { root.syncPosition() }
    function onIsPlayingChanged() { root.syncPosition() }
  }

  Timer {
    id: syncTimer
    interval: 250
    running: root.activePlayer && root.activePlayer.isPlaying && root.hasMedia
    repeat: true
    onTriggered: {
      root.activePositionMs += 250
    }
  }

  Timer {
    id: fallbackTimer
    interval: 2400
    repeat: false
    onTriggered: root.lyricsMode = false
  }

  visible: true
  implicitWidth: row.implicitWidth + Style.space(14)
  implicitHeight: barSize

  Behavior on implicitWidth {
    NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
  }

  Row {
    id: row
    anchors.centerIn: parent
    spacing: Style.space(6)

    // Music note icon when no media is playing
    Text {
      id: emptyIcon
      anchors.verticalCenter: parent.verticalCenter
      visible: !root.hasMedia
      text: "󰝚"
      color: root.bar ? root.bar.barForeground : "#ffffff"
      font.family: root.bar ? root.bar.fontFamily : Style.font.family
      font.pixelSize: Style.font.body
      opacity: 0.6
    }

    // Real CAVA audio visualizer when media is playing (compact, 4 frequency bands)
    Item {
      id: visualizer
      visible: root.hasMedia
      width: Style.space(12.5)
      height: Style.space(13)
      anchors.verticalCenter: parent.verticalCenter

      readonly property bool isPlaying: root.activePlayer && root.activePlayer.isPlaying
      readonly property color barColor: visualizer.isPlaying
        ? (root.bar ? root.bar.barForeground : "#ffffff")
        : (root.bar ? Qt.darker(root.bar.barForeground, 1.5) : "#888888")

      Row {
        id: visualizerRow
        anchors.centerIn: parent
        spacing: Style.space(1.5)
        height: parent.height

        Repeater {
          model: 4

          Item {
            id: barSlot
            required property int index

            width: Style.space(2)
            height: parent.height

            Rectangle {
              id: barRect
              width: parent.width
              radius: width / 2
              color: visualizer.barColor
              anchors.centerIn: parent

              Behavior on color {
                enabled: !root.bar || root.bar.foregroundAnimationEnabled
                ColorAnimation { duration: 160 }
              }

              readonly property real barLevel: (root.cavaValues && root.cavaValues.length > index)
                ? root.cavaValues[index]
                : 0.0

              height: Style.space(visualizer.isPlaying ? (2.5 + (10.0 * barLevel)) : 2.5)

              Behavior on height {
                NumberAnimation { duration: 32; easing.type: Easing.OutQuad }
              }
            }
          }
        }
      }
    }

    // Vertical rolling lyric / title container with flexible animated width
    Item {
      id: labelContainer
      anchors.verticalCenter: parent.verticalCenter
      visible: !root.bar || !root.bar.vertical
      clip: true
      height: Style.space(16)
      width: Math.min(root.maxLabelWidth, Math.max(activeText.implicitWidth, prevText.implicitWidth, Style.space(10)))

      Behavior on width {
        NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
      }

      property string currentStr: root.displayText
      property string previousStr: ""

      onCurrentStrChanged: {
        if (currentStr !== previousStr) {
          prevText.text = previousStr
          activeText.text = currentStr
          activeText.x = 0
          rollAnim.restart()
          if (root.hasMedia && root.lyricsMode && activeText.overflows) {
            panAnim.restart()
          } else {
            panAnim.stop()
            activeText.x = 0
          }
          previousStr = currentStr
        }
      }

      Component.onCompleted: {
        previousStr = currentStr
        activeText.text = currentStr
      }

      Text {
        id: prevText
        anchors.verticalCenter: parent.verticalCenter
        text: ""
        color: root.bar ? root.bar.barForeground : "#ffffff"
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.body
        opacity: 0
        y: 0
      }

      Item {
        id: activeSlot
        anchors.fill: parent
        clip: true

        Text {
          id: activeText
          anchors.verticalCenter: parent.verticalCenter
          text: labelContainer.currentStr
          color: root.bar ? root.bar.barForeground : "#ffffff"
          font.family: root.bar ? root.bar.fontFamily : Style.font.family
          font.pixelSize: Style.font.body
          opacity: root.hasMedia ? 1.0 : 0.6
          x: 0
          width: (root.hasMedia && root.lyricsMode) ? undefined : labelContainer.width
          elide: (root.hasMedia && root.lyricsMode) ? Text.ElideNone : Text.ElideRight

          readonly property bool overflows: implicitWidth > labelContainer.width
          readonly property real targetScrollX: -(implicitWidth - labelContainer.width)

          Behavior on opacity {
            NumberAnimation { duration: 180 }
          }

          SequentialAnimation on x {
            id: panAnim
            running: root.hasMedia && root.lyricsMode && activeText.overflows && !root.popupOpen
            loops: Animation.Infinite

            // 1. Pause at the start of sentence for 1.3s
            PauseAnimation { duration: 1300 }

            // 2. Smoothly scroll to the end of the sentence
            NumberAnimation {
              to: activeText.targetScrollX
              duration: Math.max(2200, (activeText.implicitWidth - labelContainer.width) * 35)
              easing.type: Easing.InOutQuad
            }

            // 3. Pause at the end for 1.3s
            PauseAnimation { duration: 1300 }

            // 4. Smoothly return to the start
            NumberAnimation {
              to: 0
              duration: 800
              easing.type: Easing.OutCubic
            }
          }
        }
      }

      ParallelAnimation {
        id: rollAnim

        // Outgoing previous text moves UP and fades out
        NumberAnimation {
          target: prevText
          property: "y"
          from: 0
          to: -labelContainer.height
          duration: 260
          easing.type: Easing.OutQuad
        }
        NumberAnimation {
          target: prevText
          property: "opacity"
          from: 0.8
          to: 0.0
          duration: 240
          easing.type: Easing.OutQuad
        }

        // Incoming active slot moves UP from below and fades in
        NumberAnimation {
          target: activeSlot
          property: "y"
          from: labelContainer.height
          to: 0
          duration: 300
          easing.type: Easing.OutCubic
        }
        NumberAnimation {
          target: activeSlot
          property: "opacity"
          from: 0.0
          to: root.hasMedia ? 1.0 : 0.6
          duration: 280
          easing.type: Easing.OutQuad
        }
      }
    }
  }

  MouseArea {
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton

    onClicked: function(mouse) {
      if (!root.hasMedia) {
        root.popupOpen = !root.popupOpen
        return
      }
      if (mouse.button === Qt.MiddleButton) {
        if (root.mediaService) root.mediaService.runAction("next", false)
      } else if (mouse.button === Qt.RightButton) {
        root.popupOpen = !root.popupOpen
      } else {
        // Left click: Toggle between Track Info and Live Lyrics
        if (!root.lyricsMode) {
          root.lyricsMode = true
          if (!root.lyricsLoading && root.lyricsData && (!root.lyricsData.success || root.lyricsData.isInstrumental)) {
            fallbackTimer.restart()
          }
        } else {
          root.lyricsMode = false
          fallbackTimer.stop()
        }
      }
    }
    onWheel: function(wheel) {
      if (!root.activePlayer) return
      if (wheel.angleDelta.y > 0 && root.mediaService) root.mediaService.runAction("previous", false)
      else if (wheel.angleDelta.y < 0 && root.mediaService) root.mediaService.runAction("next", false)
    }
    onEntered: if (root.bar) {
      var tip = root.hasMedia ? (root.title + (root.artist ? " — " + root.artist : "")) : "No media playing"
      if (root.hasMedia) tip += root.lyricsMode ? " (Click: Title view)" : " (Click: Lyrics view)"
      root.bar.showTooltip(root, tip)
    }
    onExited: if (root.bar) root.bar.hideTooltip(root)
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(340))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      anchors.fill: parent
      spacing: Style.space(10)

      Row {
        spacing: Style.space(10)
        width: parent.width

        BorderSurface {
          width: Style.space(64)
          height: Style.space(64)
          radius: Style.spacing.labelGap
          color: Style.normalFillFor(root.bar.foreground, Color.accent)
          borderSpec: Border.controlSpec("normal", root.bar.foreground, Color.accent)

          Image {
            anchors.fill: parent
            anchors.margins: Style.space(2)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            source: root.activePlayer && root.activePlayer.trackArtUrl ? root.activePlayer.trackArtUrl : ""
            visible: source !== ""
          }

          Text {
            anchors.centerIn: parent
            visible: !root.activePlayer || !root.activePlayer.trackArtUrl
            text: "󰝚"
            color: root.bar.foreground
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.displayLarge
          }
        }

        Column {
          spacing: Style.space(4)
          width: parent.width - Style.space(74)

          Text {
            text: root.hasMedia ? root.title : "No media playing"
            color: root.bar.foreground
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.subtitle
            font.bold: true
            opacity: root.hasMedia ? 1.0 : 0.8
            elide: Text.ElideRight
            width: parent.width
          }

          Text {
            text: root.hasMedia ? root.artist : "No active playback"
            color: Qt.darker(root.bar.foreground, 1.4)
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
            width: parent.width
            visible: text !== ""
          }

          Text {
            text: root.hasMedia && root.activePlayer && root.activePlayer.trackAlbum ? root.activePlayer.trackAlbum : ""
            color: Qt.darker(root.bar.foreground, 1.6)
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
            width: parent.width
            visible: text !== ""
          }
        }
      }

      Row {
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Style.space(6)

        Button {
          iconText: "󰒮"
          foreground: root.bar.foreground
          horizontalPadding: Style.spacing.controlPaddingX
          verticalPadding: Style.spacing.controlPaddingY
          enabled: root.activePlayer && root.activePlayer.canGoPrevious
          opacity: enabled ? 1.0 : 0.4
          onClicked: if (root.mediaService) root.mediaService.runAction("previous", false, root.mediaService.playerKey(root.activePlayer))
        }

        Button {
          iconText: root.activePlayer && root.activePlayer.isPlaying ? "󰏤" : "󰐊"
          foreground: root.bar.foreground
          horizontalPadding: Style.spacing.panelGap
          verticalPadding: Style.spacing.controlPaddingY
          iconSize: Style.font.iconLarge
          enabled: root.activePlayer && (root.activePlayer.canTogglePlaying || root.activePlayer.canPlay || root.activePlayer.canPause)
          opacity: enabled ? 1.0 : 0.4
          onClicked: if (root.mediaService) root.mediaService.runAction("playPause", false, root.mediaService.playerKey(root.activePlayer))
        }

        Button {
          iconText: "󰒭"
          foreground: root.bar.foreground
          horizontalPadding: Style.spacing.controlPaddingX
          verticalPadding: Style.spacing.controlPaddingY
          enabled: root.activePlayer && root.activePlayer.canGoNext
          opacity: enabled ? 1.0 : 0.4
          onClicked: if (root.mediaService) root.mediaService.runAction("next", false, root.mediaService.playerKey(root.activePlayer))
        }
      }

      // Dedicated Themed Synced Lyrics Panel
      BorderSurface {
        id: lyricsPanel
        width: parent.width
        height: Style.space(160)
        radius: Style.spacing.labelGap
        color: Style.normalFillFor(root.bar.foreground, Color.accent)
        borderSpec: Border.controlSpec("normal", root.bar.foreground, Color.accent)
        clip: true

        // Empty state when no media is playing
        Text {
          anchors.centerIn: parent
          visible: !root.hasMedia
          text: "Play music to display lyrics and controls"
          color: Qt.darker(root.bar.foreground, 1.6)
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.caption
        }

        // Loading state
        Text {
          anchors.centerIn: parent
          visible: root.hasMedia && root.lyricsLoading && !root.lyricsData
          text: "Fetching lyrics..."
          color: Qt.darker(root.bar.foreground, 1.4)
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.bodySmall
        }

        // Instrumental state
        Text {
          anchors.centerIn: parent
          visible: root.hasMedia && !root.lyricsLoading && root.lyricsData && root.lyricsData.isInstrumental
          text: "♪ Instrumental track ♪"
          color: Qt.darker(root.bar.foreground, 1.3)
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.bodySmall
          font.italic: true
        }

        // Not found state
        Text {
          anchors.centerIn: parent
          visible: root.hasMedia && !root.lyricsLoading && root.lyricsData && !root.lyricsData.success && !root.lyricsData.isInstrumental
          text: "No lyrics available for this song"
          color: Qt.darker(root.bar.foreground, 1.6)
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.caption
        }

        // Synced Lyrics List
        ListView {
          id: lyricsListView
          anchors.fill: parent
          anchors.margins: Style.space(8)
          visible: root.hasMedia && (!root.lyricsLoading || root.lyricsData) && root.lyricsData && root.lyricsData.hasSynced
          model: root.lyricsData ? root.lyricsData.syncedLines : []
          spacing: Style.space(6)
          clip: true
          boundsBehavior: Flickable.StopAtBounds

          onCountChanged: {
            if (root.activeLineIndex >= 0) {
              lyricsListView.positionViewAtIndex(root.activeLineIndex, ListView.Center)
            }
          }

          Connections {
            target: root
            function onActiveLineIndexChanged() {
              if (root.activeLineIndex >= 0 && lyricsListView.count > 0 && popup.open) {
                lyricsListView.positionViewAtIndex(root.activeLineIndex, ListView.Center)
              }
            }
          }

          delegate: Item {
            id: lineItem
            required property var modelData
            required property int index

            readonly property bool isActive: index === root.activeLineIndex
            width: lyricsListView.width
            height: lyricText.implicitHeight + Style.space(4)

            Text {
              id: lyricText
              anchors.centerIn: parent
              width: parent.width - Style.space(12)
              text: lineItem.modelData.text || "♪ ♪ ♪"
              horizontalAlignment: Text.AlignHCenter
              wrapMode: Text.WordWrap
              font.family: root.bar.fontFamily
              font.pixelSize: lineItem.isActive ? Style.font.body : Style.font.bodySmall
              font.bold: lineItem.isActive
              color: lineItem.isActive ? Color.accent : root.bar.foreground
              opacity: lineItem.isActive ? 1.0 : 0.4

              Behavior on opacity {
                NumberAnimation { duration: 180 }
              }
              Behavior on font.pixelSize {
                NumberAnimation { duration: 180 }
              }
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                if (root.activePlayer && lineItem.modelData && typeof lineItem.modelData.timeMs === "number") {
                  root.activePositionMs = lineItem.modelData.timeMs
                }
              }
            }
          }
        }

        // Plain Lyrics List fallback
        ListView {
          anchors.fill: parent
          anchors.margins: Style.space(8)
          visible: root.hasMedia && (!root.lyricsLoading || root.lyricsData) && root.lyricsData && !root.lyricsData.hasSynced && root.lyricsData.plainLines && root.lyricsData.plainLines.length > 0
          model: (root.hasMedia && root.lyricsData) ? root.lyricsData.plainLines : []
          spacing: Style.space(4)
          clip: true

          delegate: Item {
            required property var modelData
            required property int index

            width: parent ? parent.width : 200
            height: plainText.implicitHeight + Style.space(2)

            Text {
              id: plainText
              anchors.centerIn: parent
              width: parent.width - Style.space(12)
              text: modelData
              horizontalAlignment: Text.AlignHCenter
              wrapMode: Text.WordWrap
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.bodySmall
              color: root.bar.foreground
              opacity: 0.8
            }
          }
        }
      }

      PanelSeparator {
        visible: root.sourcePlayers.length > 1
        foreground: root.bar.foreground
      }

      Column {
        id: sourceList
        visible: root.sourcePlayers.length > 1
        width: parent.width
        spacing: Style.space(4)

        Repeater {
          model: root.sourcePlayers

          BorderSurface {
            id: sourceRow
            required property var modelData

            readonly property var player: modelData
            readonly property bool selected: root.activePlayer && player
              && root.mediaService.playerKey(root.activePlayer) === root.mediaService.playerKey(player)
            readonly property string sourceTitle: player ? (player.trackTitle || player.identity || player.desktopEntry || "Media source") : "Media source"
            readonly property string sourceDetail: player && player.trackArtist ? player.trackArtist : (player && player.identity ? player.identity : "")

            width: sourceList.width
            height: sourceInner.implicitHeight + Style.space(10)
            radius: Style.spacing.labelGap
            color: selected ? Style.selectedFillFor(root.bar.foreground, Color.accent) : "transparent"
            borderSpec: selected ? Border.controlSpec("normal", root.bar.foreground, Color.accent) : Border.none()

            Row {
              id: sourceInner
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: sourceRow.borderLeft + Style.space(8)
              anchors.rightMargin: sourceRow.borderRight + Style.space(8)
              spacing: Style.space(8)

              Text {
                text: sourceRow.player && sourceRow.player.isPlaying ? "󰏤" : "󰐊"
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.body
                width: Style.space(18)
                horizontalAlignment: Text.AlignHCenter
                anchors.verticalCenter: parent.verticalCenter
              }

              Column {
                width: parent.width - Style.space(26)
                spacing: Style.space(1)
                anchors.verticalCenter: parent.verticalCenter

                Text {
                  text: sourceRow.sourceTitle
                  color: root.bar.foreground
                  font.family: root.bar.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  font.bold: sourceRow.selected
                  elide: Text.ElideRight
                  width: parent.width
                }

                Text {
                  text: sourceRow.sourceDetail
                  color: Qt.darker(root.bar.foreground, 1.5)
                  font.family: root.bar.fontFamily
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                  width: parent.width
                  visible: text !== ""
                }
              }
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: if (root.mediaService) root.mediaService.selectPlayer(root.mediaService.playerKey(sourceRow.player))
            }
          }
        }
      }
    }
  }
}
