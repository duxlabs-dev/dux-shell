pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime
import qs.Services

// Cover art as a sandboxed plugin gets it: the address a player gives for its track.
Singleton {
    readonly property string resolvedArtUrl: getArtworkUrl(MprisController.activePlayer)

    function artReadyFor(player) {
        return getArtworkUrl(player) !== "" && player === MprisController.activePlayer;
    }

    function getArtworkUrl(player) {
        return player?.trackArtUrl ?? "";
    }
}
