pragma Singleton

import QtQml
import qs.Services

// The media players as the shell's MprisController knows them.
QtObject {
    readonly property var players: MprisController.players
}
