import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";
import { loadScript } from "./qml-script.mjs";

const MediaSources = loadScript(new URL("../Modules/DDash/Media/MediaSources.js", import.meta.url));

function loadMprisController() {
    const source = readFileSync(new URL("../Services/MprisController.qml", import.meta.url), "utf8");
    const MprisPlaybackState = { Stopped: 0, Playing: 1, Paused: 2 };
    const SessionData = {
        pinnedPlayerIdentity: "",
        lastPlayerIdentity: "",
        set(key, value) {
            this[key] = value;
        }
    };
    const state = {
        _appTitleSuffixes: ["youtube", "youtube music", "soundcloud", "spotify", "chrome", "chromium", "firefox", "brave", "vivaldi", "twitch"],
        availablePlayers: [],
        activePlayer: null,
        selectionHoldCount: 0,
        _idleGraceTimer: { running: false },
        get pinnedIdentity() {
            return SessionData.pinnedPlayerIdentity || "";
        },
        MprisPlaybackState,
        SessionData,
        MediaSources
    };
    const context = vm.createContext(state);
    context.root = context;
    for (const [, name, rawArgs, body] of source.matchAll(/^    function (\w+)\(([^)]*)\)(?::\s*[\w<>]+)?\s*\{([\s\S]*?)^    \}/gm)) {
        const args = rawArgs
            .split(",")
            .map(arg => arg.trim().split(":")[0].trim())
            .filter(Boolean)
            .join(", ");
        vm.runInContext(`function ${name}(${args}) {${body}}`, context);
    }
    return context;
}

test("single Zen tab merges MPRIS player and PipeWire stream without duplication", () => {
    const players = [{
        key: "org.mpris.MediaPlayer2.firefox.instance_1_54",
        identity: "Mozilla zen",
        desktopEntry: "zen",
        title: "lofi hip hop radio 📚 beats to relax/study to",
        url: "https://www.youtube.com/watch?v=rFZHOHl-L8A",
        ref: { id: "mpris-zen" }
    }];
    const streams = [{
        key: "641",
        appName: "Zen",
        binary: "zen-bin",
        mediaName: "lofi hip hop radio 📚 beats to relax/study to - YouTube",
        ref: { id: "pw-zen" }
    }];

    const result = MediaSources.buildSources(players, streams, "mpris:" + players[0].key);
    assert.equal(result.length, 1);
    assert.equal(result[0].kind, "mpris");
    assert.equal(result[0].isActive, true);
    assert.deepEqual(result[0].player, { id: "mpris-zen" });
    assert.deepEqual(result[0].stream, { id: "pw-zen" });
    assert.equal(result[0].chipLabel, "Mozilla zen");
    assert.equal(result[0].appId, "zen");
});

test("two simultaneous Zen tabs keep one MPRIS source and one disambiguated stream", () => {
    const players = [{
        key: "org.mpris.MediaPlayer2.firefox.instance_1_54",
        identity: "Mozilla zen",
        desktopEntry: "zen",
        title: "lofi hip hop radio",
        url: "https://www.youtube.com/watch?v=1",
        ref: { id: "mpris-zen" }
    }];
    const streams = [
        {
            key: "642",
            appName: "Zen",
            binary: "zen-bin",
            mediaName: "Rust Async Deep Dive - YouTube",
            ref: { id: "pw-rust" }
        },
        {
            key: "641",
            appName: "Zen",
            binary: "zen-bin",
            mediaName: "lofi hip hop radio - YouTube",
            ref: { id: "pw-lofi" }
        }
    ];

    const result = MediaSources.buildSources(players, streams, "mpris:" + players[0].key);
    assert.equal(result.length, 2);
    assert.equal(result[0].kind, "mpris");
    assert.deepEqual(result[0].stream, { id: "pw-lofi" });
    assert.equal(result[0].chipLabel, "Mozilla zen · lofi hip hop radio");

    assert.equal(result[1].kind, "stream");
    assert.deepEqual(result[1].stream, { id: "pw-rust" });
    assert.equal(result[1].chipLabel, "Zen · Rust Async Deep Dive");
});

