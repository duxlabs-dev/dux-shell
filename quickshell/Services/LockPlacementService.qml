pragma Singleton

import QtQuick
import Quickshell
import qs.Common
import "../Common/WallpaperPosition.js" as WallpaperPosition

Singleton {
    id: root

    readonly property int sampleSize: 128
    property var decodedSamples: ({})
    property var layouts: ({})
    property var scrollSamplers: ({})
    property var bakedBackgrounds: ({})

    Component.onCompleted: Paths.mkdir(Paths.cache)

    // Only a wallpaper image is slow to bring up at lock time; the material backdrop draws faster than a baked file loads.
    function bakesBackground(screenName) {
        const source = SettingsData.lockScreenWallpaperPath !== "" ? SettingsData.lockScreenWallpaperPath : SessionData.getMonitorWallpaperImage(screenName);
        return !!source && !source.startsWith("#");
    }

    function bakedBackgroundPath(screenName) {
        return Paths.strip(Paths.cache) + "/lock-background-" + screenName.replace(/[^A-Za-z0-9._-]/g, "_") + ".bmp";
    }

    function bakedBackgroundFor(screenName, key) {
        return bakedBackgrounds[screenName] === key ? bakedBackgroundPath(screenName) : "";
    }

    function storeBakedBackground(screenName, key) {
        bakedBackgrounds = Object.assign({}, bakedBackgrounds, {
            [screenName]: key
        });
    }

    function setScrollSampler(screenName, present) {
        const next = Object.assign({}, scrollSamplers);
        if (present)
            next[screenName] = true;
        else
            delete next[screenName];
        scrollSamplers = next;
    }

    function usesScrollAtlas(screenName) {
        if (!scrollSamplers[screenName] || SettingsData.lockScreenWallpaperPath !== "")
            return false;
        const source = SessionData.getMonitorWallpaper(screenName);
        return !!source && !source.startsWith("#") && (SettingsData.lockScreenWallpaperFillMode || SessionData.getMonitorWallpaperFillMode(screenName)) === "Scrolling";
    }

    function neededFor(screen) {
        return SettingsData.lockScreenWidgetInstances.some(instance => instance.widgetType === "desktopClock" && instance.enabled !== false && instance.config?.autoPosition !== false && DesktopWidgetRegistry.showsOnScreen(instance.config?.displayPreferences, screen));
    }

    function backgroundKey(screenName, width, height) {
        const custom = SettingsData.lockScreenWallpaperPath !== "";
        const source = custom ? SettingsData.lockScreenWallpaperPath : SessionData.getMonitorWallpaperImage(screenName);
        const backdrop = !source || source.startsWith("#");
        const fill = SettingsData.lockScreenWallpaperFillMode || (custom ? "Fill" : SessionData.getMonitorWallpaperFillMode(screenName));
        let positionParam = null;
        if (fill === "Scrolling") {
            positionParam = SessionData.getMonitorScrollPosition(screenName);
        } else if (!custom && !backdrop && WallpaperPosition.supportsPosition(fill)) {
            const pos = SessionData.getWallpaperPosition(screenName, source);
            if (!WallpaperPosition.isDefault(pos.x, pos.y, pos.scale))
                positionParam = pos;
        }
        return JSON.stringify([1, source, width, height, fill, positionParam, backdrop ? SessionData.getMonitorMaterialWallpaper(screenName) : null, backdrop ? Theme.wallpaperPalette() : null, Theme.lockScreenBlur, Theme.lockScreenBlurMax, Theme.lockScreenScrimAlpha, Theme.screenOffColor.toString(), SettingsData.effectiveWallpaperBackgroundColor.toString()]);
    }

    function sampleFor(screenName, key) {
        const sample = CacheData.lockScreenPlacementSamples[screenName];
        if (!sample || sample.key !== key || typeof sample.key !== "string" || !Number.isInteger(sample.width) || !Number.isInteger(sample.height) || sample.width < 1 || sample.height < 1 || sample.width > 128 || sample.height > 128 || typeof sample.pixels !== "string" || sample.pixels.length !== sample.width * sample.height * 2)
            return null;
        return sample;
    }

    function hasSample(screenName, key) {
        return sampleFor(screenName, key) !== null;
    }

    function storeSample(screenName, key, luminances, width, height) {
        const pixels = luminances.map(value => Math.round(Math.max(0, Math.min(1, value)) * 255).toString(16).padStart(2, "0")).join("");
        delete decodedSamples[screenName];
        delete layouts[screenName];
        CacheData.set("lockScreenPlacementSamples", Object.assign({}, CacheData.lockScreenPlacementSamples, {
            [screenName]: {
                key,
                pixels,
                width,
                height
            }
        }));
    }

    function layoutFor(screenName, sample, key, calculate) {
        if (!sample)
            return layouts[screenName]?.positions ?? {};
        const cached = layouts[screenName];
        if (cached?.sampleKey === sample.key && cached.key === key)
            return cached.positions;
        let decoded = decodedSamples[screenName];
        if (decoded?.key !== sample.key) {
            const luminances = [];
            for (let i = 0; i < sample.pixels.length; i += 2) {
                const value = parseInt(sample.pixels.slice(i, i + 2), 16);
                if (!Number.isFinite(value))
                    return {};
                luminances.push(value / 255);
            }
            decoded = {
                key: sample.key,
                luminances
            };
            decodedSamples[screenName] = decoded;
        }
        const positions = calculate(decoded.luminances, sample.width, sample.height);
        layouts[screenName] = {
            sampleKey: sample.key,
            key,
            positions
        };
        return positions;
    }
}
