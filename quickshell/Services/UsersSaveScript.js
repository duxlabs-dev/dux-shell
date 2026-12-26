.pragma library

// Runs as pkexec /bin/sh -c <script> sh <buildArgs(plan)...>, password on stdin, values only as positional args.
// Prints done:<step> per step, or failed:<step>:<code> and exits 1, so a tool's
// own 126/127 never reads as a dismissed prompt.

const steps = ["create", "name", "shell", "password", "lock", "groups", "avatar"];

const linuxSteps = String.raw`
do_create() {
    if [ "$set_shell" = 1 ]; then
        run useradd -m -s "$shell" -- "$user"
    else
        run useradd -m -- "$user"
    fi
}
do_name() { run usermod -c "$gecos" -- "$user"; }
do_shell() { run usermod -s "$shell" -- "$user"; }
set_password() { printf '%s:%s\n' "$user" "$pw" | chpasswd >&2 || fail $?; }
shadow=/etc/shadow
# usermod -L puts ! in front of the hash. useradd leaves !, !! or !* on an
# account without a password, which is not a lock. usermod -L only edits the
# local files, so a user missing from them is not locked.
was_locked() {
    [ -f "$shadow" ] && [ -r "$shadow" ] || return 2
    while IFS=: read -r sh_user sh_hash sh_rest || [ -n "$sh_user" ]; do
        if [ "$sh_user" = "$user" ]; then
            case $sh_hash in
                '!'|'!!'|'!*') return 1 ;;
                '!'*) return 0 ;;
                *) return 1 ;;
            esac
        fi
    done < "$shadow" || return 2
    return 1
}
do_lock() { run usermod "$lockop" -- "$user"; }
do_groups() {
    if [ -n "$adds_csv" ]; then
        run usermod -aG "$adds_csv" -- "$user"
    fi
    for g in $rems; do
        run gpasswd -d "$user" "$g"
    done
}
`;

// pkexec resets PATH, and FreeBSD installs dbus-send under /usr/local.
const bsdSteps = String.raw`
PATH=$PATH:/usr/local/sbin:/usr/local/bin
export PATH
do_create() {
    if [ "$set_shell" = 1 ]; then
        run pw useradd -n "$user" -m -s "$shell"
    else
        run pw useradd -n "$user" -m
    fi
}
do_name() { run pw usermod -n "$user" -c "$gecos"; }
do_shell() { run pw usermod -n "$user" -s "$shell"; }
set_password() { printf '%s\n' "$pw" | pw usermod -n "$user" -h 0 >&2 || fail $?; }
was_locked() {
    st=$(pw usershow -n "$user" 2> /dev/null) || st=
    case $st in
        "$user:*LOCKED*"*) return 0 ;;
        "$user":*) return 1 ;;
    esac
    return 2
}
do_lock() {
    if [ "$lockop" = -L ]; then
        run pw lock "$user"
    else
        run pw unlock "$user"
    fi
}
do_groups() {
    for g in $adds; do
        run pw groupmod "$g" -m "$user"
    done
    for g in $rems; do
        run pw groupmod "$g" -d "$user"
    done
}
`;