test("Zen + Spotify produces two MPRIS entries paired to their own streams", () => {
    const players = [
        {
            key: "zen",
            identity: "Mozilla zen",
            desktopEntry: "zen",
            title: "Rust Async Deep Dive",
            url: "https://www.youtube.com/watch?v=2",
            ref: { id: "mpris-zen" }
        },
        {
            key: "spotify",
            identity: "Spotify",
            desktopEntry: "spotify",
            title: "Midnight City",
            url: "https://open.spotify.com/track/1",
            ref: { id: "mpris-spotify" }
        }
    ];
    const streams = [
        { key: "10", appName: "Spotify", binary: "spotify", mediaName: "Spotify", ref: { id: "pw-spotify" } },
        { key: "11", appName: "Zen", binary: "zen-bin", mediaName: "Rust Async Deep Dive - YouTube", ref: { id: "pw-zen" } }
    ];

    const result = MediaSources.buildSources(players, streams, "mpris:zen");
    assert.equal(result.length, 2);
    assert.equal(result[0].kind, "mpris");
    assert.equal(result[0].chipLabel, "Mozilla zen");
    assert.deepEqual(result[0].stream, { id: "pw-zen" });
    assert.equal(result[1].kind, "mpris");
    assert.equal(result[1].chipLabel, "Spotify");
    assert.deepEqual(result[1].stream, { id: "pw-spotify" });
});

test("Zen + scrcpy produces one MPRIS entry and one stream entry", () => {
    const players = [{
        key: "zen",
        identity: "Mozilla zen",
        desktopEntry: "zen",
        title: "lofi hip hop radio",
        url: "https://www.youtube.com/watch?v=1",
        ref: { id: "mpris-zen" }
    }];
    const streams = [
        { key: "641", appName: "Zen", binary: "zen-bin", mediaName: "lofi hip hop radio - YouTube", ref: { id: "pw-zen" } },
        { key: "653", appName: "scrcpy", binary: "scrcpy", mediaName: "scrcpy", ref: { id: "pw-scrcpy" } }
    ];

    const result = MediaSources.buildSources(players, streams, "stream:653");
    assert.equal(result.length, 2);
    assert.equal(result[0].kind, "mpris");
    assert.equal(result[0].isActive, false);
    assert.equal(result[1].kind, "stream");
    assert.equal(result[1].isActive, true);
    assert.equal(result[1].chipLabel, "scrcpy");
    assert.equal(result[1].appId, "scrcpy");
    assert.deepEqual(result[1].stream, { id: "pw-scrcpy" });
});

test("Zen YouTube hover preview is filtered out unless it is the active player", () => {
    const players = [
        {
            key: "zen-preview",
            identity: "Mozilla zen",
            desktopEntry: "zen",
            title: "Home",
            url: "https://www.youtube.com/?bp=1",
            ref: { id: "preview" }
        },
        {
            key: "spotify",
            identity: "Spotify",
            desktopEntry: "spotify",
            title: "Track",
            url: "",
            ref: { id: "spotify" }
        }
    ];

    const filtered = MediaSources.buildSources(players, [], "mpris:spotify");
    assert.equal(filtered.length, 1);
    assert.equal(filtered[0].chipLabel, "Spotify");

    const keptActive = MediaSources.buildSources(players, [], "mpris:zen-preview");
    assert.equal(keptActive.length, 2);
});

test("resolveAppId normalizes desktop suffixes and Mozilla zen identity", () => {
    assert.equal(MediaSources.resolveAppId("app.zen_browser.zen.desktop", "Mozilla zen", "zen"), "app.zen_browser.zen");
    assert.equal(MediaSources.resolveAppId("", "Mozilla zen", "zen-bin"), "zen");
    assert.equal(MediaSources.resolveAppId("", "Spotify", "spotify"), "Spotify");
});

test("activeSourceIndex resolves explicit key, isActive fallback, and boundary cases", () => {
    const sources = [
        { key: "mpris:1", isActive: false },
        { key: "mpris:2", isActive: true },
        { key: "mpris:3", isActive: false },
        { key: "stream:4", isActive: false }
    ];

    assert.equal(MediaSources.activeSourceIndex([], "mpris:1"), -1);
    assert.equal(MediaSources.activeSourceIndex(sources, "mpris:1"), 0);
    assert.equal(MediaSources.activeSourceIndex(sources, "mpris:2"), 1);
    assert.equal(MediaSources.activeSourceIndex(sources, "mpris:3"), 2);
    assert.equal(MediaSources.activeSourceIndex(sources, "stream:4"), 3);
    assert.equal(MediaSources.activeSourceIndex(sources, "missing"), 1);
    assert.equal(MediaSources.activeSourceIndex([{ key: "mpris:1", isActive: false }], "missing"), 0);
});

