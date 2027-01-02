.pragma library

// Native notched modes in physical px, notch centered; reported only with show_notch=1.
// Fallback for kernels that report no cutout; values are the panels' apple,panel-cutout.
const panels = [
    {
        width: 3024,
        height: 1964,
        notchWidth: 368,
        notchHeight: 63,
        notchRows: 74,
        bottomRadius: 20,
        joinRadius: 10
    },
    {
        width: 3456,
        height: 2234,
        notchWidth: 368,
        notchHeight: 63,
        notchRows: 74,
        bottomRadius: 20,
        joinRadius: 10
    },
    {
        width: 2560,
        height: 1664,
        notchWidth: 310,
        notchHeight: 58,
        notchRows: 64,
        bottomRadius: 20,
        joinRadius: 9
    },
    {
        width: 2880,
        height: 1864,
        notchWidth: 308,
        notchHeight: 55,
        notchRows: 64,
        bottomRadius: 17,
        joinRadius: 9
    }
];

// Fractional scales round the logical size.
const tolerance = 2;

function isApple(compatible) {
    return Array.isArray(compatible) && compatible.some(entry => typeof entry === "string" && entry.startsWith("apple,"));
}

function matches(panelWidth, panelHeight, width, height) {
    return Math.abs(panelWidth - width) <= tolerance && Math.abs(panelHeight - height) <= tolerance;
}

// `panel` is the kernel's cutout for this output (DMSService.panelCutouts), in native pixels.
function cutout(compatible, logicalWidth, logicalHeight, scale, panel) {
    if (!(logicalWidth > 0) || !(logicalHeight > 0) || !(scale > 0))
        return null;
    const width = logicalWidth * scale;
    const height = logicalHeight * scale;
    if (panel?.width > 0) {
        // A cropped mode hides the notch rows, so the panel size stops matching.
        if (!matches(panel.panelWidth, panel.panelHeight, width, height))
            return null;
        return {
            start: panel.x / scale,
            end: (panel.x + panel.width) / scale,
            height: (panel.y + panel.height) / scale,
            bandHeight: (panel.notchRows > 0 ? panel.notchRows : (panel.y + panel.height)) / scale,
            bottomRadius: panel.bottomRadius / scale,
            joinRadius: panel.joinRadius / scale
        };
    }
    if (!isApple(compatible))
        return null;
    const entry = panels.find(candidate => matches(candidate.width, candidate.height, width, height));
    if (!entry)
        return null;
    const half = entry.notchWidth / scale / 2;
    return {
        start: logicalWidth / 2 - half,
        end: logicalWidth / 2 + half,
        height: entry.notchHeight / scale,
        bandHeight: (entry.notchRows > 0 ? entry.notchRows : entry.notchHeight) / scale,
        bottomRadius: entry.bottomRadius / scale,
        joinRadius: entry.joinRadius / scale
    };
}
