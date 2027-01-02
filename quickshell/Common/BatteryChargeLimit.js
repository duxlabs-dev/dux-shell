.pragma library

const rulePath = "/etc/udev/rules.d/99-dms-charge-limit.rules";
const marker = "# DMS charge limit ";
// NixOS generates the rules directory in the read-only Nix store.
const canManageRules = '[ ! -e /etc/NIXOS ] && [ -d /etc/udev/rules.d ] && command -v udevadm >/dev/null';
const batteries = `
for bat in /sys/class/power_supply/*; do
    [ "$(cat "$bat/type" 2>/dev/null)" = Battery ] || continue
    [ "$(cat "$bat/scope" 2>/dev/null)" = Device ] && continue
    for file in charge_control_end_threshold charge_stop_threshold charge_control_limit_max; do
        [ -f "$bat/$file" ] || continue
`;

function probeCommand() {
    return ["sh", "-c", `
if ${canManageRules}; then
    saved=$(sed -n '1s/^${marker}//p' "$1" 2>/dev/null)
    echo "\${saved:-0}"
else
    echo unmanaged
fi
${batteries}
        if [ "$file" != charge_control_end_threshold ]; then
            printf 'legacy:'
        fi
        cat "$bat/$file" || echo unknown
        break
    done
done`, "dms", rulePath];
}

function parseProbe(output, requested = 0) {
    const rows = output.trim().split("\n");
    const rule = rows.shift();
    const values = rows.map(row => row.replace(/^legacy:/, "").trim()).filter(value => value !== "").map(Number).filter(Number.isFinite);
    let applyResult = "";
    if (requested > 0) {
        if (values.some(value => value !== requested))
            applyResult = "adjusted";
        else if (!values.length || values.length !== rows.length)
            applyResult = "unknown";
        else
            applyResult = "exact";
    }
    return {
        applyResult,
        saved: Number(rule) || 0,
        supported: rows.length > 0,
        canPersist: rule !== "unmanaged" && rows.length > 0 && rows.every(row => !row.startsWith("legacy:")),
        active: [...new Set(values)].map(value => value + "%").join(", ")
    };
}

function bootRule(limit) {
    if (!Number.isInteger(limit) || limit < 50 || limit > 100)
        throw new RangeError("Invalid battery charge limit");
    // Keep UPower's boot target in sync without changing the start threshold.
    return `${marker}${limit}
SUBSYSTEM!="power_supply", GOTO="dms_charge_end"
ATTR{scope}=="Device", GOTO="dms_charge_end"
ATTR{type}=="Battery", TEST=="charge_control_end_threshold", ENV{CHARGE_LIMIT}="_,${limit}"
ACTION=="add", ATTR{type}=="Battery", TEST=="charge_control_end_threshold", ATTR{charge_control_end_threshold}="${limit}"
LABEL="dms_charge_end"`;
}

function applyCommand(limit, persist) {
    const rule = bootRule(limit);
    return ["pkexec", "sh", "-c", `
set -e
removeRule=0
if ${canManageRules}; then
    if [ -e "$2" ]; then
        grep -q '^${marker}[0-9][0-9]*$' "$2" || exit 1
        removeRule=1
    fi
else
    [ -z "$3" ] || exit 1
fi
# Stage the rule before changing the live limit. Publish it only after all writes succeed.
if [ -n "$3" ]; then
    tmp=$(mktemp "$2.XXXXXX")
    trap 'rm -f "$tmp"' EXIT
    echo "$3" > "$tmp"
    chmod 644 "$tmp"
fi
found=0
${batteries}
        [ -z "$3" ] || [ "$file" = charge_control_end_threshold ] || exit 1
        echo "$1" > "$bat/$file"
        found=1
        break
    done
done
[ "$found" = 1 ] || exit 2

if [ -n "$3" ]; then
    mv -f "$tmp" "$2"
elif [ "$removeRule" = 1 ]; then
    rm "$2"
else
    exit 0
fi
udevadm control --reload
udevadm trigger --action=change --subsystem-match=power_supply --attr-match=type=Battery --attr-nomatch=scope=Device --settle`, "dms", String(limit), rulePath, persist ? rule : ""];
}