test("stepLinearIndex clamps cleanly at rail boundaries", () => {
    assert.equal(MediaSources.stepLinearIndex(0, 0, 1), -1);
    assert.equal(MediaSources.stepLinearIndex(4, 0, -1), 0);
    assert.equal(MediaSources.stepLinearIndex(4, 0, 1), 1);
    assert.equal(MediaSources.stepLinearIndex(4, 3, 1), 3);
    assert.equal(MediaSources.stepLinearIndex(4, 3, -1), 2);
});

test("empty inputs and blank metadata are handled safely", () => {
    assert.equal(MediaSources.buildSources([], [], "").length, 0);
    assert.equal(MediaSources.buildSources(null, undefined, "").length, 0);

    const result = MediaSources.buildSources(
        [{ key: "p1", identity: "", desktopEntry: "", title: "", url: "" }],
        [{ key: "s1", appName: "", binary: "", mediaName: "" }],
        ""
    );
    assert.equal(result.length, 2);
    assert.equal(result[0].kind, "mpris");
    assert.equal(result[1].kind, "stream");
});

test("seek-flush contradicting-title veto stops player from stealing sibling stream", () => {
    const players = [{
        key: "zen",
        identity: "Mozilla zen",
        desktopEntry: "zen",
        title: "Video B",
        url: "https://www.youtube.com/watch?v=2",
        ref: { id: "mpris-zen" }
    }];
    const streams = [{
        key: "641",
        appName: "Zen",
        binary: "zen-bin",
        mediaName: "Video A - YouTube",
        ref: { id: "pw-tab1" }
    }];

    const result = MediaSources.buildSources(players, streams, "mpris:zen");
    assert.equal(result.length, 2);
    assert.equal(result[0].kind, "mpris");
    assert.equal(result[0].stream, null);
    assert.equal(result[1].kind, "stream");
    assert.deepEqual(result[1].stream, { id: "pw-tab1" });
    assert.equal(result[1].hasMprisSibling, true);
});

test("recreated generic stream pairs to player over specific contradicting sibling stream", () => {
    const players = [{
        key: "zen",
        identity: "Mozilla zen",
        desktopEntry: "zen",
        title: "Video B",
        url: "https://www.youtube.com/watch?v=2",
        ref: { id: "mpris-zen" }
    }];
    const streams = [
        {
            key: "641",
            appName: "Zen",
            binary: "zen-bin",
            mediaName: "Video A - YouTube",
            ref: { id: "pw-tab1" }
        },
        {
            key: "649",
            appName: "Zen",
            binary: "zen-bin",
            mediaName: "AudioStream",
            ref: { id: "pw-generic" }
        }
    ];

    const result = MediaSources.buildSources(players, streams, "mpris:zen");
    assert.equal(result.length, 2);
    assert.equal(result[0].kind, "mpris");
    assert.deepEqual(result[0].stream, { id: "pw-generic" });
    assert.equal(result[1].kind, "stream");
    assert.deepEqual(result[1].stream, { id: "pw-tab1" });
});