// Validation and step runner shared by both flavors. Unquoted $adds/$rems rely
// on set -f and on names being validated to [A-Za-z0-9_.$-].
// The avatar must be the caller's own file in a private dir under its runtime
// dir, so no other user can swap it while root reads it.
const common = String.raw`
LC_ALL=C
export LC_ALL
set -f
step=
tmp=
rt=/run/user
fail() { echo "failed:$step:$1"; exit 1; }
reject() { echo "failed:$1:2"; exit 1; }
run() { "$@" >&2 || fail $?; }
valid_name() {
    case $1 in
        ''|[!A-Za-z_]*|*[!A-Za-z0-9_.\$-]*|*'$'?*) return 1 ;;
        ?????????????????????????????????*) return 1 ;;
    esac
}
valid_new_user() {
    case $1 in
        *[!a-z0-9_\$-]*) return 1 ;;
    esac
    valid_name "$1"
}
private() {
    [ -n "$(find "$1" -prune -type "$2" -user "$PKEXEC_UID" ! -perm -g+w ! -perm -o+w 2> /dev/null)" ]
}
# Only image files become an avatar, so a picked link to a private file of
# the admin (a key, a mail spool) never ends up in the readable icons dir.
is_image() {
    case "$*" in
        '89 50 4e 47 0d 0a 1a 0a'*|'ff d8 ff'*|'47 49 46 38'*|'42 4d'*|'ff 0a'*) return 0 ;;
        '52 49 46 46 '????????????'57 45 42 50'*) return 0 ;;
        '00 00 00 0c 4a 58 4c 20 0d 0a 87 0a'*|'76 2f 31 01'*) return 0 ;;
        ????????????'66 74 79 70 61 76 69 '*|????????????'66 74 79 70 68 65 69 '*|????????????'66 74 79 70 6d 69 66 31'*) return 0 ;;
        '3c 73 76 67'*|'3c 3f 78 6d 6c'*|'ef bb bf 3c 73 76 67'*|'ef bb bf 3c 3f 78 6d 6c'*) return 0 ;;
    esac
    return 1
}
# Many config files are XML too, so an XML file has to be an SVG.
is_xml() {
    case "$*" in
        '3c 3f 78 6d 6c'*|'ef bb bf 3c 3f 78 6d 6c'*) return 0 ;;
    esac
    return 1
}
bad_text() {
    case $1 in
        *:*|*[[:cntrl:]]*) return 0 ;;
    esac
    return 1
}

[ $# -ge 11 ] || reject create
mode=$1 user=$2 set_name=$3 gecos=$4 set_shell=$5 shell=$6
set_pw=$7 lock=$8
shift 8
av_op=$1 av_via=$2 av_path=$3
shift 3

adds='' adds_csv='' rems=''
take_count() {
    [ $# -ge 1 ] || reject groups
    case $1 in ''|*[!0-9]*) reject groups ;; esac
}
take_count "$@"; n=$1; shift
while [ "$n" -gt 0 ]; do
    if [ $# -eq 0 ] || ! valid_name "$1"; then reject groups; fi
    if [ -z "$adds" ]; then adds=$1 adds_csv=$1; else adds="$adds $1" adds_csv="$adds_csv,$1"; fi
    shift; n=$((n - 1))
done
take_count "$@"; n=$1; shift
while [ "$n" -gt 0 ]; do
    if [ $# -eq 0 ] || ! valid_name "$1"; then reject groups; fi
    rems="$rems $1"
    shift; n=$((n - 1))
done
[ $# -eq 0 ] || reject groups

case $mode in create|edit) ;; *) reject create ;; esac
lockop=
case $lock in
    lock) lockop=-L ;;
    unlock) lockop=-U ;;
    keep) ;;
    *) reject lock ;;
esac

enabled() {
    case $1 in
        create) [ "$mode" = create ] ;;
        name) [ "$set_name" = 1 ] ;;
        shell) [ "$set_shell" = 1 ] && [ "$mode" != create ] ;;
        password) [ "$set_pw" = 1 ] ;;
        lock) [ -n "$lockop" ] ;;
        groups) [ -n "$adds$rems" ] ;;
        avatar) [ "$av_op" != keep ] ;;
    esac
}
first=create
for s in create name shell password lock groups avatar; do
    if enabled "$s"; then first=$s; break; fi
done

if [ "$mode" = create ]; then
    valid_new_user "$user" || reject "$first"
else
    valid_name "$user" || reject "$first"
fi
if [ "$set_name" = 1 ] && bad_text "$gecos"; then reject name; fi
if [ "$set_shell" = 1 ]; then
    shell_step=shell
    [ "$mode" = create ] && shell_step=create
    case $shell in /*) ;; *) reject "$shell_step" ;; esac
    if bad_text "$shell"; then reject "$shell_step"; fi
fi
case $av_via in accounts|copy) ;; *) reject avatar ;; esac
dbus=
if [ "$av_via" = accounts ]; then
    for t in busctl dbus-send; do
        if command -v "$t" > /dev/null 2>&1; then dbus=$t; break; fi
    done
    if [ -z "$dbus" ] && [ "$av_op" != keep ]; then echo "failed:avatar:127"; exit 1; fi
fi
case $av_op in
    keep|clear) ;;
    set)
        case $PKEXEC_UID in ''|*[!0-9]*) reject avatar ;; esac
        case $av_path in
            */|*//*|*/./*|*/../*|*/.|*/..|"$rt/$PKEXEC_UID"/*/*/*) reject avatar ;;
            "$rt/$PKEXEC_UID"/*) ;;
            *) reject avatar ;;
        esac
        dir=$(dirname -- "$av_path") || reject avatar
        private "$dir" d && private "$av_path" f || reject avatar
        tmp=$(mktemp) || reject avatar
        trap 'rm -f -- "$tmp"' EXIT
        trap 'exit 1' HUP INT TERM
        head -c 1048577 < "$av_path" > "$tmp" || reject avatar
        size=$(wc -c < "$tmp") || reject avatar
        case $size in *[!0-9\ ]*|'') reject avatar ;; esac
        if [ $size -gt 1048576 ]; then echo "failed:avatar-size:1"; exit 1; fi
        magic=$(od -An -tx1 -N16 -v < "$tmp") || reject avatar
        is_image $magic || reject avatar
        if is_xml $magic; then
            prolog=$(head -c 1024 < "$tmp") || reject avatar
            case $prolog in
                *'<svg'*) ;;
                *) reject avatar ;;
            esac
        fi
        ;;
    *) reject avatar ;;
esac

pw=
if [ "$set_pw" = 1 ]; then
    IFS= read -r pw
    [ -n "$pw" ] || reject password
fi
exec < /dev/null

# A new password replaces the lock prefix, so a locked account is locked again
# right after. When the state can't be read the password is left unchanged.
do_password() {
    if [ "$mode" = edit ] && [ "$lock" = keep ]; then
        was_locked
        case $? in
            0) lockop=-L ;;
            1) ;;
            *) fail 1 ;;
        esac
    fi
    set_password
}

do_avatar() {
    file=$tmp
    [ "$av_op" = clear ] && file=
    if [ "$dbus" = busctl ]; then
        run busctl call org.freedesktop.Accounts /org/freedesktop/Accounts org.freedesktop.Accounts FindUserByName s "$user"
        uid=$(id -u -- "$user") || fail $?
        case $uid in ''|*[!0-9]*) fail 1 ;; esac
        run busctl call org.freedesktop.Accounts "/org/freedesktop/Accounts/User$uid" org.freedesktop.Accounts.User SetIconFile s "$file"
    elif [ "$dbus" = dbus-send ]; then
        run dbus-send --system --print-reply --dest=org.freedesktop.Accounts /org/freedesktop/Accounts org.freedesktop.Accounts.FindUserByName "string:$user"
        uid=$(id -u -- "$user") || fail $?
        case $uid in ''|*[!0-9]*) fail 1 ;; esac
        run dbus-send --system --print-reply --dest=org.freedesktop.Accounts "/org/freedesktop/Accounts/User$uid" org.freedesktop.Accounts.User.SetIconFile "string:$file"
    elif [ -n "$file" ]; then
        run mkdir -p -m 755 -- /var/lib/AccountsService/icons
        run install -m 644 -- "$file" "/var/lib/AccountsService/icons/$user"
    else
        run rm -f -- "/var/lib/AccountsService/icons/$user"
    fi
}

for s in create name shell password lock groups avatar; do
    enabled "$s" || continue
    step=$s
    do_$s
    echo "done:$s"
done
exit 0
`;

