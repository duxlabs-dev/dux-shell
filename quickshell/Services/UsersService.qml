pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import "UsersSaveScript.js" as UsersSaveScript

Singleton {
    id: root

    readonly property var log: Log.scoped("UsersService")

    // Qt.platform.os is "unix" on the BSDs; user management goes through pw(8)
    readonly property bool isBSD: Qt.platform.os === "unix"
    readonly property string currentUser: Quickshell.env("USER") || ""
    readonly property bool accountsReadable: DMSService.apiVersion >= 48 && PortalService.accountsServiceAvailable

    property var users: []
    property string adminGroup: "wheel"
    property string greeterGroup: "greeter"
    property var adminMembers: []
    property var greeterMembers: []
    property var groups: []
    property var _systemGids: ({})
    property bool refreshing: false
    property bool _refreshQueued: false
    property var _refreshCallbacks: []

    property var shells: []
    property var loggedInUsers: []
    property bool loginStateKnown: false

    // Unsaved edits per username ("" is Add user). Runtime only, never persisted.
    property var drafts: ({})
    property var draftErrors: ({})
    property var _errorFields: ({})
    property bool busy: false
    readonly property var _warnedDeprecated: ({})

    signal operationCompleted(string op, string username, bool success, string message)

    onAccountsReadableChanged: {
        if (users.length > 0)
            refresh();
    }

    // The own avatar is set through the portal, so its edit stays until the new image is reported.
    Connections {
        target: PortalService

        function onProfileImageChanged() {
            if (root.draftChanged(root.currentUser, "avatar") && root.draftValue(root.currentUser, "avatar") === PortalService.profileImage)
                root._dropFields(root.currentUser, ["avatar"]);
        }
    }

    readonly property var _usernameRegex: /^[a-z_][a-z0-9_-]{0,30}\$?$/
    readonly property var _hiddenShellRegex: /(nologin|false)$/
    readonly property var _badGecosRegex: /[:,\x00-\x1f\x7f]/
    readonly property var _stagedAvatarDirRegex: /^\/run\/user\/[0-9]+\/dms-avatar\.[A-Za-z0-9]+$/
    readonly property var _stepFields: ({
            "create": "username",
            "name": "gecos",
            "shell": "shell",
            "password": "password",
            "lock": "locked",
            "groups": "groups",
            "avatar": "avatar"
        })
    readonly property var _cancelled: ({
            success: false,
            cancelled: true
        })
    readonly property var _doneFields: ({
            "create": ["username", "shell"],
            "name": ["gecos"],
            "shell": ["shell"],
            "password": ["password", "confirm"],
            "lock": ["locked"],
            "groups": ["groups", "admin", "greeter"],
            "avatar": ["avatar"]
        })

    // The root script only reads an avatar from a private dir under the caller's
    // runtime dir. One byte over 1 MiB is copied so it can report the size error.
    readonly property string _stageAvatarScript: "[ -f \"$1\" ] && [ ! -L \"$1\" ] || exit 1\numask 077\nd=$(mktemp -d \"/run/user/$(id -u)/dms-avatar.XXXXXXXXXX\") || exit 1\nprintf '%s\\n' \"$d\"\nhead -c 1048577 -- \"$1\" > \"$d/avatar\""

    function isValidUsername(name) {
        if (typeof name !== "string")
            return false;
        return _usernameRegex.test(name);
    }

    function userExists(name) {
        return _findUser(name) !== null;
    }

    function _findUser(name) {
        for (let i = 0; i < users.length; i++) {
            if (users[i].username === name)
                return users[i];
        }
        return null;
    }

    function _findGroup(name) {
        return groups.find(g => g.name === name) ?? null;
    }

    function isCurrentUser(name) {
        return name !== "" && name === currentUser;
    }

    // A locked administrator can't log in, so it doesn't count as another one.
    function isOnlyAdmin(name) {
        const u = _findUser(name);
        if (!u || !u.isAdmin)
            return false;
        for (const member of adminMembers) {
            if (member === name)
                continue;
            const other = _findUser(member);
            if (!other || !other.lockKnown || !other.locked)
                return false;
        }
        return true;
    }

    function canDelete(name) {
        return userExists(name) && !isCurrentUser(name) && !isOnlyAdmin(name);
    }

    function isManagedElsewhere(name) {
        return _findUser(name)?.managedElsewhere === true;
    }

    function isLockKnown(name) {
        const u = _findUser(name);
        return !!u && u.lockKnown;
    }

    // Why the account can't be locked, or "" when it can. Unlocking is never blocked.
    function lockBlockedReason(name) {
        if (savedValue(name, "locked"))
            return "";
        if (isCurrentUser(name))
            return I18n.tr("Cannot lock your own account", "user account form error");
        if (isOnlyAdmin(name))
            return I18n.tr("Cannot lock the only administrator", "user account form error");
        return "";
    }

    function primaryGroupOf(name) {
        const u = _findUser(name);
        if (!u)
            return "";
        return groups.find(g => g.gid === u.gid)?.name ?? String(u.gid);
    }

    // Groups without their own row: not the admin or greeter group, nor the user's primary group.
    function _otherGroups(name) {
        const primary = primaryGroupOf(name);
        return groups.filter(g => g.name !== adminGroup && g.name !== greeterGroup && g.name !== primary);
    }

    function supplementaryGroupsOf(name) {
        return _otherGroups(name).filter(g => g.members.indexOf(name) >= 0).map(g => g.name).sort();
    }

    // Leaves out every listed user's private group.
    function pickableGroups(name) {
        return _otherGroups(name).filter(g => UsersSaveScript.isValidName(g.name) && _findUser(g.name)?.gid !== g.gid).map(g => g.name).sort();
    }

    // The primary group of an account that isn't listed (root, nobody, daemons),
    // unless a listed user has it as primary group too.
    function isServiceGroup(name) {
        const g = _findGroup(name);
        return !!g && _systemGids[g.gid] === true && !users.some(u => u.gid === g.gid);
    }

    function defaultShell() {
        const preferred = isBSD ? "/bin/sh" : "/bin/bash";
        if (shells.length === 0 || shells.indexOf(preferred) >= 0)
            return preferred;
        return shells[0];
    }

    function shellOptions(name) {
        const list = shells.slice();
        const current = savedValue(name, "shell");
        if (current && list.indexOf(current) < 0)
            list.push(current);
        return list;
    }

    function refresh(callback) {
        if (typeof callback === "function")
            _refreshCallbacks = _refreshCallbacks.concat([callback]);
        if (refreshing) {
            _refreshQueued = true;
            return;
        }
        refreshing = true;
        _loadGroups();
    }

    function _finishRefresh(list, complete) {
        if (_refreshQueued) {
            _refreshQueued = false;
            _loadGroups();
            return;
        }
        users = list;
        _pruneDrafts(complete);
        refreshing = false;
        const callbacks = _refreshCallbacks;
        _refreshCallbacks = [];
        for (let i = 0; i < callbacks.length; i++)
            _call(callbacks[i]);
    }

    function _firstGroup(names, fallback) {
        for (let i = 0; i < names.length; i++) {
            if (_findGroup(names[i]))
                return names[i];
        }
        return fallback;
    }

    function _parseGroups(output) {
        const list = [];
        const lines = (output || "").split("\n");
        for (let i = 0; i < lines.length; i++) {
            const parts = lines[i].split(":");
            if (parts.length < 4 || !parts[0])
                continue;
            list.push({
                name: parts[0],
                gid: parseInt(parts[2], 10),
                members: parts[3].split(",").map(s => s.trim()).filter(s => s.length > 0)
            });
        }
        return list;
    }

    // A directory service without enumeration (sssd, LDAP) leaves groups out of
    // the full listing that a lookup by name still finds.
    function _loadGroups() {
        const adminNames = ["wheel", "sudo"];
        const greeterNames = ["greeter", "greetd", "_greeter"];
        Proc.runCommand(null, ["getent", "group"], (output, exitCode) => {
            const list = _parseGroups(output);
            Proc.runCommand(null, ["getent", "group"].concat(adminNames, greeterNames), (named, namedCode) => {
                _parseGroups(named).forEach(g => {
                    const i = list.findIndex(o => o.name === g.name);
                    if (i >= 0)
                        list[i] = g;
                    else
                        list.push(g);
                });
                root.groups = list;
                root.adminGroup = _firstGroup(adminNames, "wheel");
                root.greeterGroup = _firstGroup(greeterNames, "greeter");
                root.adminMembers = _findGroup(root.adminGroup)?.members ?? [];
                root.greeterMembers = _findGroup(root.greeterGroup)?.members ?? [];
                _loadUsers();
            }, 0);
        }, 0);
    }

    function _parseUser(parts, adminSet, greeterSet, managedElsewhere) {
        const username = parts[0];
        const gecos = parts[4] || "";
        const comma = gecos.indexOf(",");
        return {
            username,
            uid: parseInt(parts[2], 10),
            gid: parseInt(parts[3], 10),
            gecos: comma < 0 ? gecos : gecos.slice(0, comma),
            gecosRest: comma < 0 ? "" : gecos.slice(comma),
            home: parts[5] || "",
            shell: parts[6] || "",
            isAdmin: adminSet[username] === true,
            isGreeter: greeterSet[username] === true,
            locked: false,
            lockKnown: false,
            iconFile: "",
            managedElsewhere
        };
    }

    // The current user is always listed, also outside the human-user range
    // (systemd-homed) or when the full listing leaves them out (sssd, LDAP).
    // The local tools can't edit such an account, so it is flagged managedElsewhere.
    function _loadUsers() {
        const adminSet = {};
        const greeterSet = {};
        for (let i = 0; i < root.adminMembers.length; i++)
            adminSet[root.adminMembers[i]] = true;
        for (let i = 0; i < root.greeterMembers.length; i++)
            greeterSet[root.greeterMembers[i]] = true;
        const parseLines = output => (output || "").trim().split("\n").map(line => line.split(":")).filter(parts => parts.length >= 7);

        Proc.runCommand("usersService-loadUsers", ["getent", "passwd"], (output, exitCode) => {
            const list = [];
            const systemGids = {};
            for (const parts of parseLines(output)) {
                const uid = parseInt(parts[2], 10);
                const hidden = !(uid >= 1000 && uid < 60000) || parts[0] === "nobody" || root._hiddenShellRegex.test(parts[6]) || parts[5] === "/var/empty";
                if (hidden && !isCurrentUser(parts[0])) {
                    systemGids[parseInt(parts[3], 10)] = true;
                    continue;
                }
                list.push(_parseUser(parts, adminSet, greeterSet, hidden));
            }
            // Only a listing that worked tells which accounts are gone.
            const complete = exitCode === 0;
            const finish = () => {
                list.sort((a, b) => a.username.localeCompare(b.username));
                root._systemGids = systemGids;
                if (root.accountsReadable)
                    _loadAccountsData(list, complete);
                else
                    _loadIconFiles(list, complete);
            };
            if (!currentUser || list.some(u => u.username === currentUser)) {
                finish();
                return;
            }
            Proc.runCommand(null, ["getent", "passwd", "--", currentUser], named => {
                const parts = parseLines(named).find(fields => fields[0] === currentUser);
                if (parts)
                    list.push(_parseUser(parts, adminSet, greeterSet, true));
                finish();
            }, 0);
        }, 0);
    }

    function _loadAccountsData(list, complete) {
        let pending = list.length;
        if (pending === 0) {
            _finishRefresh(list, complete);
            return;
        }
        for (let i = 0; i < list.length; i++) {
            const entry = list[i];
            DMSService.sendRequest("freedesktop.accounts.getUser", {
                "username": entry.username
            }, response => {
                const info = response && response.result;
                if (info) {
                    if (typeof info.iconFile === "string")
                        entry.iconFile = info.iconFile;
                    entry.lockKnown = typeof info.locked === "boolean";
                    entry.locked = info.locked === true;
                }
                pending--;
                if (pending === 0)
                    root._finishRefresh(list, complete);
            }, 5000);
        }
    }

    // Without AccountsService, the greeter reads the avatar from its icons dir.
    function _loadIconFiles(list, complete) {
        const paths = [];
        for (let i = 0; i < list.length; i++) {
            if (UsersSaveScript.isValidName(list[i].username))
                paths.push("/var/lib/AccountsService/icons/" + list[i].username);
        }
        if (paths.length === 0) {
            _finishRefresh(list, complete);
            return;
        }
        Proc.runCommand(null, ["find"].concat(paths, ["-maxdepth", "0", "-type", "f", "-size", "+0"]), (output, exitCode) => {
            const found = {};
            (output || "").split("\n").forEach(p => found[p] = true);
            for (let i = 0; i < list.length; i++) {
                const path = "/var/lib/AccountsService/icons/" + list[i].username;
                if (found[path])
                    list[i].iconFile = path;
            }
            root._finishRefresh(list, complete);
        }, 0);
    }

    function loadDetails() {
        Proc.runCommand(null, ["cat", "/etc/shells"], (output, exitCode) => {
            const list = [];
            const lines = (output || "").split("\n");
            for (let i = 0; i < lines.length; i++) {
                const line = lines[i].trim();
                if (!line.startsWith("/") || root._hiddenShellRegex.test(line) || list.indexOf(line) >= 0)
                    continue;
                list.push(line);
            }
            root.shells = list;
        }, 0);
        Proc.runCommand(null, ["loginctl", "list-users", "--no-legend"], (output, exitCode) => {
            if (exitCode !== 0) {
                root.loginStateKnown = false;
                return;
            }
            const names = [];
            const lines = (output || "").split("\n");
            for (let i = 0; i < lines.length; i++) {
                const parts = lines[i].trim().split(/\s+/);
                if (parts.length < 2)
                    continue;
                if (parts.length >= 4 && parts[parts.length - 1] === "lingering")
                    continue;
                names.push(parts[1]);
            }
            root.loggedInUsers = names;
            root.loginStateKnown = true;
        }, 0);
    }

    function savedValue(key, field) {
        const u = key === "" ? null : _findUser(key);
        switch (field) {
        case "username":
            return key;
        case "gecos":
            return u ? u.gecos : "";
        case "admin":
            return u ? u.isAdmin : false;
        case "greeter":
            return u ? u.isGreeter : false;
        case "locked":
            return u ? u.locked : false;
        case "shell":
            return u ? u.shell : defaultShell();
        case "groups":
            return u ? supplementaryGroupsOf(key) : [];
        case "avatar":
            if (isCurrentUser(key))
                return PortalService.profileImage;
            return u ? u.iconFile : "";
        default:
            return "";
        }
    }

    function draftValue(key, field) {
        const d = drafts[key];
        if (d && d.hasOwnProperty(field))
            return d[field];
        return savedValue(key, field);
    }

    function draftChanged(key, field) {
        const d = drafts[key];
        return !!d && d.hasOwnProperty(field);
    }

    function hasDraft(key) {
        const d = drafts[key];
        if (!d)
            return false;
        for (const field in d) {
            if (field !== "confirm")
                return true;
        }
        return false;
    }

    function _sameValue(field, a, b) {
        if (field === "groups")
            return JSON.stringify(a.slice().sort()) === JSON.stringify(b.slice().sort());
        return a === b;
    }

    function _kindOk(field, value) {
        switch (field) {
        case "admin":
        case "greeter":
        case "locked":
            return typeof value === "boolean";
        case "groups":
            return Array.isArray(value) && value.every(g => typeof g === "string");
        case "username":
        case "gecos":
        case "shell":
        case "password":
        case "confirm":
        case "avatar":
            return typeof value === "string";
        default:
            return false;
        }
    }

    // An error tied to a field clears once that field is edited; others stay until the next save or discard.
    function _clearFieldError(key, field) {
        const failed = _errorFields[key];
        if (failed && (failed === field || (failed === "confirm" && field === "password")))
            _setError(key, "");
    }

    function _storeDraft(key, draft) {
        const next = Object.assign({}, drafts);
        if (Object.keys(draft).length === 0)
            delete next[key];
        else
            next[key] = draft;
        drafts = next;
    }

    function setDraftValue(key, field, value) {
        if (!_kindOk(field, value)) {
            log.warn("Ignoring draft value of the wrong kind for", field);
            return;
        }
        if (key !== "" && !userExists(key))
            return;
        if ((field === "locked" && !isLockKnown(key)) || (field === "username" && key !== ""))
            return;
        if (field === "groups")
            value = value.filter((g, i) => value.indexOf(g) === i).sort();
        const draft = Object.assign({}, drafts[key] || {});
        // An open password on a user page stays open while empty; only its undo closes it.
        if (field === "password" && value === "" && key === "") {
            delete draft.password;
            delete draft.confirm;
        } else if (field === "password" && value === "") {
            draft.password = "";
        } else if (_sameValue(field, value, savedValue(key, field))) {
            delete draft[field];
        } else {
            draft[field] = value;
        }
        _storeDraft(key, draft);
        _clearFieldError(key, field);
    }

    function revertDraftField(key, field) {
        _dropFields(key, field === "password" ? ["password", "confirm"] : [field]);
        _clearFieldError(key, field);
    }

    function _dropFields(key, fields) {
        if (!drafts[key])
            return;
        const draft = Object.assign({}, drafts[key]);
        fields.forEach(field => delete draft[field]);
        _storeDraft(key, draft);
    }

    function discardDraft(key) {
        const next = Object.assign({}, drafts);
        delete next[key];
        drafts = next;
        _setError(key, "");
    }

    // The form field the stored error belongs to: "" for none, "delete" for a failed delete.
    function draftErrorField(key) {
        return _errorFields[key] ?? "";
    }

    function clearDeleteError(key) {
        if (_errorFields[key] === "delete")
            _setError(key, "");
    }

    function _setError(key, message, field) {
        if (!message && !draftErrors.hasOwnProperty(key))
            return;
        const next = Object.assign({}, draftErrors);
        const fields = Object.assign({}, _errorFields);
        if (message) {
            next[key] = message;
            fields[key] = field || "";
        } else {
            delete next[key];
            delete fields[key];
        }
        _errorFields = fields;
        draftErrors = next;
    }

    // Typed passwords don't outlive the Settings window.
    function forgetPasswords() {
        for (const key in drafts)
            _dropFields(key, ["password", "confirm"]);
        for (const key in _errorFields) {
            if (_errorFields[key] === "password" || _errorFields[key] === "confirm")
                _setError(key, "");
        }
    }

    // Drops edits that match the saved state. A user missing from a complete
    // listing is gone with its draft; after a failed listing the draft stays without its password.
    function _pruneDrafts(complete) {
        const next = {};
        for (const key in drafts) {
            const missing = key !== "" && !userExists(key);
            if (missing && complete)
                continue;
            const draft = {};
            for (const field in drafts[key]) {
                const value = drafts[key][field];
                const secret = field === "password" || field === "confirm";
                let keep = !secret;
                if (!missing)
                    keep = secret || (!_sameValue(field, value, savedValue(key, field)) && (field !== "locked" || isLockKnown(key)));
                if (keep)
                    draft[field] = value;
            }
            if (Object.keys(draft).length > 0)
                next[key] = draft;
        }
        drafts = next;
        if (!complete)
            return;
        for (const key in draftErrors) {
            if (key !== "" && !userExists(key))
                _setError(key, "");
        }
    }

    function _error(field, message) {
        return {
            field,
            message
        };
    }

    function _invalid(field) {
        return _error(field, I18n.tr("Invalid configuration", "user account form error"));
    }

    function _validateDraft(key) {
        const creating = key === "";
        if (creating) {
            const name = draftValue("", "username");
            if (!isValidUsername(name))
                return _error("username", I18n.tr("Invalid username"));
            if (userExists(name))
                return _error("username", I18n.tr("User already exists"));
        } else if (!userExists(key)) {
            return _error("username", I18n.tr("User not found"));
        }
        if (draftChanged(key, "avatar")) {
            const avatar = draftValue(key, "avatar");
            if ((avatar !== "" && !avatar.startsWith("/")) || (isBSD && !isCurrentUser(key)))
                return _invalid("avatar");
        }
        if (draftChanged(key, "gecos") && _badGecosRegex.test(draftValue(key, "gecos")))
            return _invalid("gecos");
        if (!creating && draftChanged(key, "admin") && !draftValue(key, "admin") && isOnlyAdmin(key))
            return _error("admin", I18n.tr("Cannot remove the only administrator"));
        const password = draftValue(key, "password");
        if ((creating || draftChanged(key, "password")) && password === "")
            return _error("password", I18n.tr("Password cannot be empty"));
        if (/[\n\r\0]/.test(password))
            return _invalid("password");
        if (password !== "" && draftValue(key, "confirm") !== password)
            return _error("confirm", I18n.tr("Passwords do not match."));
        if ((creating || draftChanged(key, "shell")) && shellOptions(key).indexOf(draftValue(key, "shell")) < 0)
            return _invalid("shell");
        if (draftChanged(key, "locked") && draftValue(key, "locked") && lockBlockedReason(key))
            return _error("locked", lockBlockedReason(key));
        if (draftChanged(key, "groups")) {
            const delta = _groupDelta(key);
            if (delta.adds.some(g => !UsersSaveScript.isValidName(g) || !_findGroup(g)) || delta.removes.some(g => !UsersSaveScript.isValidName(g)))
                return _invalid("groups");
        }
        return null;
    }

    function _planRefusal(plan) {
        if (isManagedElsewhere(plan.username))
            return _error("username", I18n.tr("Managed by another service", "user account page note, the account comes from systemd-homed, LDAP or similar and can't be edited here"));
        if (!UsersSaveScript.isValidName(plan.username))
            return _invalid("username");
        return null;
    }

    function _groupDelta(key) {
        const adds = [];
        const removes = [];
        const saved = savedValue(key, "groups");
        const wanted = draftValue(key, "groups");
        wanted.forEach(g => {
            if (saved.indexOf(g) < 0)
                adds.push(g);
        });
        saved.forEach(g => {
            if (wanted.indexOf(g) < 0)
                removes.push(g);
        });
        [[adminGroup, "admin"], [greeterGroup, "greeter"]].forEach(([group, field]) => {
            if (!draftChanged(key, field))
                return;
            if (draftValue(key, field))
                adds.push(group);
            else
                removes.push(group);
        });
        return {
            adds,
            removes
        };
    }

    function _buildPlan(key) {
        const creating = key === "";
        const u = _findUser(key);
        const delta = _groupDelta(key);
        const setPassword = draftValue(key, "password") !== "";
        let lock = "keep";
        if (draftChanged(key, "locked"))
            lock = draftValue(key, "locked") ? "lock" : "unlock";
        let gecos = null;
        if (draftChanged(key, "gecos"))
            gecos = draftValue(key, "gecos") + (u ? u.gecosRest : "");
        let shell = null;
        if (creating || draftChanged(key, "shell"))
            shell = draftValue(key, "shell");
        let avatar = "keep";
        if (draftChanged(key, "avatar") && !isCurrentUser(key))
            avatar = draftValue(key, "avatar") === "" ? "clear" : "set";
        const plan = {
            mode: creating ? "create" : "edit",
            username: creating ? draftValue("", "username") : key,
            gecos,
            shell,
            setPassword,
            lock,
            addGroups: delta.adds,
            removeGroups: delta.removes,
            avatar: {
                op: avatar,
                via: accountsReadable ? "accounts" : "copy",
                path: ""
            }
        };
        plan.empty = !creating && gecos === null && shell === null && !setPassword && lock === "keep" && delta.adds.length === 0 && delta.removes.length === 0 && avatar === "keep";
        return plan;
    }

    function _call(callback, result) {
        if (typeof callback !== "function")
            return;
        try {
            callback(result);
        } catch (e) {
            log.warn("UsersService callback error:", e);
        }
    }

    function _createMessage(addAdmin, addGreeter) {
        if (addAdmin && addGreeter)
            return I18n.tr("User created with administrator and greeter login access");
        if (addAdmin)
            return I18n.tr("User created with administrator privileges");
        if (addGreeter)
            return I18n.tr("User created with greeter login access");
        return I18n.tr("User created");
    }

    function _stepMessage(step, code, sizeError) {
        const tool = isBSD ? "pw" : "usermod";
        switch (step) {
        case "create":
            return I18n.commandFailed(isBSD ? "pw" : "useradd", code);
        case "password":
            return I18n.tr("Password change failed (exit %1)", "user management error, %1 is the exit code").arg(code);
        case "groups":
            return I18n.tr("Failed to update groups", "user management error");
        case "avatar":
            return sizeError ? I18n.tr("Profile image is too large. Please use a smaller image.") : I18n.tr("Failed to set profile image");
        case "name":
        case "shell":
        case "lock":
            return I18n.commandFailed(tool, code);
        default:
            return I18n.commandFailed("pkexec", code);
        }
    }

    function saveDraft(key, callback) {
        if (busy) {
            _call(callback, _cancelled);
            return;
        }
        _setError(key, "");
        const plan = _buildPlan(key);
        const invalid = _validateDraft(key) ?? (plan.empty ? null : _planRefusal(plan));
        if (invalid) {
            _setError(key, invalid.message, invalid.field);
            _call(callback, {
                success: false,
                message: invalid.message,
                failedField: invalid.field
            });
            return;
        }
        const ownAvatar = isCurrentUser(key) && draftChanged(key, "avatar");
        if (plan.empty) {
            if (ownAvatar)
                PortalService.setProfileImage(draftValue(key, "avatar"));
            _call(callback, {
                success: true
            });
            return;
        }
        busy = true;
        const run = stagedPath => {
            plan.avatar.path = stagedPath;
            _runPrivileged(UsersSaveScript.buildArgs(plan), plan.setPassword ? draftValue(key, "password") + "\n" : "", (out, err, code) => {
                if (stagedPath)
                    _removeStagedAvatar(stagedPath.slice(0, stagedPath.lastIndexOf("/")));
                _finishSave(key, plan, ownAvatar, out, err, code, callback);
            });
        };
        if (plan.avatar.op === "set")
            _stageAvatar(draftValue(key, "avatar"), stagedPath => {
                if (stagedPath) {
                    run(stagedPath);
                    return;
                }
                busy = false;
                const message = _stepMessage("avatar", 1, false);
                _setError(key, message, "avatar");
                _call(callback, {
                    success: false,
                    message,
                    failedField: "avatar"
                });
            });
        else
            run("");
    }

    function _stageAvatar(source, onStaged) {
        Proc.runCommand(null, ["sh", "-c", _stageAvatarScript, "sh", source], (output, exitCode) => {
            const dir = (output || "").split("\n")[0];
            const valid = _stagedAvatarDirRegex.test(dir);
            if (exitCode === 0 && valid) {
                onStaged(dir + "/avatar");
                return;
            }
            log.warn("Failed to stage profile image, exit", exitCode);
            if (valid)
                _removeStagedAvatar(dir);
            onStaged("");
        }, 0);
    }

    function _removeStagedAvatar(dir) {
        if (_stagedAvatarDirRegex.test(dir))
            Proc.runCommand(null, ["rm", "-rf", "--", dir], null, 0);
    }

    // null when the prompt was dismissed.
    function _saveOutcome(out, err, code) {
        const result = UsersSaveScript.parseResult(out);
        if (code === 126 && result.done.length === 0 && !result.failed)
            return null;
        if (code !== 0)
            log.warn("User save failed, exit", code, (err || "").trim());
        const failedStep = code === 0 ? "" : (result.failed || "unknown");
        // Without a failed: line the script never ran (pkexec refused) or was cut off.
        let message = "";
        if (failedStep && result.failed) {
            const lines = (err || "").trim().split("\n");
            message = (result.failed !== "avatar" && lines[lines.length - 1].trim()) || _stepMessage(result.failed, result.code, result.sizeError);
        } else if (failedStep)
            message = (result.done.length === 0 && (err || "").trim()) || I18n.commandFailed("pkexec", code);
        return {
            done: result.done,
            failedStep,
            message
        };
    }

    // AccountsService rereads the shadow file a moment after it changes. A new
    // password on a locked account is locked again by the script.
    function _applyLockResult(target, plan, done) {
        if (done.indexOf("lock") >= 0 && isLockKnown(target))
            users = users.map(u => u.username === target ? Object.assign({}, u, {
                    locked: plan.lock !== "unlock"
                }) : u);
    }

    function _finishSave(key, plan, ownAvatar, out, err, code, callback) {
        const result = _saveOutcome(out, err, code);
        if (!result) {
            busy = false;
            _call(callback, _cancelled);
            return;
        }
        const failedStep = result.failedStep;
        const message = result.message;
        const creating = key === "";
        const created = creating && result.done.indexOf("create") >= 0 ? plan.username : "";
        const target = created || key;
        if (created) {
            const draft = Object.assign({}, drafts[""] || {});
            delete draft.username;
            discardDraft("");
            _storeDraft(created, failedStep ? draft : {});
            _setError(created, "");
        }
        if (result.done.indexOf("password") >= 0)
            _dropFields(target, ["password", "confirm"]);
        if (failedStep)
            _setError(target, message, _stepFields[failedStep] || "");
        else if (ownAvatar)
            PortalService.setProfileImage(draftValue(key, "avatar"));

        refresh(() => {
            busy = false;
            _applyLockResult(target, plan, result.done);
            let applied = [];
            result.done.forEach(step => applied = applied.concat(_doneFields[step] || []));
            _dropFields(target, applied);
            _call(callback, {
                success: !failedStep,
                cancelled: false,
                message: _emitChanges(plan, result),
                failedField: failedStep ? (_stepFields[failedStep] || "") : "",
                createdUsername: created
            });
        });
    }

    // Plugins listen for one operationCompleted per changed action.
    function _emitChanges(plan, result) {
        const done = result.done;
        let applied = "";
        const emit = (op, step, text) => {
            const ok = done.indexOf(step) >= 0;
            if (ok)
                applied = text;
            root.operationCompleted(op, plan.username, ok, ok ? text : result.message);
        };
        if (plan.mode === "edit" && plan.setPassword)
            emit("passwd", "password", I18n.tr("Password updated", "user management result"));
        if (plan.mode === "edit" || done.indexOf("create") >= 0) {
            if (plan.addGroups.indexOf(adminGroup) >= 0)
                emit("admin", "groups", I18n.tr("Granted administrator privileges", "user management result"));
            if (plan.removeGroups.indexOf(adminGroup) >= 0)
                emit("admin", "groups", I18n.tr("Removed administrator privileges", "user management result"));
            if (plan.addGroups.indexOf(greeterGroup) >= 0)
                emit("greeter", "groups", I18n.tr("Granted greeter login access", "user management result"));
            if (plan.removeGroups.indexOf(greeterGroup) >= 0)
                emit("greeter", "groups", I18n.tr("Removed greeter login access", "user management result"));
        }
        if (plan.mode !== "create")
            return result.failedStep ? result.message : (applied || result.message);
        const success = !result.failedStep;
        const message = success ? _createMessage(plan.addGroups.indexOf(adminGroup) >= 0, plan.addGroups.indexOf(greeterGroup) >= 0) : result.message;
        root.operationCompleted("create", plan.username, success, message);
        return message;
    }

    function deleteUser(name, keepHome, callback) {
        // The old deleteUser(name, callback) form is kept for plugins, can be removed in a future version.
        if (typeof keepHome === "function") {
            _deprecated("deleteUser", "Pass keepHome before the callback.");
            const legacy = keepHome;
            if (busy) {
                _emitLegacy("delete", name, false, I18n.tr("Please wait..."), legacy);
                return;
            }
            deleteUser(name, false, r => {
                if (r.cancelled)
                    _emitLegacy("delete", name, false, I18n.commandFailed("pkexec", 126), legacy);
                else
                    legacy(r.success, r.message);
            });
            return;
        }
        const fail = message => {
            _setError(name, message, "delete");
            root.operationCompleted("delete", name, false, message);
            _call(callback, {
                success: false,
                cancelled: false,
                message
            });
        };
        if (busy) {
            _call(callback, _cancelled);
            return;
        }
        if (!userExists(name) || !UsersSaveScript.isValidName(name)) {
            fail(I18n.tr("User not found"));
            return;
        }
        if (isCurrentUser(name)) {
            fail(I18n.tr("Cannot delete your own account", "user management error"));
            return;
        }
        if (!canDelete(name)) {
            fail(I18n.tr("Cannot delete the only administrator"));
            return;
        }
        _setError(name, "");
        busy = true;
        let command = isBSD ? ["pkexec", "pw", "userdel", "-n", name] : ["pkexec", "userdel"];
        if (keepHome !== true)
            command.push("-r");
        if (!isBSD)
            command = command.concat(["--", name]);
        _runCommand(command, "", (out, err, code) => {
            busy = false;
            if (code === 126) {
                _call(callback, _cancelled);
                return;
            }
            refresh();
            if (code !== 0) {
                fail((err || "").trim() || I18n.commandFailed(code === 127 ? "pkexec" : "userdel", code));
                return;
            }
            discardDraft(name);
            const message = I18n.tr("User deleted");
            root.operationCompleted("delete", name, true, message);
            _call(callback, {
                success: true,
                cancelled: false,
                message
            });
        });
    }

    // Kept for plugins, can be removed in a future version.
    function createUser(username, password, addToAdmin, addToGreeter, callback) {
        _deprecated("createUser", "Use setDraftValue and saveDraft instead.");
        let invalid = "";
        if (!isValidUsername(username))
            invalid = I18n.tr("Invalid username");
        else if (typeof password !== "string" || password === "")
            invalid = I18n.tr("Password cannot be empty");
        else if (userExists(username))
            invalid = I18n.tr("User already exists");
        else if (/[\n\r\0]/.test(password))
            invalid = _invalid("password").message;
        if (invalid) {
            _emitLegacy("create", username, false, invalid, callback);
            return;
        }
        const groups = [];
        if (addToAdmin === true)
            groups.push(adminGroup);
        if (addToGreeter === true)
            groups.push(greeterGroup);
        _runLegacy("create", _legacyPlan("create", username, {
            shell: defaultShell(),
            setPassword: true,
            addGroups: groups
        }), password, callback);
    }

    // Kept for plugins, can be removed in a future version.
    function setPassword(username, newPassword, callback) {
        _deprecated("setPassword", "Use setDraftValue and saveDraft instead.");
        let invalid = "";
        if (!isValidUsername(username) || !userExists(username))
            invalid = I18n.tr("User not found");
        else if (typeof newPassword !== "string" || newPassword === "")
            invalid = I18n.tr("Password cannot be empty");
        else if (/[\n\r\0]/.test(newPassword))
            invalid = _invalid("password").message;
        if (invalid) {
            _emitLegacy("passwd", username, false, invalid, callback);
            return;
        }
        _runLegacy("passwd", _legacyPlan("edit", username, {
            setPassword: true
        }), newPassword, callback);
    }

    // Kept for plugins, can be removed in a future version.
    function setAdmin(username, makeAdmin, callback) {
        _deprecated("setAdmin", "Use setDraftValue and saveDraft instead.");
        _runLegacyGroup("admin", adminGroup, username, makeAdmin === true, callback);
    }

    // Kept for plugins, can be removed in a future version.
    function setGreeterAccess(username, enable, callback) {
        _deprecated("setGreeterAccess", "Use setDraftValue and saveDraft instead.");
        _runLegacyGroup("greeter", greeterGroup, username, enable === true, callback);
    }

    function _runLegacyGroup(op, group, username, add, callback) {
        let invalid = "";
        if (!userExists(username))
            invalid = I18n.tr("User not found");
        else if (op === "admin" && !add && isOnlyAdmin(username))
            invalid = I18n.tr("Cannot remove the only administrator");
        if (invalid) {
            _emitLegacy(op, username, false, invalid, callback);
            return;
        }
        _runLegacy(op, _legacyPlan("edit", username, {
            addGroups: add ? [group] : [],
            removeGroups: add ? [] : [group]
        }), "", callback);
    }

    function _deprecated(name, advice) {
        if (_warnedDeprecated[name])
            return;
        _warnedDeprecated[name] = true;
        log.warn(`UsersService.${name} is deprecated and will be removed in a future release. ${advice}`);
    }

    function _emitLegacy(op, username, success, message, callback) {
        root.operationCompleted(op, username, success, message);
        if (typeof callback === "function")
            _call(() => callback(success, message));
    }

    function _legacyPlan(mode, username, changes) {
        return Object.assign({
            mode,
            username,
            gecos: null,
            shell: null,
            setPassword: false,
            lock: "keep",
            addGroups: [],
            removeGroups: [],
            avatar: {
                op: "keep",
                via: "accounts",
                path: ""
            }
        }, changes);
    }

    // Runs one change through the save script without touching drafts.
    function _runLegacy(op, plan, password, callback) {
        const refused = _planRefusal(plan);
        if (refused) {
            _emitLegacy(op, plan.username, false, refused.message, callback);
            return;
        }
        if (busy) {
            _emitLegacy(op, plan.username, false, I18n.tr("Please wait..."), callback);
            return;
        }
        busy = true;
        _runPrivileged(UsersSaveScript.buildArgs(plan), plan.setPassword ? password + "\n" : "", (out, err, code) => {
            const result = _saveOutcome(out, err, code);
            if (!result) {
                busy = false;
                _emitLegacy(op, plan.username, false, I18n.commandFailed("pkexec", 126), callback);
                return;
            }
            refresh(() => {
                busy = false;
                _applyLockResult(plan.username, plan, result.done);
                const message = _emitChanges(plan, result);
                if (typeof callback === "function")
                    _call(() => callback(!result.failedStep, message));
            });
        });
    }

    function _runPrivileged(args, input, onDone) {
        _runCommand(["pkexec", "/bin/sh", "-c", UsersSaveScript.script(isBSD), "sh"].concat(args), input, onDone);
    }

    // stdout is final before exited fires. A command that fails to start
    // never exits, so that case reports -1 when running drops.
    function _runCommand(command, input, onDone) {
        const proc = privilegedProcComp.createObject(root, {
            command,
            input,
            stdinEnabled: input !== "",
            callback: onDone
        });
        proc.running = true;
    }

    Component {
        id: privilegedProcComp
        Process {
            id: proc
            property string input: ""
            property var callback: null
            property bool begun: false
            running: false
            stdout: StdioCollector {}
            stderr: StdioCollector {}

            function finish(code) {
                const cb = callback;
                callback = null;
                input = "";
                Qt.callLater(() => proc.destroy());
                if (cb)
                    cb(stdout.text || "", stderr.text || "", code);
            }

            onStarted: {
                begun = true;
                if (input !== "") {
                    write(input);
                    input = "";
                    stdinEnabled = false;
                }
            }
            onExited: exitCode => finish(exitCode)
            onRunningChanged: {
                if (!running && !begun && callback)
                    finish(-1);
            }
        }
    }
}