test("stabilizeSourceOrder preserves first-seen slot across single-MPRIS browser tab takeover", () => {
    const zenVideoA = {
        key: "zen",
        identity: "Mozilla zen",
        desktopEntry: "zen",
        title: "Video A",
        url: "https://www.youtube.com/watch?v=1",
        ref: { id: "mpris-zen" }
    };
    const zenVideoB = {
        key: "zen",
        identity: "Mozilla zen",
        desktopEntry: "zen",
        title: "Video B",
        url: "https://www.youtube.com/watch?v=2",
        ref: { id: "mpris-zen" }
    };
    const pwVideoA = {
        key: "641",
        appName: "Zen",
        binary: "zen-bin",
        mediaName: "Video A - YouTube",
        ref: { id: "pw-tab1" }
    };
    const pwVideoB = {
        key: "642",
        appName: "Zen",
        binary: "zen-bin",
        mediaName: "Video B - YouTube",
        ref: { id: "pw-tab2" }
    };

    const s1 = MediaSources.buildSources([zenVideoA], [pwVideoA], "mpris:zen");
    const ordered1 = MediaSources.stabilizeSourceOrder(s1, []);
    assert.equal(ordered1.length, 1);
    assert.equal(ordered1[0].title, "Video A");

    const s2 = MediaSources.buildSources([zenVideoB], [pwVideoA, pwVideoB], "mpris:zen");
    const ordered2 = MediaSources.stabilizeSourceOrder(s2, ordered1.map(MediaSources.orderRecord));
    assert.equal(ordered2.length, 2);
    assert.equal(ordered2[0].title, "Video A");
    assert.equal(ordered2[0].kind, "stream");
    assert.equal(ordered2[1].title, "Video B");
    assert.equal(ordered2[1].kind, "mpris");

    const spotify1 = { key: "spotify", identity: "Spotify", desktopEntry: "spotify", title: "Song 1", url: "", ref: { id: "sp" } };
    const spotify2 = { key: "spotify", identity: "Spotify", desktopEntry: "spotify", title: "Song 2", url: "", ref: { id: "sp" } };
    const mixed1 = MediaSources.stabilizeSourceOrder(MediaSources.buildSources([zenVideoA, spotify1], [pwVideoA], "mpris:zen"), []);
    const mixed2 = MediaSources.stabilizeSourceOrder(
        MediaSources.buildSources([zenVideoA, spotify2], [pwVideoA], "mpris:zen"),
        mixed1.map(MediaSources.orderRecord)
    );
    assert.equal(mixed2[0].baseLabel, "Mozilla zen");
    assert.equal(mixed2[1].baseLabel, "Spotify");
});

test("appNamesMatch avoids 2-char substring false positives while allowing exact 2-char match", () => {
    assert.equal(MediaSources.appNamesMatch("in", "", "Audio Input", "audio-input"), false);
    assert.equal(MediaSources.appNamesMatch("qq", "qq", "QQ", "qq"), true);
});

test("stabilizeSourceOrder falls back to key match when player track changes", () => {
    const prev = [
        { key: "stream:10", sig: "zen::title::video a" },
        { key: "mpris:spotify", sig: "spotify::title::old song" }
    ];
    const next = [
        { key: "mpris:spotify", kind: "mpris", appId: "spotify", baseLabel: "Spotify", title: "New Song" },
        { key: "stream:10", kind: "stream", appId: "zen", baseLabel: "Zen", title: "Video A" }
    ];
    const ordered = MediaSources.stabilizeSourceOrder(next, prev);
    assert.deepEqual(Array.from(ordered, x => x.key), ["stream:10", "mpris:spotify"]);
});

test("sourceSignature falls back to entry key for generic titles", () => {
    const generic = { key: "stream:42", appId: "zen", baseLabel: "Zen", title: "AudioStream" };
    assert.equal(MediaSources.sourceSignature(generic), "stream:42");
});

test("duplicate same-app streams with empty titles get numbered labels", () => {
    const streams = [
        { key: "641", appName: "Zen", binary: "zen-bin", mediaName: "", ref: { id: "pw-1" } },
        { key: "642", appName: "Zen", binary: "zen-bin", mediaName: "", ref: { id: "pw-2" } }
    ];
    const result = MediaSources.buildSources([], streams, "stream:641");
    assert.equal(result.length, 2);
    assert.equal(result[0].chipLabel, "Zen 1");
    assert.equal(result[1].chipLabel, "Zen 2");
});

