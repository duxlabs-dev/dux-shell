import QtQuick
import QtTest
import "../../Modules/DDash/Media/MediaSources.js" as MediaSources

TestCase {
    name: "MediaSources"

    function test_nonAsciiTitlesKeepSiblingStreamsSeparateInQv4() {
        const players = [{
            key: "zen",
            identity: "Mozilla zen",
            desktopEntry: "zen",
            title: "アイドル",
            url: "https://www.youtube.com/watch?v=2"
        }];
        const streams = [{
            key: "641",
            appName: "Zen",
            binary: "zen-bin",
            mediaName: "夜に駆ける - YouTube"
        }];
        const built = MediaSources.buildSources(players, streams, "mpris:zen");
        compare(built.length, 2);
        compare(MediaSources.sourceSignature(built[1]), "zen::title::夜に駆ける");
        compare(MediaSources.isGenericMediaName("---", "Zen", "zen-bin", "Mozilla zen", "zen"), true);
    }

    function test_prototypeKeysPlaybackStreamAndZeroIndexFallbackInQv4() {
        const proto = MediaSources.buildSources([{
            key: "p1",
            identity: "Constructor",
            desktopEntry: "constructor",
            title: "",
            url: ""
        }], [{
            key: "77",
            appName: "Constructor",
            appId: "org.example.Constructor",
            binary: "constructor",
            mediaName: "Playback Stream"
        }], "mpris:p1");
        compare(proto.length, 1);
        compare(proto[0].chipLabel, "Constructor");

        const unnamed = MediaSources.buildSources([
            { key: "", identity: "AppA", desktopEntry: "appa", title: "Song A", url: "" },
            { key: "", identity: "AppB", desktopEntry: "appb", title: "Song B", url: "" }
        ], [], "");
        compare(unnamed[0].key, "mpris:0");
        compare(unnamed[1].key, "mpris:1");
    }
}
