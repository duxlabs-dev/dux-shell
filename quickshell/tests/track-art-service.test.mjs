import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const source = readFileSync(new URL("../Services/TrackArtService.qml", import.meta.url), "utf8");
const functions = source.match(/^    function \w+\([^\n]*\) \{\n[\s\S]*?^    \}/gm);
const denylist = JSON.parse(source.match(/readonly property var _artHashDenylist: (\[.*\])$/m)?.[1] ?? "null");
if (!functions || !denylist)
    throw new Error("functions or _artHashDenylist not found in TrackArtService.qml");

function createService(player) {
    const procs = [];
    let ctx;
    const timer = {
        running: false,
        interval: 800,
        restarts: 0,
        start() { this.running = true; this.restarts++; },
        restart() { this.running = true; this.restarts++; },
        stop() { this.running = false; },
        fire() {
            assert.equal(this.running, true);
            this.running = false;
            ctx._onClearDebounceTriggered();
        }
    };
    const quantizer = {
        source: "",
        colors: ["#112233"]
    };
    ctx = vm.createContext({
        _lastArtUrl: "",
        artwork: { url: "", key: "", source: "", colors: [] },
        _candidateArt: null,
        _quantizedArt: { url: "", colors: [] },
        _largestArt: { key: "", url: "", side: 0 },
        loading: false,
        _resolvedCache: {},
        _resolvedCacheOrder: [],
        _resolvedCacheLimit: 16,
        _artHashDenylist: denylist,
        _quantizing: false,
        _queuedArtUrl: "",
        _emptyArtClearMs: 800,
        _playerSwitchClearMs: 250,
        _placeholderArtClearMs: 4000,
        _clearDebounceKey: "",
        _errorRetryUrl: "",
        _errorRetryKey: "",
        _clearDebounce: timer,
        reusedSourceDelay: { running: false, start() { this.running = true; }, stop() { this.running = false; } },
        artUpdate: { stop() {}, restart() {} },
        quantizer,
        activePlayer: player,
        _pendingArtKey: "",
        _pendingSrcUrl: "",
        _requestSerial: 0,
        _lastIssuedSerial: -1,
        _pendingErrorRmSerial: -1,
        Paths: { imagecache: "file:///cache/img", strip: p => p.replace(/^file:\/\//, "") },
        MprisController: { equivalentPlayers: p => (p ? [p] : []) },
        Proc: {
            dmsBin: "/stub/dms",
            runCommand(_id, cmd, cb) {
                procs.push({ cmd, cb });
            }
        }
    });
    Object.defineProperties(ctx, {
        resolvedArtUrl: { get: () => ctx.artwork.url },
        resolvedArtSide: { get: () => (ctx._largestArt.url === ctx.artwork.url ? ctx._largestArt.side : 0) },
        _committedArtKey: { get: () => ctx.artwork.key },
        _committedSrcUrl: { get: () => ctx.artwork.source }
    });
    vm.runInContext(functions.join("\n"), ctx);
    ctx.finishQuantize = () => {
        ctx._quantizing = false;
        ctx._quantizedArt = { url: String(quantizer.source), colors: quantizer.colors.slice() };
        const c = ctx._candidateArt;
        if (c && c.serial === ctx._requestSerial && c.url === String(quantizer.source))
            ctx._publish(c, ctx._quantizedArt.colors);
    };
    return { ctx, procs, timer };
}

test("failed local art probe clears loading and allows retrying the same track", () => {
    const player = {
        dbusName: "org.mpris.MediaPlayer2.mpd",
        identity: "MPD",
        trackTitle: "Song A",
        trackArtist: "Artist A",
        trackArtUrl: "file:///tmp/cover.png",
        metadata: { "mpris:trackid": "/track/1" }
    };
    const { ctx, procs } = createService(player);

    ctx._loadCurrentArtwork();
    assert.equal(ctx.loading, true);
    assert.equal(procs.length, 1);

    procs.shift().cb("", 1);
    assert.equal(ctx.loading, false);
    assert.equal(ctx.resolvedArtUrl, "");

    ctx._loadCurrentArtwork();
    assert.equal(procs.length, 1);
    assert.equal(ctx.loading, true);

    procs.shift().cb("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa 512\n", 0);
    ctx.finishQuantize();
    assert.equal(ctx.loading, false);
    assert.equal(ctx.artReadyFor(player), true);
});

test("player-switch debounce blanking stale cover keeps loading true while new probe is in flight", () => {
    const playerA = {
        dbusName: "org.mpris.MediaPlayer2.spotify",
        identity: "Spotify",
        trackTitle: "Old",
        trackArtist: "A",
        trackArtUrl: "file:///tmp/old.png",
        metadata: { "mpris:trackid": "/a/1" }
    };
    const playerB = {
        dbusName: "org.mpris.MediaPlayer2.mpv",
        identity: "mpv",
        trackTitle: "New",
        trackArtist: "B",
        trackArtUrl: "file:///tmp/new.png",
        metadata: { "mpris:trackid": "/b/1" }
    };
    const { ctx, procs, timer } = createService(playerA);

    ctx._loadCurrentArtwork();
    procs.shift().cb("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb 300\n", 0);
    ctx.finishQuantize();
    assert.equal(ctx.resolvedArtUrl, "file:///cache/img/art_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb");
    assert.equal(ctx.loading, false);

    ctx.activePlayer = playerB;
    ctx._loadCurrentArtwork();
    assert.equal(ctx.loading, true);
    assert.equal(procs.length, 1);
    assert.equal(timer.running, true);
    assert.equal(timer.interval, 250);
    const restartsAfterSwitch = timer.restarts;

    ctx._loadCurrentArtwork();
    assert.equal(timer.running, true);
    assert.equal(timer.restarts, restartsAfterSwitch);

    timer.fire();
    assert.equal(ctx.resolvedArtUrl, "");
    assert.equal(ctx.loading, true);
});

test("player-switch debounce firing during ColorQuantizer blanks stale art without dropping incoming cover", () => {
    const playerA = {
        dbusName: "org.mpris.MediaPlayer2.spotify",
        identity: "Spotify",
        trackTitle: "Old",
        trackArtist: "A",
        trackArtUrl: "file:///tmp/old.png",
        metadata: { "mpris:trackid": "/a/1" }
    };
    const playerB = {
        dbusName: "org.mpris.MediaPlayer2.mpv",
        identity: "mpv",
        trackTitle: "New",
        trackArtist: "B",
        trackArtUrl: "file:///tmp/new.png",
        metadata: { "mpris:trackid": "/b/1" }
    };
    const { ctx, procs, timer } = createService(playerA);

    ctx._loadCurrentArtwork();
    procs.shift().cb("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa 300\n", 0);
    ctx.finishQuantize();

    ctx.activePlayer = playerB;
    ctx._loadCurrentArtwork();
    assert.equal(timer.running, true);
    assert.equal(timer.interval, 250);
    procs.shift().cb("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb 512\n", 0);

    timer.fire();
    assert.equal(ctx.resolvedArtUrl, "");
    assert.equal(ctx.loading, true);

    ctx.finishQuantize();
    assert.equal(ctx.resolvedArtUrl, "file:///cache/img/art_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb");
    assert.equal(ctx.loading, false);
});

test("failed remote download fallback is not cached in _resolvedCache so revisiting retries download", () => {
    const player = {
        dbusName: "org.mpris.MediaPlayer2.spotify",
        identity: "Spotify",
        trackTitle: "T1",
        trackArtist: "A",
        trackArtUrl: "https://i.scdn.co/image/cover1.jpg",
        metadata: { "mpris:trackid": "/t/1" }
    };
    const { ctx, procs } = createService(player);

    ctx._loadCurrentArtwork();
    procs.shift().cb("", 1);
    procs.shift().cb("", 1);
    ctx.finishQuantize();

    player.trackTitle = "T2";
    player.trackArtUrl = "file:///tmp/local2.png";
    player.metadata = { "mpris:trackid": "/t/2" };
    ctx._loadCurrentArtwork();
    procs.shift().cb("cccccccccccccccccccccccccccccccccccccccc 512\n", 0);
    ctx.finishQuantize();

    player.trackTitle = "T1";
    player.trackArtUrl = "https://i.scdn.co/image/cover1.jpg";
    player.metadata = { "mpris:trackid": "/t/1" };
    ctx._loadCurrentArtwork();
    assert.equal(procs.length, 1);
});

test("cached cover hit restores _largestArt side so a late smaller Chrome cover cannot replace it", () => {
    const player = {
        dbusName: "org.mpris.MediaPlayer2.chromium.instance1",
        identity: "Chrome",
        trackTitle: "Track 1",
        trackArtist: "Artist 1",
        trackArtUrl: "file:///tmp/.org.chromium.Chromium.cover1",
        metadata: { "mpris:trackid": "/org/chromium/MediaPlayer2/TrackList/Track1" }
    };
    const { ctx, procs } = createService(player);

    ctx._loadCurrentArtwork();
    procs.shift().cb("1111111111111111111111111111111111111111 512\n", 0);
    ctx.finishQuantize();
    assert.equal(ctx.resolvedArtSide, 512);

    player.trackTitle = "Track 2";
    player.trackArtUrl = "file:///tmp/.org.chromium.Chromium.cover2";
    player.metadata = { "mpris:trackid": "/org/chromium/MediaPlayer2/TrackList/Track2" };
    ctx._loadCurrentArtwork();
    procs.shift().cb("2222222222222222222222222222222222222222 256\n", 0);
    ctx.finishQuantize();
    assert.equal(ctx.resolvedArtSide, 256);

    player.trackTitle = "Track 1";
    player.trackArtUrl = "file:///tmp/.org.chromium.Chromium.cover1_stale_small";
    player.metadata = { "mpris:trackid": "/org/chromium/MediaPlayer2/TrackList/Track1" };
    ctx._loadCurrentArtwork();
    const lateSmallProbe = procs.shift();

    player.trackArtUrl = "file:///tmp/.org.chromium.Chromium.cover1";
    ctx._loadCurrentArtwork();
    assert.equal(ctx.loading, false);
    assert.equal(ctx.resolvedArtUrl, "file:///cache/img/art_1111111111111111111111111111111111111111");
    assert.equal(ctx.resolvedArtSide, 512);

    lateSmallProbe.cb("3333333333333333333333333333333333333333 128\n", 0);
    assert.equal(ctx.resolvedArtUrl, "file:///cache/img/art_1111111111111111111111111111111111111111");
    assert.equal(ctx.resolvedArtSide, 512);
});

test("switching between two non-equivalent players sharing a local cover path probes Player B on disk", () => {
    const playerA = {
        dbusName: "org.mpris.MediaPlayer2.mpd",
        identity: "MPD",
        trackTitle: "MPD Song",
        trackArtist: "Artist A",
        trackArtUrl: "file:///tmp/current_cover.png",
        metadata: { "mpris:trackid": "/mpd/1" }
    };
    const playerB = {
        dbusName: "org.mpris.MediaPlayer2.cmus",
        identity: "cmus",
        trackTitle: "cmus Song",
        trackArtist: "Artist B",
        trackArtUrl: "file:///tmp/current_cover.png",
        metadata: { "mpris:trackid": "/cmus/1" }
    };
    const { ctx, procs } = createService(playerA);

    ctx._loadCurrentArtwork();
    procs.shift().cb("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa 512\n", 0);
    ctx.finishQuantize();

    ctx.activePlayer = playerB;
    ctx._loadCurrentArtwork();
    assert.equal(procs.length, 1);
    assert.equal(ctx.loading, true);

    procs.shift().cb("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb 512\n", 0);
    ctx.finishQuantize();
    assert.equal(ctx.resolvedArtUrl, "file:///cache/img/art_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb");
});

test("pendingMatchesPlayer tracks active pending player while committed art still belongs to prior player", () => {
    const playerA = {
        dbusName: "org.mpris.MediaPlayer2.spotify",
        identity: "Spotify",
        trackTitle: "Old",
        trackArtist: "A",
        trackArtUrl: "file:///tmp/old.png",
        metadata: { "mpris:trackid": "/a/1" }
    };
    const playerB = {
        dbusName: "org.mpris.MediaPlayer2.mpv",
        identity: "mpv",
        trackTitle: "New",
        trackArtist: "B",
        trackArtUrl: "file:///tmp/new.png",
        metadata: { "mpris:trackid": "/b/1" }
    };
    const { ctx, procs } = createService(playerA);

    ctx._loadCurrentArtwork();
    procs.shift().cb("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa 300\n", 0);
    ctx.finishQuantize();
    assert.equal(ctx.artMatchesPlayer(playerA), true);
    assert.equal(ctx.pendingMatchesPlayer(playerA), true);
    assert.equal(ctx.pendingMatchesPlayer(playerB), false);

    ctx.activePlayer = playerB;
    ctx._loadCurrentArtwork();
    assert.equal(ctx.artMatchesPlayer(playerA), true);
    assert.equal(ctx.artMatchesPlayer(playerB), false);
    assert.equal(ctx.pendingMatchesPlayer(playerB), true);
    assert.equal(ctx.pendingMatchesPlayer(playerA), false);
});

test("re-emitting a smaller or unmeasured cached URL for the same track preserves larger cover even mid-quantize", () => {
    const player = {
        dbusName: "org.mpris.MediaPlayer2.chromium.instance1",
        identity: "Chrome",
        trackTitle: "Track 1",
        trackArtist: "Artist 1",
        trackArtUrl: "file:///tmp/.org.chromium.Chromium.thumb96",
        metadata: { "mpris:trackid": "/org/chromium/MediaPlayer2/TrackList/Track1" }
    };
    const { ctx, procs } = createService(player);

    ctx._loadCurrentArtwork();
    procs.shift().cb("9696969696969696969696969696969696969696 96\n", 0);
    ctx.finishQuantize();
    assert.equal(ctx.resolvedArtSide, 96);

    player.trackArtUrl = "file:///tmp/.org.chromium.Chromium.thumb0";
    ctx._loadCurrentArtwork();
    procs.shift().cb("0000000000000000000000000000000000000000 0\n", 0);
    ctx.finishQuantize();

    player.trackArtUrl = "file:///tmp/.org.chromium.Chromium.cover512";
    ctx._loadCurrentArtwork();
    procs.shift().cb("5125125125125125125125125125125125125125 512\n", 0);
    assert.equal(ctx.loading, true);

    player.trackArtUrl = "file:///tmp/.org.chromium.Chromium.thumb96";
    ctx._loadCurrentArtwork();
    assert.equal(ctx.loading, true);
    ctx.finishQuantize();
    assert.equal(ctx.loading, false);
    assert.equal(ctx.resolvedArtUrl, "file:///cache/img/art_5125125125125125125125125125125125125125");
    assert.equal(ctx.resolvedArtSide, 512);
    assert.equal(ctx.artReadyFor(player), true);

    player.trackArtUrl = "file:///tmp/.org.chromium.Chromium.thumb0";
    ctx._loadCurrentArtwork();
    assert.equal(ctx.loading, false);
    assert.equal(ctx.resolvedArtUrl, "file:///cache/img/art_5125125125125125125125125125125125125125");
    assert.equal(ctx.resolvedArtSide, 512);
    assert.equal(ctx.artReadyFor(player), true);
});

test("rapid multi-hop player switches A -> B -> C preserve original switch-clear timer deadline", () => {
    const playerA = {
        dbusName: "org.mpris.MediaPlayer2.spotify",
        identity: "Spotify",
        trackTitle: "A",
        trackArtist: "Artist A",
        trackArtUrl: "file:///tmp/a.png",
        metadata: { "mpris:trackid": "/a/1" }
    };
    const playerB = {
        dbusName: "org.mpris.MediaPlayer2.mpv",
        identity: "mpv",
        trackTitle: "B",
        trackArtist: "Artist B",
        trackArtUrl: "file:///tmp/b.png",
        metadata: { "mpris:trackid": "/b/1" }
    };
    const playerC = {
        dbusName: "org.mpris.MediaPlayer2.vlc",
        identity: "VLC",
        trackTitle: "C",
        trackArtist: "Artist C",
        trackArtUrl: "file:///tmp/c.png",
        metadata: { "mpris:trackid": "/c/1" }
    };
    const { ctx, procs, timer } = createService(playerA);

    ctx._loadCurrentArtwork();
    procs.shift().cb("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa 300\n", 0);
    ctx.finishQuantize();

    ctx.activePlayer = playerB;
    ctx._loadCurrentArtwork();
    assert.equal(timer.running, true);
    const restartsAfterFirstHop = timer.restarts;
    procs.shift();

    ctx.activePlayer = playerC;
    ctx._loadCurrentArtwork();
    assert.equal(timer.running, true);
    assert.equal(timer.restarts, restartsAfterFirstHop);
    assert.equal(ctx._clearDebounceKey, ctx._trackKey(playerC));
    assert.equal(procs.length, 1);

    timer.fire();
    assert.equal(ctx.resolvedArtUrl, "");
    assert.equal(ctx.loading, true);

    procs.shift().cb("cccccccccccccccccccccccccccccccccccccccc 400\n", 0);
    ctx.finishQuantize();
    assert.equal(ctx.resolvedArtUrl, "file:///cache/img/art_cccccccccccccccccccccccccccccccccccccccc");
    assert.equal(ctx.loading, false);
});

test("reportArtError unlinks corrupt or deleted imagecache files safely, survives duplicate reports, cancels on track switch, and never loops", () => {
    const player = {
        dbusName: "org.mpris.MediaPlayer2.spotify",
        identity: "Spotify",
        trackTitle: "Cached Song",
        trackArtist: "Artist",
        trackArtUrl: "https://i.scdn.co/image/song1.jpg",
        metadata: { "mpris:trackid": "/spotify/1" }
    };
    const { ctx, procs } = createService(player);

    ctx._loadCurrentArtwork();
    const hash = ctx.djb2Hash(player.trackArtUrl);
    const cachedUrl = "file:///cache/img/remote_" + hash;
    procs.shift().cb("", 0);
    ctx.finishQuantize();
    assert.equal(ctx.resolvedArtUrl, cachedUrl);
    assert.equal(procs.length, 0);

    ctx.reportArtError("file:///etc/passwd");
    ctx.reportArtError("file:///cache/img/../remote_" + hash);
    assert.equal(procs.length, 0);
    assert.equal(ctx.resolvedArtUrl, cachedUrl);

    ctx.reportArtError(cachedUrl);
    assert.equal(ctx.resolvedArtUrl, "");
    assert.equal(ctx.loading, true);
    assert.equal(procs.length, 1);
    assert.deepEqual(Array.from(procs[0].cmd), ["rm", "-f", "/cache/img/remote_" + hash]);

    ctx.reportArtError(cachedUrl);
    assert.equal(procs.length, 1);

    ctx._loadCurrentArtwork();
    assert.equal(procs.length, 1);
    assert.equal(ctx.loading, true);

    procs.shift().cb("", 0);
    assert.equal(procs.length, 1);
    procs.shift().cb("", 1);
    assert.equal(procs.length, 1);
    procs.shift().cb("", 0);
    ctx.finishQuantize();
    assert.equal(ctx.resolvedArtUrl, cachedUrl);
    assert.equal(ctx.loading, false);

    ctx.reportArtError(cachedUrl);
    assert.equal(ctx.resolvedArtUrl, "");
    assert.equal(ctx.loading, false);
    assert.equal(ctx._lookupResolvedCache(player.trackArtUrl, ctx._trackKey(player)), null);
    assert.equal(procs.length, 1);
    assert.deepEqual(Array.from(procs.shift().cmd), ["rm", "-f", "/cache/img/remote_" + hash]);
    assert.equal(procs.length, 0);

    player.trackTitle = "Second Song";
    player.trackArtUrl = "https://i.scdn.co/image/song2.jpg";
    player.metadata = { "mpris:trackid": "/spotify/2" };
    ctx._loadCurrentArtwork();
    const hash2 = ctx.djb2Hash(player.trackArtUrl);
    const cachedUrl2 = "file:///cache/img/remote_" + hash2;
    procs.shift().cb("", 0);
    ctx.finishQuantize();
    assert.equal(ctx.resolvedArtUrl, cachedUrl2);

    ctx.reportArtError(cachedUrl2);
    assert.equal(procs.length, 1);
    const staleRm = procs.shift();
    player.trackTitle = "Third Song";
    player.trackArtUrl = "https://i.scdn.co/image/song3.jpg";
    player.metadata = { "mpris:trackid": "/spotify/3" };
    ctx._loadCurrentArtwork();
    assert.equal(procs.length, 1);
    staleRm.cb("", 0);
    assert.equal(procs.length, 1);
    procs.shift().cb("", 0);
    ctx.finishQuantize();

    const hash3 = ctx.djb2Hash(player.trackArtUrl);
    const cachedUrl3 = "file:///cache/img/remote_" + hash3;
    assert.equal(ctx.resolvedArtUrl, cachedUrl3);
    ctx.reportArtError(cachedUrl3);
    assert.equal(procs.length, 1);
    procs.shift().cb("", 1);
    assert.equal(procs.length, 0);
    assert.equal(ctx.loading, false);
    assert.equal(ctx.resolvedArtUrl, "");
});