test("stabilizeSourceOrder preserves slots across Chromium, Chrome, and Brave tab takeover", () => {
    const cases = [
        {
            key: "chromium",
            identity: "Chromium",
            desktopEntry: "chromium-browser",
            expectedAppId: "chromium-browser",
            appName: "Chromium",
            binary: "chromium"
        },
        {
            key: "chrome",
            identity: "Google Chrome",
            desktopEntry: "google-chrome-stable",
            expectedAppId: "google-chrome-stable",
            appName: "Google Chrome",
            binary: "chrome"
        },
        {
            key: "brave",
            identity: "Brave",
            desktopEntry: "com.brave.Browser",
            expectedAppId: "com.brave.Browser",
            appName: "Brave",
            binary: "brave"
        }
    ];

    for (const browser of cases) {
        const playerA = {
            key: browser.key,
            identity: browser.identity,
            desktopEntry: browser.desktopEntry,
            title: "First Tab Lecture",
            url: "https://www.youtube.com/watch?v=1",
            ref: { id: "mpris-" + browser.key }
        };
        const playerB = {
            key: browser.key,
            identity: browser.identity,
            desktopEntry: browser.desktopEntry,
            title: "Second Tab Stream",
            url: "https://www.youtube.com/watch?v=2",
            ref: { id: "mpris-" + browser.key }
        };
        const streamA = {
            key: "701",
            appName: browser.appName,
            appId: "audio-card",
            binary: browser.binary,
            mediaName: "First Tab Lecture - YouTube",
            ref: { id: "pw-a" }
        };
        const streamB = {
            key: "702",
            appName: browser.appName,
            appId: "audio-card",
            binary: browser.binary,
            mediaName: "Second Tab Stream - YouTube",
            ref: { id: "pw-b" }
        };

        const ordered1 = MediaSources.stabilizeSourceOrder(
            MediaSources.buildSources([playerA], [streamA], "mpris:" + browser.key),
            []
        );
        assert.equal(ordered1.length, 1, browser.key);
        assert.equal(ordered1[0].title, "First Tab Lecture", browser.key);

        const ordered2 = MediaSources.stabilizeSourceOrder(
            MediaSources.buildSources([playerB], [streamA, streamB], "mpris:" + browser.key),
            ordered1.map(MediaSources.orderRecord)
        );
        assert.equal(ordered2.length, 2, browser.key);
        assert.equal(ordered2[0].kind, "stream", browser.key);
        assert.equal(ordered2[0].title, "First Tab Lecture", browser.key);
        assert.equal(ordered2[0].appId, browser.expectedAppId, browser.key);
        assert.equal(ordered2[1].kind, "mpris", browser.key);
        assert.equal(ordered2[1].title, "Second Tab Stream", browser.key);
    }
});

test("com.spotify.Client does not pair with Steam Client WebHelper", () => {
    assert.equal(MediaSources.normalizeAppToken("com.spotify.Client"), "spotify");
    assert.equal(MediaSources.appNamesMatch("Spotify", "com.spotify.Client", "Steam Client WebHelper", "steamwebhelper"), false);

    const players = [{
        key: "spotify",
        identity: "Spotify",
        desktopEntry: "com.spotify.Client",
        title: "",
        url: "",
        ref: { id: "mpris-spotify" }
    }];
    const streams = [{
        key: "501",
        appName: "Steam Client WebHelper",
        binary: "steamwebhelper",
        mediaName: "Playback",
        ref: { id: "pw-steam" }
    }];

    const result = MediaSources.buildSources(players, streams, "mpris:spotify");
    assert.equal(result.length, 2);
    assert.equal(result[0].kind, "mpris");
    assert.equal(result[0].stream, null);
    assert.equal(result[1].kind, "stream");
    assert.equal(result[1].hasMprisSibling, false);
});

test("appNamesMatch enforces token boundaries and rejects generic single-word collisions", () => {
    assert.equal(MediaSources.appNamesMatch("Music", "org.gnome.Music", "YouTube Music", "youtube-music"), false);
    assert.equal(MediaSources.appNamesMatch("Music", "org.gnome.Music", "GNOME Music", "gnome-music"), true);
    assert.equal(MediaSources.appNamesMatch("Web", "org.gnome.Epiphany", "WEBRTC VoiceEngine", "discord"), false);
    assert.equal(MediaSources.appNamesMatch("Web", "", "WEBRTC VoiceEngine", "webrtc"), false);
    assert.equal(MediaSources.appNamesMatch("Mozilla zen", "zen", "zenity", "zenity"), false);
});

