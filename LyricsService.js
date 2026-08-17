// LyricsService.js - LRCLIB Synced Lyrics Engine for Omarchy Media Widget
.pragma library

var _lyricsCache = {}

function hasCached(key) {
  return !!(_lyricsCache[key] && _lyricsCache[key].success)
}

function getCached(key) {
  return _lyricsCache[key] || null
}

function setCache(key, data) {
  if (key && data && data.success) {
    _lyricsCache[key] = data
  }
}

function cleanTrackTitle(title) {
  if (!title) return ""
  return title
    .replace(/\s*[\(\[](feat\.|ft\.|with|remastered|deluxe|version|live|explicit|radio edit|mono|stereo|original mix)[^\)\]]*[\)\]]/gi, "")
    .replace(/\s*-\s*(feat\.|ft\.|remastered|deluxe|version|live|radio edit|original mix).*/gi, "")
    .replace(/\s*-\s*Bonus\s*Track/gi, "")
    .replace(/\s*-\s*Single/gi, "")
    .trim()
}

function cleanArtistName(artist) {
  if (!artist) return ""
  return artist
    .split(/[,&]/)[0]
    .replace(/\s*[\(\[].*?[\)\]]/g, "")
    .trim()
}

function parseLrc(lrcText) {
  if (!lrcText || typeof lrcText !== "string") return []
  var lines = lrcText.split(/\r?\n/)
  var result = []
  var timeRegex = /\[(\d{2,}):(\d{2})(?:\.(\d{2,3}))?\]/g

  for (var i = 0; i < lines.length; i++) {
    var rawLine = lines[i].trim()
    if (!rawLine) continue

    // Skip metadata tags like [ar:Singer], [ti:Title], [al:Album], [length:...]
    if (/^\[(ti|ar|al|au|by|re|ve|offset|length):/i.test(rawLine)) continue

    var timestamps = []
    var match
    timeRegex.lastIndex = 0
    while ((match = timeRegex.exec(rawLine)) !== null) {
      var minutes = parseInt(match[1], 10)
      var seconds = parseInt(match[2], 10)
      var millis = 0
      if (match[3]) {
        millis = match[3].length === 2 ? parseInt(match[3], 10) * 10 : parseInt(match[3], 10)
      }
      timestamps.push(minutes * 60000 + seconds * 1000 + millis)
    }

    var text = rawLine.replace(timeRegex, "").trim()
    for (var j = 0; j < timestamps.length; j++) {
      result.push({
        timeMs: timestamps[j],
        text: text
      })
    }
  }

  result.sort(function(a, b) { return a.timeMs - b.timeMs })
  return result
}

function formatSuccess(item, rawTitle, rawArtist) {
  var isInstrumental = !!item.instrumental
  var synced = parseLrc(item.syncedLyrics || "")
  var plain = (item.plainLyrics || "").split(/\r?\n/).filter(function(l) { return l.trim().length > 0 })

  return {
    success: true,
    id: item.id || null,
    isInstrumental: isInstrumental,
    hasSynced: synced.length > 0,
    syncedLines: synced,
    plainLines: plain,
    trackTitle: item.trackName || item.name || rawTitle,
    artistName: item.artistName || rawArtist
  }
}

function findActiveLineIndex(syncedLines, positionMs) {
  if (!syncedLines || syncedLines.length === 0) return -1
  var pos = Math.max(0, Number(positionMs) || 0)

  var activeIdx = -1
  for (var i = 0; i < syncedLines.length; i++) {
    if (syncedLines[i].timeMs <= pos) {
      activeIdx = i
    } else {
      break
    }
  }
  return activeIdx
}

function getActiveLyricText(lyricsData, positionMs) {
  if (!lyricsData) return ""
  if (!lyricsData.success) {
    if (lyricsData.isInstrumental) return "♪ Instrumental ♪"
    return ""
  }
  if (lyricsData.isInstrumental) return "♪ Instrumental ♪"

  if (lyricsData.hasSynced && lyricsData.syncedLines && lyricsData.syncedLines.length > 0) {
    var idx = findActiveLineIndex(lyricsData.syncedLines, positionMs)
    if (idx >= 0 && idx < lyricsData.syncedLines.length) {
      var line = lyricsData.syncedLines[idx].text
      return line ? line : "♪ ♪ ♪"
    }
    // Before first timestamp (song intro)
    return "♪ Intro ♪"
  }

  if (lyricsData.plainLines && lyricsData.plainLines.length > 0) {
    return lyricsData.plainLines[0]
  }

  return ""
}
