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

    function test_layoutSourceStripSlimIconsAndOverflowDotButtonInQv4() {
        const metrics = {
            gap: 2,
            fullWidth: 32,
            overflowWidth: 36,
            minActiveWidth: 112,
            comfortActiveWidth: 140,
            maxActiveWidth: 161
        };
        const preLayout = MediaSources.layoutSourceStrip(5, 2, 0, metrics, 0);
        compare(preLayout.slots.length, 5);
        compare(preLayout.slots[2].tier, "active");
        compare(preLayout.showOverflow, false);

        const fitSix = MediaSources.layoutSourceStrip(6, 1, 350, metrics, 0);
        compare(fitSix.showOverflow, false);
        compare(fitSix.hiddenCount, 0);
        compare(fitSix.slots[0].targetWidth, 32);

        const overflowEight = MediaSources.layoutSourceStrip(8, 7, 350, metrics, 0);
        verify(overflowEight.totalMaxWidth <= 350);
        compare(overflowEight.showOverflow, true);
        compare(overflowEight.overflowWidth, 36);
        compare(overflowEight.hiddenCount, 2);
        compare(overflowEight.slots[7].tier, "active");

        const tightMaterial = MediaSources.layoutSourceStrip(5, 2, 230, {
            gap: 2,
            fullWidth: 32,
            overflowWidth: 36,
            minActiveWidth: 112,
            comfortActiveWidth: 140,
            maxActiveWidth: 112
        }, 0);
        compare(tightMaterial.showOverflow, true);
        compare(tightMaterial.start, 2);
        compare(tightMaterial.end, 2);
        compare(tightMaterial.hiddenCount, 4);
    }
}