test("MprisController holds selection across unpin and successor, switches on pin, and skips hover previews", () => {
    const mpris = loadMprisController();
    const { MprisPlaybackState, SessionData } = mpris;
    const makePlayer = (identity, state, extra = {}) => Object.assign({
        identity,
        desktopEntry: "",
        playbackState: state,
        isPlaying: state === MprisPlaybackState.Playing,
        canControl: true,
        trackTitle: identity + " Track",
        trackArtist: "Artist",
        trackAlbum: "",
        metadata: {}
    }, extra);

    const zenHover = makePlayer("Mozilla zen", MprisPlaybackState.Playing, {
        desktopEntry: "app.zen_browser.zen",
        metadata: { "xesam:url": "https://www.youtube.com/?bp=1" }
    });
    SessionData.lastPlayerIdentity = "Mozilla zen";
    mpris.availablePlayers = [zenHover];
    mpris._resolveActivePlayer();
    assert.equal(mpris.isFirefoxYoutubeHoverPreview(zenHover), true);
    assert.equal(mpris.activePlayer, null);

    const spotify = makePlayer("Spotify", MprisPlaybackState.Playing);
    const vlc = makePlayer("VLC", MprisPlaybackState.Paused);
    mpris.availablePlayers = [spotify, vlc];
    mpris.addSelectionHold();
    SessionData.pinnedPlayerIdentity = "VLC";
    mpris.setActivePlayer(vlc);

    mpris.setPinned("");
    assert.equal(SessionData.pinnedPlayerIdentity, "");
    assert.equal(mpris.activePlayer, vlc);

    mpris.setActivePlayer(spotify);
    mpris.setPinned("VLC");
    assert.equal(SessionData.pinnedPlayerIdentity, "VLC");
    assert.equal(mpris.activePlayer, vlc);

    mpris.setPinned("NonExistentPlayer");
    assert.equal(mpris.activePlayer, vlc);
    mpris.setPinned("");

    const mpvOld = makePlayer("mpv", MprisPlaybackState.Paused, { dbusName: "org.mpris.MediaPlayer2.mpv.1" });
    const mpvNew = makePlayer("mpv", MprisPlaybackState.Paused, { dbusName: "org.mpris.MediaPlayer2.mpv.2" });
    mpris.availablePlayers = [spotify, mpvOld];
    mpris.setActivePlayer(mpvOld);
    mpris.availablePlayers = [spotify, mpvNew];
    mpris._resolveActivePlayer();
    assert.equal(mpris.activePlayer, mpvNew);

    mpris.removeSelectionHold();
    assert.equal(mpris.activePlayer, spotify);
});

test("non-ASCII CJK titles preserve sibling-tab contradicting-title veto and content signatures", () => {
    const players = [{
        key: "zen",
        identity: "Mozilla zen",
        desktopEntry: "zen",
        title: "アイドル",
        url: "https://www.youtube.com/watch?v=2",
        ref: { id: "mpris-zen" }
    }];
    const streams = [{
        key: "641",
        appName: "Zen",
        binary: "zen-bin",
        mediaName: "夜に駆ける - YouTube",
        ref: { id: "pw-tab1" }
    }];
    const built = MediaSources.buildSources(players, streams, "mpris:zen");
    assert.equal(built.length, 2);
    assert.equal(MediaSources.sourceSignature(built[1]), "zen::title::夜に駆ける");
});

test("GStreamer Playback Stream pairs with its own single-stream MPRIS player", () => {
    const players = [{
        key: "amberol",
        identity: "Amberol",
        desktopEntry: "io.bassi.Amberol",
        title: "Track One",
        url: ""
    }];
    const streams = [{
        key: "77",
        appName: "Amberol",
        appId: "io.bassi.Amberol",
        binary: "amberol",
        mediaName: "Playback Stream"
    }];
    const built = MediaSources.buildSources(players, streams, "mpris:amberol");
    assert.equal(built.length, 1);
    assert.equal(built[0].kind, "mpris");
    assert.ok(built[0].stream);
});

test("Object.prototype names and empty index-0 player keys produce clean labels and mpris:0 key", () => {
    const proto = MediaSources.buildSources([
        { key: "p1", identity: "Constructor", desktopEntry: "constructor", title: "", url: "" }
    ], [], "mpris:p1");
    assert.equal(proto[0].chipLabel, "Constructor");

    const unnamed = MediaSources.buildSources([
        { key: "", identity: "AppA", desktopEntry: "appa", title: "Song A", url: "" },
        { key: "", identity: "AppB", desktopEntry: "appb", title: "Song B", url: "" }
    ], [], "");
    assert.equal(unnamed[0].key, "mpris:0");
    assert.equal(unnamed[1].key, "mpris:1");
});

function stripMetricsFor(railWidth, count, gap = 2) {
    return {
        gap,
        fullWidth: count >= 4 ? 48 : 52,
        minActiveWidth: 112,
        maxActiveWidth: Math.max(112, Math.round(railWidth * 0.46)),
        singlePeekWidth: 28,
        twoPeekWidth: 37,
        threePeekWidth: 44,
        maxStackIcons: 3
    };
}

