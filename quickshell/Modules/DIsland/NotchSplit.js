.pragma library

// Where a compact row opens around a camera notch: between cells, or inside a splittable one (the clock).
// cells: [{ index, width, lead?, trail? }]; `lean` px moves the pill centre right of the notch.
function plan(cells, spacing, lean = 0) {
    const total = cells.reduce((sum, cell) => sum + cell.width, 0) + spacing * Math.max(0, cells.length - 1);
    let best = null;
    let bestImbalance = Infinity;
    const consider = (index, inside, left, right) => {
        const imbalance = Math.abs(left - right + 2 * lean);
        if (imbalance >= bestImbalance)
            return;
        bestImbalance = imbalance;
        best = {
            index,
            inside
        };
    };
    let before = 0;
    for (let i = 0; i < cells.length; i++) {
        const cell = cells[i];
        if (i > 0)
            consider(cell.index, false, before - spacing, total - before);
        if (cell.lead >= 0 && cell.trail >= 0)
            consider(cell.index, true, before + cell.lead, total - before - cell.width + cell.trail);
        before += cell.width + spacing;
    }
    return best;
}
