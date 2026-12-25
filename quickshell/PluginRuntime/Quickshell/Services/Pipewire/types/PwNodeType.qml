pragma Singleton

import QtQml

QtObject {
    enum Flag {
        Untracked = 0,
        Audio = 1,
        Video = 2,
        Stream = 4,
        Source = 8,
        Sink = 16,
        AudioSource = 9,
        VideoSource = 10,
        AudioInStream = 13,
        AudioSink = 17,
        VideoSink = 18,
        AudioOutStream = 21,
        AudioDuplex = 25
    }
}
