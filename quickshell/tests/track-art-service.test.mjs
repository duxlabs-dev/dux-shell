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
        _clearDebounce: timer,
        reusedSourceDelay: { running: false, start() { this.running = true; }, stop() { this.running = false; } },
        artUpdate: { stop() {}, restart() {} },
        quantizer,
        activePlayer: player,
        _pendingArtKey: "",
        _pendingSrcUrl: "",
        _requestSerial: 0,
        _lastIssuedSerial: -1,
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

test("HTTP(S) track change before artUrl updates defers via reusedSourceDelay and keeps artReadyFor false", () => {
    const player = {
        dbusName: "org.mpris.MediaPlayer2.spotify",
        identity: "Spotify",
        trackTitle: "Track 1",
        trackArtist: "Artist 1",
        trackArtUrl: "https://i.scdn.co/image/t1.jpg",
        metadata: { "mpris:trackid": "/track/1" }
    };
    const { ctx, procs } = createService(player);

    ctx._loadCurrentArtwork();
    procs.shift().cb("", 0);
    ctx.finishQuantize();
    assert.equal(ctx.artReadyFor(player), true);

    player.trackTitle = "Track 2";
    player.metadata = { "mpris:trackid": "/track/2" };
    ctx._loadCurrentArtwork();
    assert.equal(ctx.reusedSourceDelay.running, true);
    assert.equal(ctx.loading, true);
    assert.equal(ctx.artReadyFor(player), false);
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
