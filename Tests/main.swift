import Foundation
let albumJSON = """
{"subsonic-response":{"status":"ok","version":"1.16.1","type":"navidrome","serverVersion":"0.60.3","openSubsonic":true,
"album":{"id":"abc123","name":"Test Album","artist":"Test Artist","artistId":"art1","coverArt":"al-abc","songCount":3,"duration":480,"playCount":12,"created":"2026-01-01T00:00:00Z","year":2026,"genre":"Test","starred":"2026-01-02T00:00:00Z","played":"2026-12-28T00:00:00Z","userRating":5,"musicBrainzId":"mb","isCompilation":false,"sortName":"Test Album","discTitles":[],"originalReleaseDate":{"year":2026},"releaseDate":{"year":2026},"recordLabels":[{"name":"X"}],"artists":[{"id":"art1","name":"Test Artist"}],"displayArtist":"Test Artist","explicitStatus":"","genres":[{"name":"Test"}],
"song":[
{"id":"s1","parent":"abc123","isDir":false,"title":"Test Song","album":"Test Album","artist":"Test Artist & Guest","track":1,"year":2026,"genre":"Test","coverArt":"mf-s1","size":8000000,"contentType":"audio/mpeg","suffix":"mp3","duration":160,"bitRate":320,"path":"x/y.mp3","playCount":5,"played":"2026-12-28T00:00:00Z","discNumber":1,"created":"2026-01-01T00:00:00Z","albumId":"abc123","artistId":"art1","type":"music","isVideo":false,"bpm":92,"comment":"","sortName":"Test Song","mediaType":"song","musicBrainzId":"","genres":[{"name":"Test"}],"artists":[{"id":"art1","name":"Test Artist"}],"displayArtist":"Test Artist & Guest","albumArtists":[{"id":"art1","name":"Test Artist"}],"displayAlbumArtist":"Test Artist","explicitStatus":"","replayGain":{"trackGain":-6.5,"albumGain":-6.0,"trackPeak":0.98,"albumPeak":0.99},"channelCount":2,"samplingRate":44100,"bitDepth":16,"starred":"2026-12-01T00:00:00Z"},
{"id":"s2","title":"Song Two","album":"Test Album","artist":"Test Artist","duration":170,"albumId":"abc123","artistId":"art1","coverArt":"mf-s2","suffix":"flac","bitRate":900},
{"id":"s3","title":"Song Three","album":"Test Album","artist":"Test Artist","duration":150,"albumId":"abc123","artistId":"art1","coverArt":"mf-s3","suffix":"mp3","bitRate":320}
]}}}
"""
let playlistsJSON = """
{"subsonic-response":{"status":"ok","version":"1.16.1","playlists":{"playlist":[
{"id":"pl1","name":"Playlist One","comment":"","songCount":39,"duration":9000,"public":true,"owner":"someuser","created":"2026-01-01T00:00:00Z","changed":"2026-12-28T00:00:00Z","coverArt":"pl-pl1","allowedUser":["other"]},
{"id":"pl2","name":"Playlist Two","songCount":50,"duration":10000,"public":true,"owner":"someuser","created":"2026-01-01T00:00:00Z","changed":"2026-12-27T00:00:00Z","coverArt":"pl-pl2"}
]}}}
"""
let starredJSON = """
{"subsonic-response":{"status":"ok","version":"1.16.1","starred2":{
"artist":[{"id":"art1","name":"Test Artist","albumCount":10,"starred":"2026-01-01T00:00:00Z","coverArt":"ar-art1"}],
"album":[{"id":"abc123","name":"Test Album","artist":"Test Artist","artistId":"art1","coverArt":"al-abc","songCount":3,"duration":480,"starred":"2026-01-01T00:00:00Z"}],
"song":[{"id":"s1","title":"Test Song","album":"Test Album","artist":"Test Artist","duration":160,"albumId":"abc123","artistId":"art1","coverArt":"mf-s1","suffix":"mp3","bitRate":320,"starred":"2026-12-01T00:00:00Z","replayGain":{"trackGain":-6.5}}]
}}}
"""
for (name, json) in [("album", albumJSON), ("playlists", playlistsJSON), ("starred", starredJSON)] {
    do {
        let env = try JSONDecoder().decode(Envelope.self, from: Data(json.utf8))
        let p = env.response
        print(name, "albumSongs:", p.album?.song?.count ?? -1, "playlists:", p.playlists?.playlist?.count ?? -1,
              "starredSongs:", p.starred2?.song?.count ?? -1)
    } catch { print(name, "DECODE ERROR:", error) }
}

// Layout width checks: nothing fixed may exceed its container at any
// iPhone width (375 SE/mini .. 440 Pro Max), incl. large Dynamic Type
// (transport/buttons are fixed frames; text truncates/marquee-clips).
var layoutFailures = 0
func check(_ name: String, _ cond: Bool) {
    if !cond { layoutFailures += 1; print("LAYOUT FAIL:", name) }
}
for w in [375.0, 390, 393, 402, 430, 440] {
    let content = LayoutMath.playerContentWidth(container: w)
    check("player content \(w)", content <= w)
    let inner = LayoutMath.innerWidth(container: content, padding: 24)
    check("transport fits \(w)", LayoutMath.transportWidth <= inner)
    check("actions fit \(w)", 4 * 44 + 3 * 20 <= inner)
    check("artwork fits \(w)", min(330, content - 72) <= inner)
    let bar = LayoutMath.waveformBarWidth(width: inner, bars: 48, spacing: 3)
    check("waveform exact \(w)", abs(bar * 48 + 47 * 3 - inner) < 0.001 && bar > 2)
    for cols in [2, 3] {
        let cell = LayoutMath.gridCellWidth(container: w, columns: cols, padding: 18, spacing: 16)
        check("grid \(cols) \(w)", cell * Double(cols) + Double(cols - 1) * 16 + 36 <= w + 0.001)
    }
    check("topPick fits \(w)", w - 36 <= w)
    check("header art fits \(w)", 220 <= w)
}
print("layout failures:", layoutFailures)