test("layoutSourceStrip handles empty counts and populates startup slots when railWidth <= 0", () => {
    const empty = MediaSources.layoutSourceStrip(0, 0, 260, stripMetricsFor(260, 0), 0);
    assert.equal(empty.start, 0);
    assert.equal(empty.end, -1);
    assert.deepEqual(Array.from(empty.slots), []);

    const preLayout = MediaSources.layoutSourceStrip(4, 2, 0, stripMetricsFor(0, 4), 0);
    assert.equal(preLayout.start, 0);
    assert.equal(preLayout.end, 3);
    assert.equal(preLayout.slots.length, 4);
    assert.equal(preLayout.slots[2].tier, "active");
    assert.equal(preLayout.slots[0].tier, "full");
    assert.deepEqual(Array.from(preLayout.slots[2].stackIndices), [2]);
});

test("layoutSourceStrip fits all pills without peek stacks when railWidth has room", () => {
    const res = MediaSources.layoutSourceStrip(3, 1, 320, stripMetricsFor(320, 3), 0);
    assert.equal(res.start, 0);
    assert.equal(res.end, 2);
    assert.deepEqual(Array.from(res.slots, s => s.tier), ["full", "active", "full"]);
    assert.equal(res.slots[1].targetWidth, 147);
    assert.equal(res.totalMaxWidth, 147 + 52 * 2 + 2 * 2);
});

test("layoutSourceStrip builds 2-icon and 3-icon directional stacks and peels one source per click", () => {
    const w = 260;
    const m = stripMetricsFor(w, 7, 2);

    const atStart = MediaSources.layoutSourceStrip(7, 0, w, m, 0);
    assert.equal(atStart.start, 0);
    assert.equal(atStart.slots[0].tier, "active");
    assert.equal(atStart.slots[atStart.end].tier, "peek");
    assert.equal(atStart.slots[atStart.end].side, "right");
    assert.equal(atStart.slots[atStart.end].targetWidth, 44);
    assert.deepEqual(
        Array.from(atStart.slots[atStart.end].stackIndices),
        [atStart.end, atStart.end + 1, atStart.end + 2]
    );

    // Clicking the right boundary pill activates its front source and peels the next hidden neighbor into view.
    const nextIdx = atStart.slots[atStart.end].stackIndices[0];
    const peeled = MediaSources.layoutSourceStrip(7, nextIdx, w, m, atStart.start);
    assert.equal(peeled.slots[nextIdx].tier, "active");
    assert.ok(peeled.end >= nextIdx + 1);
    assert.equal(peeled.slots[peeled.start].tier, "peek");
    assert.equal(peeled.slots[peeled.start].side, "left");
    assert.equal(peeled.slots[peeled.start].stackIndices[0], peeled.start);

    // When only 1 hidden source remains off the left edge (start === 1), left peek renders a 2-icon 37px stack [1, 0].
    if (peeled.start === 1) {
        assert.equal(peeled.slots[1].targetWidth, 37);
        assert.deepEqual(Array.from(peeled.slots[1].stackIndices), [1, 0]);
        assert.equal(peeled.slots[1].hiddenBeyond, 1);
    }
});

test("layoutSourceStrip keeps activeCap monotonic across 2-to-3 stack threshold and never overflows down to 1px", () => {
    for (const gap of [2, 4]) {
        let prevCap = 0;
        for (let w = 170; w <= 225; w++) {
            const res = MediaSources.layoutSourceStrip(8, 4, w, stripMetricsFor(w, 8, gap), 3);
            assert.ok(res.totalMaxWidth <= w);
            assert.ok(res.activeCap >= prevCap);
            prevCap = res.activeCap;
        }
    }

    for (const gap of [2, 4]) {
        for (let n = 1; n <= 9; n++) {
            for (const w of [1, 20, 48, 82, 95, 112, 116, 165, 190, 204, 240, 310, 420]) {
                const m = stripMetricsFor(w, n, gap);
                for (let ai = 0; ai < n; ai++) {
                    const r1 = MediaSources.layoutSourceStrip(n, ai, w, m, Math.max(0, ai - 1));
                    assert.ok(r1.totalMaxWidth <= w);
                    const r2 = MediaSources.layoutSourceStrip(n, ai, w, m, r1.start);
                    assert.equal(r2.start, r1.start);
                    assert.equal(r2.end, r1.end);
                }
            }
        }
    }
});
