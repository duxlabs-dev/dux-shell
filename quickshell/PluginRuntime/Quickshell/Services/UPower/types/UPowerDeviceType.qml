pragma Singleton

import QtQml

QtObject {
    enum Enum {
        Unknown,
        LinePower,
        Battery,
        Ups,
        Monitor,
        Mouse,
        Keyboard,
        Pda,
        Phone,
        MediaPlayer,
        Tablet,
        Computer,
        GamingInput,
        Pen,
        Touchpad,
        Modem,
        Network,
        Headset,
        Speakers,
        Headphones,
        Video,
        OtherAudio,
        RemoteControl,
        Printer,
        Scanner,
        Camera,
        Wearable,
        Toy,
        BluetoothGeneric
    }

    readonly property var _names: ["Unknown", "Line Power", "Battery", "Ups", "Monitor", "Mouse", "Keyboard", "Pda", "Phone", "Media Player", "Tablet", "Computer", "Gaming Input", "Pen", "Touchpad", "Modem", "Network", "Headset", "Speakers", "Headphones", "Video", "Other Audio", "Remote Control", "Printer", "Scanner", "Camera", "Wearable", "Toy", "Bluetooth Generic"]

    function toString(value) {
        return _names[value] ?? "Unknown";
    }
}
