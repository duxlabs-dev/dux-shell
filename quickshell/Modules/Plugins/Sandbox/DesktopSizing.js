.pragma library

// Desktop widget instances the shell placed before their plugin's worker said what size the
// widget wants to be. The shell builds a widget's surface more than once while it starts, so
// this is kept apart from any one of them.
const waiting = {};
