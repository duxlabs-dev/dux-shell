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

    function test_layoutSourceStripWindowingAndEdgeStacksInQv4() {
        const metrics = {
            gap: 2,
            fullWidth: 48,
            minActiveWidth: 112,
            maxActiveWidth: 120,
            singlePeekWidth: 28,
            twoPeekWidth: 37,
            threePeekWidth: 44,
            maxStackIcons: 3
        };
        const preLayout = MediaSources.layoutSourceStrip(5, 2, 0, metrics, 0);
        compare(preLayout.slots.length, 5);
        compare(preLayout.slots[2].tier, "active");

        const res = MediaSources.layoutSourceStrip(7, 3, 260, metrics, 2);
        verify(res.totalMaxWidth <= 260);
        compare(res.slots[3].tier, "active");
        compare(res.slots[res.start].tier, "peek");
        compare(res.slots[res.start].side, "left");
        compare(res.slots[res.start].stackIndices[0], res.start);
        compare(res.slots[res.end].tier, "peek");
        compare(res.slots[res.end].side, "right");
        compare(res.slots[res.end].stackIndices[0], res.end);
    }
}