const linuxScript = [linuxSteps, common].join("\n");
const bsdScript = [bsdSteps, common].join("\n");

function script(isBSD) {
    return isBSD ? bsdScript : linuxScript;
}

// Existing user and group names, checked the same way as in the script.
function isValidName(name) {
    return typeof name === "string" && name.length <= 32 && /^[A-Za-z_][A-Za-z0-9_.-]*\$?$/.test(name);
}

function _flag(value) {
    return value ? "1" : "0";
}

function _names(list) {
    return Array.isArray(list) ? list.map(String) : [];
}

// plan: { mode, username, gecos, shell, setPassword, lock, addGroups,
// removeGroups, avatar: { op, via, path } }; gecos and shell are null when unchanged.
function buildArgs(plan) {
    const avatar = plan.avatar || {};
    const hasGecos = typeof plan.gecos === "string";
    const hasShell = typeof plan.shell === "string";
    const adds = _names(plan.addGroups);
    const removes = _names(plan.removeGroups);
    const args = [plan.mode === "create" ? "create" : "edit", String(plan.username), _flag(hasGecos), hasGecos ? plan.gecos : "", _flag(hasShell), hasShell ? plan.shell : "", _flag(plan.setPassword), plan.lock || "keep", avatar.op || "keep", avatar.via || "accounts", avatar.path || ""];
    return args.concat([String(adds.length)], adds, [String(removes.length)], removes);
}

function parseResult(stdout) {
    const result = {
        done: [],
        failed: "",
        code: 0,
        sizeError: false
    };
    for (const line of String(stdout || "").split("\n")) {
        const done = line.match(/^done:([a-z]+)$/);
        if (done) {
            result.done.push(done[1]);
            continue;
        }
        const failed = line.match(/^failed:([a-z-]*):(\d+)$/);
        if (!failed)
            continue;
        result.sizeError = failed[1] === "avatar-size";
        result.failed = result.sizeError ? "avatar" : failed[1];
        result.code = parseInt(failed[2], 10);
    }
    return result;
}
