// Track recently active normal windows (Alt+Tab order).
let mru = [];
let cycleIndex = 0;
let lastCycleTime = 0;
let lastSnapshot = [];

function isEligible(win) {
    if (!win)
        return false;
    if (win.deleted)
        return false;
    if (!win.normalWindow)
        return false;
    if (win.specialWindow || win.skipTaskbar || win.skipSwitcher)
        return false;
    return true;
}

function recordWindow(win) {
    if (!isEligible(win))
        return;
    mru = mru.filter(w => w !== win);
    mru.unshift(win);
    if (mru.length > 20)
        mru.length = 20;
}

function eligibleOnCurrent(active) {
    const desk = workspace.currentDesktop;
    const out = active.output;
    const result = [active];

    function maybeAdd(w) {
        if (!w || w === active || result.indexOf(w) !== -1)
            return;
        if (!isEligible(w) || w.output !== out)
            return;
        if (!w.onAllDesktops && w.desktops && w.desktops.length > 0 && w.desktops.indexOf(desk) === -1)
            return;
        result.push(w);
    }

    for (let i = 0; i < mru.length; i++)
        maybeAdd(mru[i]);

    const all = workspace.windowList();
    for (let i = all.length - 1; i >= 0; i--)
        maybeAdd(all[i]);

    return result;
}

function prepareWindow(win) {
    if (win.minimized)
        win.minimized = false;
    if (win.fullScreen)
        win.fullScreen = false;
    win.setMaximize(false, false);
}

function quickTilePair(leftWin, rightWin) {
    prepareWindow(rightWin);
    workspace.activeWindow = rightWin;
    workspace.slotWindowQuickTileRight();

    prepareWindow(leftWin);
    workspace.activeWindow = leftWin;
    workspace.slotWindowQuickTileLeft();
}

function buildPairs(wins) {
    // Ordered left|right pairs:
    // (0,1), (0,2), ..., (0,n-1), (1,0), (1,2), ..., etc.
    const pairs = [];
    for (let i = 0; i < wins.length; i++) {
        for (let j = 0; j < wins.length; j++) {
            if (i !== j)
                pairs.push([wins[i], wins[j]]);
        }
    }
    return pairs;
}

function sameList(a, b) {
    if (!a || !b || a.length !== b.length)
        return false;
    for (let i = 0; i < a.length; i++) {
        if (a[i] !== b[i])
            return false;
    }
    return true;
}

function splitActiveAndPrevious() {
    const active = workspace.activeWindow;
    if (!isEligible(active)) {
        console.warn("lapis-split-screen: no eligible active window");
        return;
    }

    const now = Date.now();
    let wins;
    if (now - lastCycleTime < 6000 && lastSnapshot.length >= 2 && lastSnapshot.every(w => isEligible(w))) {
        wins = lastSnapshot;
        const pairs = buildPairs(wins);
        cycleIndex = (cycleIndex + 1) % pairs.length;
    } else {
        wins = eligibleOnCurrent(active);
        if (wins.length < 2) {
            console.warn("lapis-split-screen: fewer than 2 eligible windows");
            return;
        }
        lastSnapshot = wins;
        cycleIndex = 0;
    }
    lastCycleTime = now;

    const pairs = buildPairs(wins);
    const pair = pairs[cycleIndex];
    console.warn("lapis-split-screen: pair " + (cycleIndex + 1) + "/" + pairs.length + " left=" + pair[0].caption + " right=" + pair[1].caption);
    quickTilePair(pair[0], pair[1]);
}

function switchToMoonlight() {
    const all = workspace.windowList();
    for (let i = 0; i < all.length; i++) {
        const w = all[i];
        if (!w || w.deleted)
            continue;
        const rc = (w.resourceClass || "").toLowerCase();
        const rn = (w.resourceName || "").toLowerCase();
        const cap = (w.caption || "").toLowerCase();
        if (rc.indexOf("moonlight") !== -1 || rn.indexOf("moonlight") !== -1 || cap.indexOf("moonlight") !== -1) {
            if (w.minimized)
                w.minimized = false;
            workspace.currentDesktop = (w.desktops && w.desktops.length > 0) ? w.desktops[0] : workspace.currentDesktop;
            workspace.activeWindow = w;
            console.warn("lapis-split-screen: focused Moonlight window");
            return;
        }
    }
    console.warn("lapis-split-screen: launching Moonlight via systemd user unit");
    callDBus(
        "org.freedesktop.systemd1",
        "/org/freedesktop/systemd1",
        "org.freedesktop.systemd1.Manager",
        "StartUnit",
        "lapis-moonlight.service",
        "replace"
    );
}

const initial = workspace.windowList();
for (let i = 0; i < initial.length; i++) {
    recordWindow(initial[i]);
}
if (workspace.activeWindow) {
    recordWindow(workspace.activeWindow);
}

workspace.windowActivated.connect(recordWindow);
workspace.windowRemoved.connect(win => {
    mru = mru.filter(w => w !== win);
});

registerShortcut(
    "Lapis Split Screen",
    "Tile active and previous window side by side",
    "",
    splitActiveAndPrevious
);

registerShortcut(
    "Lapis Switch Moonlight",
    "Focus running Moonlight window or search launcher",
    "",
    switchToMoonlight
);
console.warn("lapis-split-screen: loaded, tracked windows=" + mru.length);
