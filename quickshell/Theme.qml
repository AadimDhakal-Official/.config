pragma Singleton
import QtQuick
import Quickshell

// One place for every colour and font. Palette taken from the Arch badge wallpaper:
// pure black, a single printed red, warm paper-white and warm greys.
Singleton {
    // red: sampled from the wallpaper. Used sparingly, only for "this is on / this is where you are".
    readonly property color red: "#d2191e"
    readonly property color redDim: "#7d1215"
    readonly property color redWash: "#2a1315"
    readonly property color amber: "#e0a63a"      // warnings only (low battery, urgent workspace)

    readonly property color black: "#0b0909"
    readonly property color surface: "#141111"
    readonly property color raised: "#1d1919"
    readonly property color hover: "#272121"
    readonly property color line: "#2b2525"

    readonly property color paper: "#ebe5dc"
    readonly property color grey: "#9a918b"
    readonly property color dim: "#6a625e"
    readonly property color textOnRed: "#fff4ee"

    // Optional nicer fonts: sudo pacman -S ttf-oswald inter-font ttf-jetbrains-mono
    // If they are missing Qt quietly falls back to the system fonts.
    readonly property string head: "Oswald"
    readonly property string ui: "Inter"
    readonly property string mono: "JetBrains Mono"
}
