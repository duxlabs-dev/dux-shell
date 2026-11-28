import QtQuick
import QtTest
import "../../Modules/DBar/CenterLayout.js" as CenterLayout

TestCase {
    name: "CenterLayout"

    readonly property real spacing: 4
    readonly property real size: 30

    // A widget that has all but left lays out like the row without it.
    function test_fadingWidgetTakesItsSpacing_data() {
        return [
            {
                tag: "first",
                fading: 0,
                count: 3
            },
            {
                tag: "middle",
                fading: 1,
                count: 3
            },
            {
                tag: "last",
                fading: 2,
                count: 3
            },
            {
                tag: "split",
                fading: 3,
                count: 4,
                gap: {
                    start: 100,
                    end: 140
                }
            }
        ];
    }

    function test_fadingWidgetTakesItsSpacing(data) {
        const presence = 0.0001;
        const sizes = Array(data.count).fill(size);
        const presences = Array(data.count).fill(1);
        sizes[data.fading] = size * presence;
        presences[data.fading] = presence;
        const fading = CenterLayout.resolve(sizes, 300, spacing, "geometric", null, null, data.gap, presences);
        sizes[data.fading] = null;
        const gone = CenterLayout.resolve(sizes, 300, spacing, "geometric", null, null, data.gap);
        fuzzyCompare(fading.totalSize, gone.totalSize, 0.01);
    }

    function test_presentWidgetsKeepFullSpacing() {
        const layout = CenterLayout.resolve([size, size, size], 300, spacing, "geometric", null, null, null, [1, 1, 1]);
        compare(layout.totalSize, 3 * size + 2 * spacing);
    }
}
