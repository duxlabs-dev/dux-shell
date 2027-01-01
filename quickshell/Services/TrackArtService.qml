pragma Singleton
pragma ComponentBehavior: Bound

import Quickshell
import QtQuick
import Quickshell.Services.Mpris
import qs.Common

Singleton {
    id: root

    property string _lastArtUrl: ""
    property var artwork: ({
            url: "",
            key: "",
            source: "",
            colors: []
        })
    readonly property string resolvedArtUrl: artwork.url
    readonly property int resolvedArtSide: _largestArt.url === resolvedArtUrl ? _largestArt.side : 0
    property var _candidateArt: null
    property var _quantizedArt: ({
            url: "",
            colors: []
        })
    property var _largestArt: ({
            key: "",
            url: "",
            side: 0
        })
    property alias _bgArtSource: root.resolvedArtUrl
    property bool loading: false
    property var _resolvedCache: ({})
    property var _resolvedCacheOrder: []
    readonly property int _resolvedCacheLimit: 16
    // sha1s of browser logos published as art before the real cover: Chrome, Brave, Brave Origin
    readonly property var _artHashDenylist: ["764a730860c5b8a7bbee690ee5a443672ae37dc8", "e41a2265fb57a79a93f93c971d18ca6de076cd75", "1a0e138f1c6817d0b68f43d4ff3f8ba64b2ce001"]

    function _cacheKey(srcUrl, artKey) {
        if (!srcUrl)
            return "";
        return (artKey || "") + "\n" + srcUrl;
    }

    function _lookupResolvedCache(srcUrl, artKey) {
        const ck = _cacheKey(srcUrl, artKey);
        return ck !== "" ? (_resolvedCache[ck] ?? null) : null;
    }

    function _recordResolvedCache(srcUrl, artKey, resolvedUrl, colors, side) {
        const ck = _cacheKey(srcUrl, artKey);
        if (ck === "" || !resolvedUrl)
            return;
        const next = Object.assign({}, _resolvedCache);
        next[ck] = {
            url: resolvedUrl,
            colors: Array.isArray(colors) ? colors.slice() : [],
            side: side > 0 ? side : 0
        };
        const order = _resolvedCacheOrder.filter(k => k !== ck);
        order.push(ck);
        while (order.length > _resolvedCacheLimit) {
            const evicted = order.shift();
            delete next[evicted];
        }
        _resolvedCache = next;
        _resolvedCacheOrder = order;
    }

    function _evictResolvedCache(srcUrl, artKey) {
        const ck = _cacheKey(srcUrl, artKey);
        if (ck === "" || !_resolvedCache[ck])
            return;
        const next = Object.assign({}, _resolvedCache);
        delete next[ck];
        _resolvedCache = next;
        _resolvedCacheOrder = _resolvedCacheOrder.filter(k => k !== ck);
    }

    function _cacheFilePath(url) {
        if (!url)
            return "";
        const cacheDir = Paths.strip(Paths.imagecache).replace(/\/+$/, "");
        if (cacheDir === "")
            return "";
        const prefix = "file://" + cacheDir + "/";
        if (!url.startsWith(prefix))
            return "";
        const name = url.substring(prefix.length);
        if (!/^(remote_[0-9a-f]{8}|art_[0-9a-f]{40})$/.test(name))
            return "";
        return cacheDir + "/" + name;
    }

    function djb2Hash(str) {
        if (!str)
            return "";
        let hash = 5381;
        for (let i = 0; i < str.length; i++) {
            hash = ((hash << 5) + hash) + str.charCodeAt(i);
            hash = hash & 0x7FFFFFFF;
        }
        return hash.toString(16).padStart(8, '0');
    }

    function _directArtworkUrl(player) {
        if (!player)
            return "";

        let artUrl = player.trackArtUrl || "";
        if (artUrl !== "") {
            return artUrl;
        }

        if (player.metadata && player.metadata["mpris:artUrl"]) {
            artUrl = player.metadata["mpris:artUrl"].toString();
            if (artUrl !== "")
                return artUrl;
        }

        // YouTube publishes no artUrl; derive the thumbnail from the video id.
        if (player.metadata && player.metadata["xesam:url"]) {
            const url = player.metadata["xesam:url"].toString();
            if (url.includes("youtube.com") || url.includes("youtu.be")) {
                const regExp = /^.*(youtu.be\/|v\/|u\/\w\/|embed\/|watch\?v=|\&v=)([^#\&\?]*).*/;
                const match = url.match(regExp);
                if (match && match[2].length === 11) {
                    return "https://img.youtube.com/vi/" + match[2] + "/hqdefault.jpg";
                }
            }
        }

        return "";
    }

    function getArtworkUrl(player) {
        const directUrl = _directArtworkUrl(player);
        if (directUrl !== "")
            return directUrl;

        const equivalent = MprisController.equivalentPlayers(player).find(candidate => {
            return candidate !== player && _directArtworkUrl(candidate) !== "";
        });
        return _directArtworkUrl(equivalent);
    }

    function _publish(candidate, colors) {
        if (candidate.url !== "" && (candidate.key !== _trackKey() || candidate.source !== getArtworkUrl(activePlayer)
                || (candidate.key === _rejectedArtKey && candidate.source === _rejectedArtUrl)
                || (candidate.key === _failedArtKey && candidate.source === _failedArtUrl)))
            return;
        _clearDebounce.stop();
        _clearDebounceKey = "";
        if (candidate.url !== "" && candidate.source !== "" && !candidate.url.startsWith("http://") && !candidate.url.startsWith("https://")) {
            const side = (_largestArt.key === candidate.key && _largestArt.url === candidate.url) ? _largestArt.side : 0;
            _recordResolvedCache(candidate.source, candidate.key, candidate.url, colors, side);
        }
        artwork = {
            url: candidate.url,
            key: candidate.key,
            source: candidate.source,
            colors: colors
        };
        if (candidate.url !== "" || _lastArtUrl === "") {
            _candidateArt = null;
            loading = false;
        }
    }

    function _commit(url, artKey, srcUrl) {
        const candidate = {
            url: url,
            key: artKey,
            source: srcUrl,
            serial: _requestSerial
        };
        if (url === "" || url === resolvedArtUrl) {
            _publish(candidate, url === "" ? [] : artwork.colors);
            return;
        }
        if (url === _quantizedArt.url) {
            _publish(candidate, _quantizedArt.colors);
            return;
        }
        _candidateArt = candidate;
        _quantize(url);
    }

    property bool _quantizing: false
    property string _queuedArtUrl: ""

    function _dropQuantizeUrl(url) {
        if (!url)
            return;
        if (_queuedArtUrl === url)
            _queuedArtUrl = "";
        if (quantizer.source.toString() === url)
            quantizer.source = "";
    }

    // Replacing a live source makes ColorQuantizer wait for the whole global thread pool on the gui thread.
    function _quantize(url) {
        const previous = quantizer.source.toString();
        if (_quantizing) {
            _queuedArtUrl = url !== previous ? url : "";
            return;
        }
        _queuedArtUrl = "";
        if (url === previous) {
            const candidate = _candidateArt;
            if (candidate && candidate.serial === _requestSerial && candidate.url === url)
                _publish(candidate, Array.from(quantizer.colors));
            return;
        }
        quantizer.source = url;
        _quantizing = quantizer.source.toString() !== previous;
    }

    function _startQueued() {
        if (_queuedArtUrl !== "" && !_quantizing)
            _quantize(_queuedArtUrl);
    }

    function _onQuantizerColorsChanged() {
        const finishedUrl = quantizer.source.toString();
        _quantizing = false;
        if (finishedUrl !== "") {
            _quantizedArt = {
                url: finishedUrl,
                colors: Array.from(quantizer.colors)
            };
            const candidate = _candidateArt;
            if (candidate && candidate.serial === _requestSerial && candidate.url === finishedUrl)
                _publish(candidate, _quantizedArt.colors);
        }
        // colorsChanged fires twice per run; start the queued source after both have seen this one.
        if (_queuedArtUrl !== "")
            Qt.callLater(_startQueued);
    }

    ColorQuantizer {
        id: quantizer
        depth: 4
        rescaleSize: 64
        onColorsChanged: root._onQuantizerColorsChanged()
    }

    // Chrome can attach the previous track's late, smaller cover to the new track.
    function _noteLargestArt(artKey, art, current) {
        if (artKey !== _pendingArtKey)
            return;
        const known = _largestArt.key === artKey;
        if (known && (current ? art.side > 0 && art.side < _largestArt.side : art.side <= _largestArt.side))
            return;
        _largestArt = {
            key: artKey,
            url: art.url,
            side: art.side
        };
    }

    property bool _pruned: false

    // Only call once a load has refreshed its cover's mtime, or the prune can delete it before it shows.
    function _pruneOnce() {
        if (_pruned)
            return;
        _pruned = true;
        Proc.runCommand(null, ["find", Paths.strip(Paths.imagecache), "-maxdepth", "1", "-type", "f", "(", "-name", "art_*", "-o", "-name", "remote_*", ")", "-mtime", "+30", "-delete"], () => {}, 50, 10000);
    }

    function loadArtwork(url, artKey, requestSerial) {
        if (url === "") {
            // Keep stale art; only blank once the empty url debounce settles.
            _lastArtUrl = "";
            loading = false;
            if (resolvedArtUrl !== "" && !_clearDebounce.running) {
                _clearDebounce.interval = _emptyArtClearMs;
                _clearDebounce.start();
            }
            return;
        }
        // Same url must re-issue under a new serial; the bump cancelled the in-flight load.
        if (url === _lastArtUrl && requestSerial === _lastIssuedSerial)
            return;
        if (!(_clearDebounce.running && _clearDebounceKey !== "" && _clearDebounceKey === artKey))
            _clearDebounce.stop();
        _lastArtUrl = url;
        _lastIssuedSerial = requestSerial;

        if (url.startsWith("http://") || url.startsWith("https://")) {
            loading = true;
            const targetUrl = url;
            const hash = djb2Hash(url);
            const cacheDir = Paths.strip(Paths.imagecache);
            const filePath = cacheDir + "/remote_" + hash;
            const localFileUrl = "file://" + filePath;

            // A failed touch exits nonzero but is still a hit, so read the output instead.
            Proc.runCommand(null, ["sh", "-c", '[ -f "$1" ] && echo hit && exec touch -c "$1"', "sh", filePath], (output, exitCode) => {
                const hit = output.trim() === "hit";
                if (!hit || exitCode === 0)
                    _pruneOnce();
                if (_lastArtUrl !== targetUrl || _requestSerial !== requestSerial)
                    return;

                if (hit) {
                    _commit(localFileUrl, artKey, targetUrl);
                } else {
                    const dlCmd = "\"$0\" dl -o \"$1\" \"$2\" >/dev/null && mv \"$1\" \"$3\" || { rm -f \"$1\"; exit 1; }";

                    // YouTube: try the 16:9 maxres thumbnail before falling back.
                    if (targetUrl.includes("img.youtube.com/vi/")) {
                        const videoId = targetUrl.split("/vi/")[1].split("/")[0];
                        const maxresUrl = "https://img.youtube.com/vi/" + videoId + "/maxresdefault.jpg";
                        const mqUrl = "https://img.youtube.com/vi/" + videoId + "/mqdefault.jpg";
                        const tmpPath = filePath + "." + requestSerial + ".tmp";

                        Proc.runCommand(null, ["sh", "-c", dlCmd, Proc.dmsBin, tmpPath, maxresUrl, filePath], (maxOutput, maxExitCode) => {
                            if (_lastArtUrl !== targetUrl || _requestSerial !== requestSerial)
                                return;

                            if (maxExitCode === 0) {
                                _commit(localFileUrl, artKey, targetUrl);
                            } else {
                                Proc.runCommand(null, ["sh", "-c", dlCmd, Proc.dmsBin, tmpPath, mqUrl, filePath], (mqOutput, mqExitCode) => {
                                    if (_lastArtUrl !== targetUrl || _requestSerial !== requestSerial)
                                        return;

                                    _commit(mqExitCode === 0 ? localFileUrl : targetUrl, artKey, targetUrl);
                                }, 50, 15000);
                            }
                        }, 50, 15000);
                    } else {
                        const tmpPath = filePath + "." + requestSerial + ".tmp";
                        Proc.runCommand(null, ["sh", "-c", dlCmd, Proc.dmsBin, tmpPath, targetUrl, filePath], (dlOutput, dlExitCode) => {
                            if (_lastArtUrl !== targetUrl || _requestSerial !== requestSerial)
                                return;

                            _commit(dlExitCode === 0 ? localFileUrl : targetUrl, artKey, targetUrl);
                        }, 50, 15000);
                    }
                }
            }, 50, 5000);
            return;
        }

        loading = true;
        const localUrl = url;
        const filePath = url.startsWith("file://") ? url.substring(7) : url;
        const cacheDir = Paths.strip(Paths.imagecache);
        // Cover lands after metadata, so poll; commit a content-addressed copy so identical bytes keep an identical url
        const script = "f=\"$1\"; d=\"$2\"; i=0; while [ ! -f \"$f\" ] && [ \"$i\" -lt 20 ]; do sleep 0.15; i=$((i + 1)); done; mkdir -p \"$d\" && cp \"$f\" \"$d/in.$$\" || exit 1; s=$(sha1sum \"$d/in.$$\" | cut -c1-40); mv -f \"$d/in.$$\" \"$d/art_$s\" || { rm -f \"$d/in.$$\"; [ -f \"$d/art_$s\" ] || exit 1; }; set -- $(od -An -tu1 -j12 -N12 \"$d/art_$s\"); p=0; if [ \"$1 $2 $3 $4\" = \"73 72 68 82\" ]; then w=$(( $5 << 24 | $6 << 16 | $7 << 8 | $8 )); h=$(( $9 << 24 | ${10} << 16 | ${11} << 8 | ${12} )); p=$(( w > h ? w : h )); fi; echo \"$s $p\"";
        Proc.runCommand(null, ["sh", "-c", script, "sh", filePath, cacheDir], (output, exitCode) => _artProbed(localUrl, artKey, requestSerial, output, exitCode), 0, 5000);
    }

    function _artProbed(localUrl, artKey, requestSerial, output, exitCode) {
        _pruneOnce();
        const [sha, sideText] = (output || "").trim().split(" ");
        const art = {
            url: "file://" + Paths.strip(Paths.imagecache) + "/art_" + sha,
            side: Number(sideText) || 0
        };
        const current = _lastArtUrl === localUrl && _requestSerial === requestSerial;
        const usable = exitCode === 0 && _artHashDenylist.indexOf(sha) === -1;
        if (!current) {
            const activeSrc = getArtworkUrl(activePlayer);
            const blocked = activeSrc === "" || (artKey === _rejectedArtKey && activeSrc === _rejectedArtUrl) || (artKey === _failedArtKey && activeSrc === _failedArtUrl);
            if (!usable || blocked || artKey !== _pendingArtKey || artKey !== _trackKey())
                return;
            _noteLargestArt(artKey, art, false);
            // probes finish in any order, so the larger cover can land after the late one was picked
            if (art.url === _largestArt.url) {
                _commit(art.url, artKey, activeSrc);
                if (_candidateArt !== null)
                    loading = true;
            }
            return;
        }
        if (usable)
            _noteLargestArt(artKey, art, true);
        if (exitCode !== 0) {
            _failedArtKey = artKey;
            _failedArtUrl = localUrl;
            _evictResolvedCache(localUrl, artKey);
            _lastArtUrl = "";
            _commit("", "", "");
            return;
        }
        if (!usable) {
            _rejectedArtKey = artKey;
            _rejectedArtUrl = localUrl;
            _evictResolvedCache(localUrl, artKey);
            const playerId = activePlayer ? (activePlayer.dbusName || activePlayer.identity || "") : "";
            const switchedPlayer = resolvedArtUrl !== "" && playerId !== "" && !_keyMatchesPlayer(_committedArtKey, activePlayer);
            _lastArtUrl = "";
            _candidateArt = null;
            loading = false;
            if (switchedPlayer) {
                _clearDebounce.stop();
                _clearDebounceKey = "";
                _commit("", "", "");
                return;
            }
            _clearDebounceKey = "";
            _clearDebounce.interval = _placeholderArtClearMs;
            _clearDebounce.restart();
            return;
        }
        _commit(_largestArt.url, artKey, localUrl);
    }

    function _retryAfterArtError(srcUrl, key, requestSerial, exitCode) {
        if (_pendingErrorRmSerial === requestSerial)
            _pendingErrorRmSerial = -1;
        if (_lastArtUrl !== srcUrl || _requestSerial !== requestSerial)
            return;
        if (exitCode !== 0) {
            _failedArtKey = key;
            _failedArtUrl = srcUrl;
            _lastArtUrl = "";
            loading = false;
            _commit("", "", "");
            return;
        }
        _pendingArtKey = key;
        _pendingSrcUrl = srcUrl;
        loadArtwork(srcUrl, key, requestSerial);
    }

    function reportArtError(failedUrl) {
        if (!failedUrl)
            return;
        let evicted = false;
        const next = Object.assign({}, _resolvedCache);
        for (const ck of Object.keys(next)) {
            if (next[ck]?.url === failedUrl) {
                delete next[ck];
                evicted = true;
            }
        }
        if (evicted) {
            _resolvedCache = next;
            _resolvedCacheOrder = _resolvedCacheOrder.filter(k => Object.prototype.hasOwnProperty.call(next, k));
        }
        if (_quantizedArt.url === failedUrl)
            _quantizedArt = {
                url: "",
                colors: []
            };
        if (_largestArt.url === failedUrl)
            _largestArt = {
                key: "",
                url: "",
                side: 0
            };
        if (_candidateArt && _candidateArt.url === failedUrl)
            _candidateArt = null;
        _dropQuantizeUrl(failedUrl);
        const cachedPath = _cacheFilePath(failedUrl);
        if (resolvedArtUrl !== failedUrl)
            return;
        const srcUrl = getArtworkUrl(activePlayer);
        const key = _trackKey();
        if (loading && _lastArtUrl !== "" && _lastArtUrl !== failedUrl && _pendingArtKey === key && _pendingSrcUrl === srcUrl)
            return;
        if ((loading || _quantizing) && _candidateArt && _candidateArt.key === key && _candidateArt.url !== "" && _candidateArt.url !== failedUrl && _candidateArt.serial === _requestSerial)
            return;
        const canRetry = (evicted || cachedPath !== "") && srcUrl !== "" && srcUrl !== failedUrl;
        const alreadyRetried = _errorRetryUrl === failedUrl && _errorRetryKey === key;
        _clearDebounce.stop();
        _clearDebounceKey = "";
        _candidateArt = null;
        _pendingErrorRmSerial = -1;
        reusedSourceDelay.stop();
        if (!canRetry || alreadyRetried) {
            if (alreadyRetried && cachedPath !== "")
                Proc.runCommand(null, ["rm", "-f", cachedPath], () => {}, 0, 5000);
            _failedArtKey = key;
            _failedArtUrl = srcUrl;
            _lastArtUrl = "";
            loading = false;
            _commit("", "", "");
            return;
        }
        _errorRetryUrl = failedUrl;
        _errorRetryKey = key;
        _requestSerial++;
        const serial = _requestSerial;
        _pendingArtKey = key;
        _pendingSrcUrl = srcUrl;
        loading = true;
        artwork = {
            url: "",
            key: "",
            source: "",
            colors: []
        };
        if (cachedPath !== "") {
            _lastArtUrl = srcUrl;
            _lastIssuedSerial = -1;
            _pendingErrorRmSerial = serial;
            Proc.runCommand(null, ["rm", "-f", cachedPath], (output, exitCode) => _retryAfterArtError(srcUrl, key, serial, exitCode), 0, 5000);
            return;
        }
        _lastArtUrl = "";
        loadArtwork(srcUrl, key, serial);
    }

    readonly property int _emptyArtClearMs: 800
    readonly property int _playerSwitchClearMs: Timing.settle
    readonly property int _placeholderArtClearMs: 4000
    property string _clearDebounceKey: ""
    property string _errorRetryUrl: ""
    property string _errorRetryKey: ""
    property string _failedArtKey: ""
    property string _failedArtUrl: ""
    property string _rejectedArtKey: ""
    property string _rejectedArtUrl: ""

    function _onClearDebounceTriggered() {
        const pendingKey = _clearDebounceKey;
        _clearDebounceKey = "";
        if (_lastArtUrl === "" || (pendingKey !== "" && _committedArtKey !== pendingKey))
            _commit("", "", "");
    }

    Timer {
        id: _clearDebounce
        interval: root._emptyArtClearMs
        onTriggered: root._onClearDebounceTriggered()
    }

    property MprisPlayer activePlayer: MprisController.activePlayer

    readonly property string _committedArtKey: artwork.key
    property string _pendingArtKey: ""
    readonly property string _committedSrcUrl: artwork.source
    property string _pendingSrcUrl: ""
    property int _requestSerial: 0
    property int _lastIssuedSerial: -1
    property int _pendingErrorRmSerial: -1

    onActivePlayerChanged: {
        artUpdate.stop();
        _loadCurrentArtwork();
    }

    Connections {
        target: MprisController
        function onAvailablePlayersChanged() {
            root._updateArtUrl();
        }
    }

    Connections {
        target: root.activePlayer
        function onIsPlayingChanged() {
            root._updateArtUrl();
        }
        function onTrackTitleChanged() {
            root._updateArtUrl();
        }
        function onTrackArtistChanged() {
            root._updateArtUrl();
        }
        function onTrackAlbumChanged() {
            root._updateArtUrl();
        }
        function onTrackArtUrlChanged() {
            root._updateArtUrl();
        }
        function onMetadataChanged() {
            root._updateArtUrl();
        }
    }

    function _trackKey(player) {
        const p = player ?? activePlayer;
        if (!p)
            return "";
        // dbusName is constant per player; uniqueId is per-track and would churn the key.
        const playerId = p.dbusName || p.identity || "";
        const tid = p.metadata && p.metadata["mpris:trackid"] ? p.metadata["mpris:trackid"].toString() : "";
        return playerId + " " + tid + " " + (p.trackTitle || "") + " " + (p.trackArtist || "");
    }

    function _keyMatchesPlayer(key, player) {
        const playerId = player ? (player.dbusName || player.identity || "") : "";
        return key !== "" && playerId !== "" && key.startsWith(playerId + " ");
    }

    function artMatchesPlayer(player) {
        return resolvedArtUrl !== "" && _keyMatchesPlayer(_committedArtKey, player);
    }

    function pendingMatchesPlayer(player) {
        return _keyMatchesPlayer(_pendingArtKey, player);
    }

    function artReadyFor(player) {
        const url = getArtworkUrl(player);
        return url !== "" && url === _committedSrcUrl && _trackKey(player) === _committedArtKey && !loading && resolvedArtUrl !== "";
    }

    Timer {
        id: artUpdate
        interval: 0
        onTriggered: root._loadCurrentArtwork()
    }

    Timer {
        id: reusedSourceDelay
        interval: Timing.settle
        onTriggered: root.loadArtwork(root._pendingSrcUrl, root._pendingArtKey, root._requestSerial)
    }

    function _updateArtUrl() {
        artUpdate.restart();
    }

    function _loadCurrentArtwork() {
        const playerId = activePlayer ? (activePlayer.dbusName || activePlayer.identity || "") : "";
        const key = _trackKey();
        const url = getArtworkUrl(activePlayer);
        const switchedPlayer = _committedArtKey !== "" && playerId !== "" && !_keyMatchesPlayer(_committedArtKey, activePlayer);
        if (key !== _pendingArtKey || url !== _pendingSrcUrl) {
            if (key !== _pendingArtKey) {
                _errorRetryUrl = "";
                _errorRetryKey = "";
            }
            if (key !== _failedArtKey || url !== _failedArtUrl) {
                _failedArtKey = "";
                _failedArtUrl = "";
            }
            if (key !== _rejectedArtKey || url !== _rejectedArtUrl) {
                _rejectedArtKey = "";
                _rejectedArtUrl = "";
            }
            _requestSerial++;
            _pendingErrorRmSerial = -1;
            _candidateArt = null;
            reusedSourceDelay.stop();
        }
        _pendingArtKey = key;
        _pendingSrcUrl = url;
        if (_pendingErrorRmSerial === _requestSerial)
            return;
        if (url === "") {
            _lastArtUrl = "";
            if (switchedPlayer) {
                _clearDebounce.stop();
                _clearDebounceKey = "";
                loading = false;
                _commit("", "", "");
                return;
            }
            loadArtwork("", key, _requestSerial);
            return;
        }
        const keepSwitchDebounce = switchedPlayer && _clearDebounce.running && _clearDebounceKey !== "";
        const keepRejectedDebounce = key !== "" && key === _rejectedArtKey && url === _rejectedArtUrl;
        if (keepSwitchDebounce) {
            _clearDebounceKey = key;
        } else if (!keepRejectedDebounce) {
            _clearDebounce.stop();
            _clearDebounceKey = "";
        }
        if (key !== "" && ((key === _committedArtKey && url === _committedSrcUrl) || (key === _failedArtKey && url === _failedArtUrl))) {
            _clearDebounce.stop();
            _clearDebounceKey = "";
            loading = false;
            return;
        }
        if (keepRejectedDebounce) {
            loading = false;
            return;
        }
        const isHttp = url.startsWith("http://") || url.startsWith("https://");
        if (switchedPlayer && isHttp && url === _committedSrcUrl) {
            _clearDebounce.stop();
            _clearDebounceKey = "";
            _lastArtUrl = url;
            loading = false;
            _commit(resolvedArtUrl, key, url);
            return;
        }
        if (!switchedPlayer && key !== "" && url === _committedSrcUrl && key !== _committedArtKey) {
            loading = true;
            if (!reusedSourceDelay.running)
                reusedSourceDelay.start();
            return;
        }
        const cached = _lookupResolvedCache(url, key);
        if (cached) {
            _clearDebounce.stop();
            _clearDebounceKey = "";
            _lastArtUrl = url;
            _lastIssuedSerial = _requestSerial;
            const cachedSide = cached.side || 0;
            const keepLarger = _largestArt.key === key && _largestArt.url !== "" && _largestArt.url !== cached.url && _largestArt.side > cachedSide;
            if (keepLarger) {
                _commit(_largestArt.url, key, url);
                if (_candidateArt !== null)
                    loading = true;
                return;
            }
            _largestArt = {
                key: key,
                url: cached.url,
                side: cachedSide
            };
            loading = false;
            _publish({
                url: cached.url,
                key: key,
                source: url,
                serial: _requestSerial
            }, cached.colors);
            return;
        }
        loadArtwork(url, key, _requestSerial);
        if (switchedPlayer && resolvedArtUrl !== "") {
            _clearDebounceKey = key;
            if (!keepSwitchDebounce) {
                _clearDebounce.interval = _playerSwitchClearMs;
                _clearDebounce.restart();
            }
        }
    }
}
