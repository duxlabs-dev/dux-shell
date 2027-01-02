#!/usr/bin/env python3
import json
import re
import sys
from collections import Counter
from pathlib import Path

from extract_translations import STR_DQ, STR_SQ, TR_REAL_CONTEXT_PATTERNS, decode_string_literal
from settings_conditions import OPTION_ROWS, SHARED_PART, Conditions, fold

ABBREVIATIONS = {
    "on-screen displays": ["osd"],
    "on-screen display": ["osd"],
    "do not disturb": ["dnd"],
    "keyboard shortcuts": ["keybinds", "keybindings", "hotkeys", "bindings", "keys"],
    "notifications": ["notif", "notifs", "alerts"],
    "notification": ["notif", "alert"],
    "wallpaper": ["background", "bg", "image", "picture", "desktop"],
    "transparency": ["opacity", "alpha", "translucent", "transparent"],
    "visibility": ["visible", "hide", "show", "hidden", "autohide", "auto-hide"],
    "temperature": ["temp", "celsius", "fahrenheit"],
    "configuration": ["config", "configure", "setup"],
    "applications": ["apps", "programs"],
    "application": ["app", "program"],
    "animation": ["motion", "transition", "animate", "animations"],
    "typography": ["font", "fonts", "text", "typeface"],
    "workspaces": ["workspace", "desktops", "virtual"],
    "workspace": ["desktop", "virtual"],
    "bluetooth": ["bt"],
    "network": ["wifi", "wi-fi", "ethernet", "internet", "connection", "wireless"],
    "display": ["monitor", "screen", "output"],
    "displays": ["monitors", "screens", "outputs"],
    "brightness": ["bright", "dim", "backlight"],
    "volume": ["audio", "sound", "speaker", "loudness"],
    "battery": ["power", "charge", "charging"],
    "clock": ["time", "watch"],
    "calendar": ["date", "day", "month", "year"],
    "launcher": ["app drawer", "app menu", "start menu", "applications"],
    "dock": ["taskbar", "panel"],
    "bar": ["panel", "taskbar", "topbar", "statusbar"],
    "theme": ["appearance", "look", "style", "colors", "colour"],
    "color": ["colour", "hue", "tint"],
    "colors": ["colours", "palette"],
    "dark": ["night", "dark mode"],
    "light": ["day", "light mode"],
    "lock screen": ["lockscreen", "login", "security"],
    "power": ["shutdown", "reboot", "restart", "suspend", "hibernate", "sleep"],
    "idle": ["afk", "inactive", "timeout", "screensaver"],
    "gamma": ["color temperature", "night light", "blue light", "redshift"],
    "media player": ["mpris", "music", "audio", "playback"],
    "clipboard": ["copy", "paste", "cliphist", "history"],
    "screenshot": ["capture", "screen capture", "snip", "print screen"],
    "updater": ["updates", "upgrade", "packages"],
    "plugins": ["extensions", "addons", "widgets"],
    "spacing": ["gap", "gaps", "margin", "margins", "padding"],
    "corner": ["corners", "rounded", "radius", "round"],
    "matugen": ["dynamic", "wallpaper colors", "material"],
    "running apps": ["taskbar", "windows", "active", "open"],
    "weather": ["forecast", "temperature", "climate"],
    "sounds": ["audio", "effects", "sfx"],
    "printers": ["print", "cups", "printing"],
    "widgets": ["components", "modules"],
}

CATEGORY_KEYWORDS = {
    "Personalization": ["customize", "custom", "personal", "appearance"],
    "Date & time": ["clock", "date"],
    "Weather": ["forecast"],
    "Keyboard shortcuts": ["keys", "bindings", "hotkey"],
    "Bar": ["panel", "topbar", "statusbar"],
    "Applications": ["apps", "programs", "window", "rules", "matching", "floating"],
    "Dock": ["taskbar", "launcher bar"],
    "Network": ["connectivity", "online"],
    "System": ["os", "linux"],
    "Launcher": ["start", "menu", "drawer"],
    "Theme & colors": ["appearance", "look", "style", "scheme"],
    "Lock screen": ["security", "login", "password"],
    "Plugins": ["extend", "addon"],
    "About": ["info", "version", "credits", "help"],
    "Motion": ["animation"],
    "Sounds": ["audio", "sfx", "effects"],
    "Media player": ["music", "spotify", "mpris"],
    "Notifications": ["alerts", "messages", "toast"],
    "On-screen displays": ["osd", "indicator", "popup"],
    "Running apps": ["windows", "tasks", "active"],
    "System updater": ["packages", "upgrade"],
    "Power & sleep": ["shutdown", "suspend", "energy"],
    "Battery": ["history"],
    "Displays": ["monitor", "screen", "resolution"],
    "Desktop widgets": ["conky", "desktop clock"],
    "Audio": ["sound", "volume", "speaker", "microphone", "headphones", "pipewire"],
    "Locale": ["locale", "language", "country"],
    "Greeter": ["login", "greetd", "display manager"],
    "Multiplexers": ["tmux", "zellij", "terminal"],
    "Frame": ["window", "border", "decoration"],
    "Dank Island": ["island", "activities", "dynamic island"],
    "Default apps": ["browser", "terminal", "handlers", "mime"],
    "Users": ["accounts", "user", "profile"],
    "Autostart": ["startup", "launch", "boot"],
    "Profiles": ["setup", "preset", "snapshot"],
}

TAB_INDEX_MAP = {
    "DateTimeTab.qml": 1,
    "WeatherSettingsTab.qml": 56,
    "CalendarTab.qml": 97,
    "IslandClockTab.qml": 98,
    "KeybindsTab.qml": 2,
    "DBarTab.qml": 3,
    "WidgetsTab.qml": 22,
    "DDashTab.qml": 43,
    "WellbeingLimitsTab.qml": 87,
    "WellbeingBreaksTab.qml": 88,
    "WellbeingAlertsTab.qml": 89,
    "WellbeingStatsTab.qml": 90,
    "CompositorLayoutTab.qml": 37,
    "CompositorAnimationsTab.qml": 73,
    "CompositorIncludesTab.qml": 74,
    "WindowRulesTab.qml": 38,
    "DockGeneralTab.qml": 5,
    "DockWidgetsTab.qml": 57,
    "DockAppearanceTab.qml": 58,
    "DockAdvancedTab.qml": 59,
    "DBarAppearanceTab.qml": 6,
    "DDotTab.qml": 65,
    "NetworkStatusTab.qml": 7,
    "NetworkEthernetTab.qml": 39,
    "NetworkWifiTab.qml": 40,
    "NetworkHotspotTab.qml": 82,
    "NetworkVpnTab.qml": 41,
    "NetworkTailscaleTab.qml": 80,
    "NetworkCellularTab.qml": 47,
    "NetworkFirewallTab.qml": 92,
    "NetworkFirewallRuleTab.qml": 93,
    "PrinterTab.qml": 8,
    "LauncherTab.qml": 9,
    "ThemeColorsTab.qml": 10,
    "ThemeIconsTab.qml": 94,
    "ThemeCursorTab.qml": 95,
    "ThemeFontsTab.qml": 96,
    "ThemeAppsTab.qml": 50,
    "ThemeScheduleTab.qml": 51,
    "WallpaperCyclingTab.qml": 52,
    "WallpaperFoldersTab.qml": 71,
    "WallpaperFolderTab.qml": 72,
    "ShadowsTab.qml": 53,
    "BarWidgetTab.qml": 54,
    "LockScreenTab.qml": 11,
    "PluginsManageTab.qml": 28,
    "ProfilesTab.qml": 75,
    "ProfileEditTab.qml": 76,
    "ProfileInspectTab.qml": 77,
    "AboutTab.qml": 13,
    "MotionTab.qml": 14,
    "AccessibilityTab.qml": 86,
    "SoundsTab.qml": 15,
    "MediaPlayerTab.qml": 16,
    "NotificationRulesTab.qml": 55,
    "OSDTab.qml": 18,
    "RunningAppsTab.qml": 19,
    "SoftwareUpdatesTab.qml": 20,
    "ChangelogTab.qml": 66,
    "NetworkConnectionsTab.qml": 84,
    "NetworkConnectionTab.qml": 85,
    "NetworkWifiConnectTab.qml": 81,
    "NetworkTailscaleAddTab.qml": 83,
    "PowerSleepTab.qml": 21,
    "ClipboardTab.qml": 23,
    "ScreenshotTab.qml": 79,
    "DisplayConfigTab.qml": 24,
    "GammaControlTab.qml": 25,
    "DisplayWidgetsTab.qml": 26,
    "DesktopWidgetsTab.qml": 27,
    "DesktopWidgetTab.qml": 63,
    "DashSysmonCardTab.qml": 91,
    "AudioTab.qml": 29,
    "RegionTab.qml": 30,
    "GreeterTab.qml": 31,
    "MuxTab.qml": 32,
    "DefaultAppsTab.qml": 34,
    "UserAccountsTab.qml": 60,
    "CreateUserTab.qml": 61,
    "UserDetailTab.qml": 99,
    "GreeterAuthTab.qml": 62,
    "PaletteInjectTab.qml": 64,
    "AutoStartTab.qml": 36,
    "BatteryTab.qml": 42,
    "MouseTouchpadTab.qml": 44,
    "KeyboardTab.qml": 45,
    "Fcitx5Tab.qml": 68,
    "Fcitx5AddonTab.qml": 69,
    "GlobalShortcutsTab.qml": 78,
}

# Per-instance row files, indexed under the host page; the condition overrides their `visible:`.
PAGE_PART_FILES = {
    "DisplayConfig/OutputCard.qml": ("DisplayConfigTab.qml", "WlrOutputService.wlrOutputAvailable"),
    "DisplayConfig/NiriOutputSettings.qml": ("DisplayConfigTab.qml", "WlrOutputService.wlrOutputAvailable && CompositorService.isNiri"),
    "DisplayConfig/HyprlandOutputSettings.qml": ("DisplayConfigTab.qml", "WlrOutputService.wlrOutputAvailable && CompositorService.isHyprland"),
    "UserAccountForm.qml": ("CreateUserTab.qml", "PolkitService.polkitAvailable"),
}

# Rows of those files that not every display has
PART_ROW_CONDITIONS = {
    "displayOutputVrr": "CompositorService.isHyprland || WlrOutputService.outputs.some(output => output.adaptiveSyncSupported)",
    "displayOutputColorProfile": 'DMSService.capabilities.includes("gamma")',
    "displayOutputColorTemperature": 'DMSService.capabilities.includes("gamma")',
    "displayNiriDrmLease": 'NiriService.supports("output-drm-lease")',
    "displayNiriMaxBpc": 'Object.values(NiriService.outputs).some(output => "max_bpc" in output)',
}

# Whole pages that only work while a feature is on, though the sidebar does not gate them.
PAGE_CONDITIONS = {"IslandClockTab.qml": "(searchBar.selectedBarConfig?.enabled ?? false) && searchBar.selectedBarIsIsland"}

# Extra sidebar tabIndexes that reuse a file already in TAB_INDEX_MAP.
TAB_INDEX_ALIASES = {70}

# Pages that only work for a profile picked on the Profiles page, so search never opens them directly.
UNSEARCHABLE_TABS = {76, 77}

FILE_PAGE_MAP = {
    "WallpaperColorsTab.qml": "personalization",
    "ThemeSurfacesTab.qml": "theme_surfaces",
    "NotificationsTab.qml": "notifications",
    "DigitalWellbeingTab.qml": "wellbeing",
    "UserAccountsTab.qml": "user_accounts",
    "BarHubHeader.qml": "dankbar",
    "DockHubHeader.qml": "dock",
    "PluginsHubHeader.qml": "plugins",
}

# The Appearance page's rows stay findable by what the page holds, which its name no longer says
PAGE_TAGS = {"personalization": "wallpaper colors"}

# Cards and headers without a fixed title that share a page with others, so the page label alone would not tell them apart
CARD_LABELS = {"materialPresets": "Material", "barLayout": "Layout", "userProfile": "Profile"}

# A title that doesn't say on its own what it changes
GENERIC_LABEL = "Override"

TAB_META_DEFAULT = ("Settings", None)

# A word used in more places than this would list too much, so on those rows it only counts as context
SHARED_WORD_LIMIT = 5

# Rows match these by keyword, which would push their page down if it only had them as context
PAGE_KEYWORDS = {"Audio": ["speaker"]}

PLAIN_TR = rf"I18n\.tr\(\s*(?:{STR_DQ}|{STR_SQ})(?:\s*,\s*(?:{STR_DQ}|{STR_SQ}))?(?:\s*,\s*(?:true|false))?\s*\)"

SEARCHABLE_COMPONENTS = [
    "SettingsCard",
    "SettingsToggleRow",
    "SettingsDropdownRow",
    "SettingsButtonGroupRow",
    "SettingsSliderRow",
    "SettingsToggleCard",
    "SettingsToggleSliderRow",
    "SettingsSplitRow",
    "SettingsNavRow",
    "SettingsRow",
    "SettingsFieldRow",
    "ColorDropdownRow",
    "UserHeader",
]

STOPWORDS = {
    "the",
    "and",
    "for",
    "with",
    "from",
    "this",
    "that",
    "are",
    "was",
    "will",
    "can",
    "has",
    "have",
    "been",
    "when",
    "your",
    "use",
    "used",
    "using",
    "instead",
    "like",
    "such",
    "also",
    "only",
    "which",
    "each",
    "other",
    "some",
    "into",
    "than",
    "then",
    "them",
    "these",
    "those",
}


def alias_keywords(text):
    aliases = set()
    for term in sorted(ABBREVIATIONS, key=len, reverse=True):
        pattern = rf"\b{re.escape(term)}(?:e?s)?\b"
        if not re.search(pattern, text):
            continue
        aliases.update(ABBREVIATIONS[term])
        if " " in term or "-" in term:
            text = re.sub(pattern, " ", text)
    return aliases


def row_words(label, tags):
    return [*tags, *alias_keywords(label.lower())]


def page_words(page):
    phrase = PAGE_TAGS.get(page, "")
    return phrase.split() + sorted(alias_keywords(phrase))


def set_words(entry, keywords, context):
    def clean(words):
        return {w.lower() for w in words if len(w) > 1} - STOPWORDS

    entry["keywords"] = sorted(clean(keywords))
    rest = clean(context) - clean(keywords)
    if rest:
        entry["context"] = sorted(rest)


def demote_shared_words(entries):
    # A card counts once unless it is named like its page, or its rows for each compositor would crowd each other out
    places = {(word, entry["tabIndex"], entry.get("page"), entry.get("card") or entry["label"]) for entry in entries for word in entry["keywords"]}
    counts = Counter(word for word, *_ in places)
    for entry in entries:
        shared = {word for word in entry["keywords"] if counts[word] > SHARED_WORD_LIMIT}
        # A replaced label still finds its row on its own
        own = [entry.pop("replacedLabel")] if "replacedLabel" in entry else []
        if shared or own:
            set_words(entry, [*(set(entry["keywords"]) - shared), *own], [*shared, *entry.pop("context", [])])


def literal_args(value):
    """Extract literal and supported runtime .arg() values from a setting description."""
    call_tail = value.split("I18n.tr(", 1)[-1].split("I18n.tr(", 1)[0]
    args = []
    pattern = r"\.arg\(\s*(?:" + STR_DQ + "|" + STR_SQ + r"|(?P<dynamic>UsersService\.(?:adminGroup|greeterGroup)))?"
    for match in re.finditer(pattern, call_tail):
        if match.group(1) is not None:
            args.append(decode_string_literal(match.group(1), '"'))
        elif match.group(2) is not None:
            args.append(decode_string_literal(match.group(2), "'"))
        elif match.group("dynamic") is not None:
            service, prop = match.group("dynamic").split(".", 1)
            args.append({"service": service, "property": prop})
        else:
            args.append(None)
    return args


def extract_i18n_string(value):
    for literal, quote in ((STR_DQ, '"'), (STR_SQ, "'")):
        match = re.search(rf"I18n\.tr\(\s*{literal}", value) or re.fullmatch(literal, value.strip())
        if match and match.group(1):
            return decode_string_literal(match.group(1), quote)
    return None


def card_title(value, setting_key):
    if not value:
        return CARD_LABELS.get(setting_key)
    return extract_i18n_string(value) if re.fullmatch(PLAIN_TR, value) else None


def isolated_context(value):
    """The context of an I18n.tr() whose translation has its own slot."""
    for pattern, quote in TR_REAL_CONTEXT_PATTERNS:
        match = pattern.search(value or "")
        if match:
            return decode_string_literal(match.group(2), quote)
    return None


def is_status_notice(value):
    """A description with an empty branch only shows while some state holds; it is not searchable text."""
    return re.search(r"""\?\s*(""|'')\s*:|:\s*(""|'')\s*$""", value.strip()) is not None


def extract_tags(value):
    match = re.search(r"\[([^\]]+)\]", value)
    if not match:
        return []
    content = match.group(1)
    tags = re.findall(r'["\']([^"\']+)["\']', content)
    return tags


def parse_component_block(content, start_pos, component_name):
    brace_count = 0
    started = False
    block_start = start_pos

    for i in range(start_pos, len(content)):
        if content[i] == "{":
            if not started:
                block_start = i
                started = True
            brace_count += 1
        elif content[i] == "}":
            brace_count -= 1
            if started and brace_count == 0:
                return content[block_start : i + 1]
    return ""


def extract_property(block, prop_name):
    pattern = rf"\b{prop_name}\s*:\s*([^\n]+)"
    match = re.search(pattern, block)
    if match:
        return match.group(1).strip()
    return None


def own_scope(block):
    """The block with every nested component body removed, so a card without a title does not borrow one from its rows."""
    depth = 0
    kept = []
    for char in block:
        if char == "{":
            depth += 1
            if depth <= 1:
                kept.append(char)
            continue
        if char == "}":
            depth -= 1
            if depth <= 0:
                kept.append(char)
            continue
        if depth <= 1:
            kept.append(char)
    return "".join(kept)


CHILD_HEAD = re.compile(r"[A-Z]\w*\s*\{")


def child_blocks(block):
    children = []
    depth = 0
    i = 0
    while i < len(block):
        char = block[i]
        if char == "{":
            depth += 1
        elif char == "}":
            depth -= 1
        elif depth == 1:
            match = CHILD_HEAD.match(block, i)
            if match and (i == 0 or not (block[i - 1].isalnum() or block[i - 1] in "_.")):
                child = parse_component_block(block, i, None)
                children.append(child)
                i = block.index(child, i) + len(child)
                continue
        i += 1
    return children


def borrowed_description(block, setting_key):
    """First description among the nested rows that have no index entry of their own."""
    for child in child_blocks(block):
        own = own_scope(child)
        key = extract_property(own, "settingKey")
        if key and key.strip("\"'") != setting_key:
            continue
        found = extract_property(own, "description") or extract_property(own, "summary") or borrowed_description(child, setting_key)
        if found:
            return found
    return None


def load_wrapper_components(root_dir):
    widgets_dir = Path(root_dir) / "Modules" / "Settings" / "Widgets"
    wrappers = {}

    for qml_file in sorted(widgets_dir.glob("*.qml")):
        if qml_file.stem in SEARCHABLE_COMPONENTS or SHARED_PART.fullmatch(qml_file.stem):
            continue

        with open(qml_file, "r", encoding="utf-8") as f:
            content = f.read()

        root_match = re.search(r"^(\w+)\s*\{", content, re.MULTILINE)
        if not root_match or root_match.group(1) not in SEARCHABLE_COMPONENTS:
            continue

        own = own_scope(content[root_match.start():])
        wrappers[qml_file.stem] = {
            prop: extract_property(own, prop)
            for prop in ("settingKey", "title", "text", "description", "iconName", "tags")
        }

    return wrappers


def inline_shared_cards(root_dir, content):
    """Append each shared card or row set a page instantiates, nested ones too, with settingKeys rewritten to the page's keyPrefix."""
    widgets_dir = Path(root_dir) / "Modules" / "Settings" / "Widgets"
    for match in re.finditer(rf"\b({SHARED_PART.pattern})\s*\{{", content):
        card_file = widgets_dir / f"{match.group(1)}.qml"
        if not card_file.exists():
            continue
        instance = parse_component_block(content, match.start(), match.group(1))
        prefix_match = re.search(r'keyPrefix:\s*"(\w+)"', instance)
        prefix = prefix_match.group(1) if prefix_match else "island"
        card = inline_shared_cards(root_dir, card_file.read_text(encoding="utf-8"))
        content += "\n" + card.replace('settingKey: root.keyPrefix + "', f'settingKey: "{prefix}')
    return content


def local_components(content):
    """File-local `component Name: SettingsRow { ... }` declarations, indexed like wrapper files."""
    local = {}
    for match in re.finditer(r"^\s*component\s+(\w+)\s*:\s*(\w+)\s*\{", content, re.MULTILINE):
        if match.group(2) not in SEARCHABLE_COMPONENTS:
            continue
        own = own_scope(parse_component_block(content, match.start(), match.group(1)))
        local[match.group(1)] = {prop: extract_property(own, prop) for prop in ("settingKey", "title", "text", "description", "iconName", "tags")}
    return local


def find_settings_components(content, filename, wrappers, tab_meta, hub_meta, condition_of, part_file=None):
    """The entries of a page. condition_of gives the condition of a settingKey, "true" for a row that is always there."""
    results = []
    wrappers = {**wrappers, **local_components(content)}
    file_tab_index = TAB_INDEX_MAP.get(filename, -1)
    file_page = FILE_PAGE_MAP.get(filename)

    if file_tab_index == -1 and not file_page:
        return results

    card_titles = []
    starts = []

    for component in SEARCHABLE_COMPONENTS + sorted(wrappers):
        if component not in content:
            continue
        defaults = wrappers.get(component, {})
        pattern = rf"\b{component}\s*\{{"
        for match in re.finditer(pattern, content):
            block = parse_component_block(content, match.start(), component)
            if not block:
                continue
            block_end = content.index(block, match.start()) + len(block)

            own = own_scope(block)
            setting_key = extract_property(own, "settingKey") or defaults.get("settingKey")
            if setting_key:
                setting_key = setting_key.strip()
                if part_file and "?" in setting_key:
                    # Keys only the create-mode user form registers
                    conditional = re.fullmatch(r'root\.creating\s*\?\s*"(\w+)"\s*:\s*""', setting_key)
                    if not conditional:
                        sys.exit(f"{part_file}: unsupported conditional settingKey: {setting_key}")
                    setting_key = conditional.group(1)
                setting_key = setting_key.strip("\"'")

            if component in ("SettingsCard", "SettingsToggleCard"):
                raw = extract_property(own, "title")
                title = card_title(raw, setting_key)
                # A generic or changing title doesn't say what the rows belong to, so the outer card's title is used
                if component == "SettingsCard" or title not in (None, GENERIC_LABEL):
                    card_titles.append((match.start(), block_end, title, isolated_context(raw)))

            if not setting_key or not re.fullmatch(r"\w+", setting_key):
                continue

            tab_index = file_tab_index

            title_raw = extract_property(own, "title") or defaults.get("title")
            text_raw = extract_property(own, "text") or defaults.get("text")
            label = None
            label_context = None
            if title_raw:
                label = extract_i18n_string(title_raw)
                label_context = isolated_context(title_raw)
            if not label and text_raw:
                label = extract_i18n_string(text_raw)
            if not label and component in ("SettingsCard", "UserHeader"):
                label = CARD_LABELS.get(setting_key)
            if not label and component == "SettingsCard":
                page_label = hub_meta.get(file_page) if file_page else tab_meta.get(file_tab_index, TAB_META_DEFAULT)
                label = page_label[0]

            if not label:
                continue

            icon_raw = extract_property(own, "iconName") or defaults.get("iconName")
            icon = None
            if icon_raw:
                icon = icon_raw.strip("\"'")
                if icon.startswith("{") or "?" in icon:
                    icon = None

            tags_raw = extract_property(block, "tags") or defaults.get("tags")
            tags = []
            if tags_raw:
                tags = extract_tags(tags_raw)

            desc_raw = extract_property(own, "description") or extract_property(own, "summary") or defaults.get("description") or borrowed_description(block, setting_key)
            description = None
            description_args = []
            if desc_raw and not is_status_notice(desc_raw):
                description = extract_i18n_string(desc_raw)
                description_args = literal_args(desc_raw)

            replaced_label = None
            if label == GENERIC_LABEL and desc_raw and re.fullmatch(PLAIN_TR, desc_raw):
                replaced_label, label, description = label, description, None

            condition = condition_of(setting_key)
            # A shared part's row that this page switches off. Under the parts' own prefix the key is still a setting's name
            if condition == "false" and component != "SettingsCard" and not setting_key.startswith("island"):
                continue

            category, parent_label = hub_meta[file_page] if file_page else tab_meta.get(tab_index, TAB_META_DEFAULT)
            entry = {
                "section": setting_key,
                "label": label,
                "tabIndex": tab_index,
                "category": category,
            }
            set_words(entry, row_words(label, tags), page_words(file_page))

            if file_page:
                entry["page"] = file_page
            if parent_label:
                entry["parentLabel"] = parent_label
            if label_context:
                entry["labelContext"] = label_context
            if icon:
                entry["icon"] = icon
            if description:
                entry["description"] = description
            if description_args and None not in description_args:
                entry["descriptionArgs"] = description_args
            if condition != "true":
                entry["conditionKey"] = condition
            if replaced_label:
                entry["replacedLabel"] = replaced_label

            results.append(entry)
            starts.append(match.start())

    for position, entry in zip(starts, results):
        around = [(start, title, context) for start, end, title, context in card_titles if start < position < end]
        card, context = max(around)[1:] if around else (None, None)
        if card and card not in (entry["label"], entry["category"]):
            entry["card"] = card
            if context:
                entry["cardContext"] = context

    return results


def match_bracket(content, start, open_char, close_char):
    depth = 0
    for i in range(start, len(content)):
        if content[i] == open_char:
            depth += 1
        elif content[i] == close_char:
            depth -= 1
            if depth == 0:
                return i
    return -1


def split_objects(array_body):
    objects = []
    i = 0
    while i < len(array_body):
        if array_body[i] != "{":
            i += 1
            continue
        end = match_bracket(array_body, i, "{", "}")
        if end == -1:
            break
        objects.append(array_body[i : end + 1])
        i = end + 1
    return objects


def string_prop(block, name):
    match = re.search(rf'"{name}"\s*:\s*"([^"]*)"', block)
    return match.group(1) if match else None


def i18n_prop(block, name):
    match = re.search(rf'"{name}"\s*:\s*([^\n]+)', block)
    return extract_i18n_string(match.group(1)) if match else None


def single_i18n_prop(block, name):
    """A value built from several strings (a joined list, a ternary) has no one text to show."""
    match = re.search(rf'"{name}"\s*:\s*([^\n]+)', block)
    if not match:
        return None
    value = match.group(1).strip().rstrip(",")
    if not value.startswith("I18n.tr("):
        return None
    rest = value[match_bracket(value, len("I18n.tr"), "(", ")") + 1 :]
    if rest and not rest.startswith(".arg("):
        return None
    return extract_i18n_string(value)


def parse_structure_entry(block, parent=None):
    own = block
    children_raw = ""
    children_match = re.search(r'"children"\s*:\s*\[', block)
    if children_match:
        end = match_bracket(block, children_match.end() - 1, "[", "]")
        children_raw = block[children_match.end() : end]
        own = block[: children_match.start()] + block[end + 1 :]

    tab_index_match = re.search(r'"tabIndex"\s*:\s*(\d+)', own)
    label = i18n_prop(own, "text")
    entry = {
        "id": string_prop(own, "id"),
        "label": label,
        "runtimeLabel": label is None and re.search(r'"text"\s*:', own) is not None,
        "icon": string_prop(own, "icon"),
        "tabIndex": int(tab_index_match.group(1)) if tab_index_match else None,
        "hint": single_i18n_prop(own, "hint"),
        "separator": '"separator": true' in own,
        "dynamicTitle": '"titleFrom"' in own,
        "parentLabel": parent["label"] if parent else None,
        "own": own,
        "children": [],
    }
    entry["children"] = [parse_structure_entry(child, entry) for child in split_objects(children_raw)]
    return entry


def parse_structure(sidebar_file):
    with open(sidebar_file, "r", encoding="utf-8") as f:
        content = f.read()
    start = content.find("structure: [")
    if start == -1:
        return []
    array_start = content.index("[", start)
    array_end = match_bracket(content, array_start, "[", "]")
    return [parse_structure_entry(block) for block in split_objects(content[array_start + 1 : array_end])]


def flatten_leaves(entries):
    leaves = []
    for entry in entries:
        if entry["separator"]:
            continue
        if entry["tabIndex"] is not None:
            leaves.append(entry)
        leaves.extend(flatten_leaves(entry["children"]))
    return leaves


def leaf_category(leaf):
    if leaf["label"]:
        return leaf["label"], leaf["parentLabel"]
    return leaf["parentLabel"] or "Settings", None


def build_tab_meta(leaves):
    return {leaf["tabIndex"]: leaf_category(leaf) for leaf in leaves}


def hubs_of(entries):
    return [entry for entry in entries if entry["label"] and not entry["separator"] and (entry["children"] or entry["tabIndex"] is None)]


def build_hub_meta(hubs):
    return {hub["id"]: (hub["label"], None) for hub in hubs}


def generate_hub_entries(hubs):
    entries = []
    for hub in hubs:
        entry = {
            "section": f"_hub_{hub['id']}",
            "label": hub["label"],
            "tabIndex": hub["tabIndex"] if hub["tabIndex"] is not None else -1,
            "page": hub["id"],
            "category": hub["label"],
            "icon": hub["icon"],
        }
        context = CATEGORY_KEYWORDS.get(hub["label"], []) + page_words(hub["id"])
        set_words(entry, alias_keywords(hub["label"].lower()), context)
        if hub["hint"]:
            entry["description"] = hub["hint"]
        entries.append(entry)
    return entries


def needs_subject(leaf):
    """Whether the page shows one widget, folder, network or profile that another page picks. Search can't open it."""
    return leaf["dynamicTitle"] or leaf["tabIndex"] in UNSEARCHABLE_TABS or '"searchable": false' in leaf["own"]


def generate_tab_entries(leaves):
    entries = []
    for leaf in leaves:
        label = leaf["label"] or ""
        if leaf["children"] or needs_subject(leaf) or not (label or leaf["runtimeLabel"]):
            continue

        category, parent_label = leaf_category(leaf)
        entry = {
            "section": f"_tab_{leaf['tabIndex']}",
            "label": label,
            "tabIndex": leaf["tabIndex"],
            "category": category,
            "icon": leaf["icon"],
        }
        keywords = [*alias_keywords(label.lower()), *PAGE_KEYWORDS.get(label, [])]
        set_words(entry, keywords, CATEGORY_KEYWORDS.get(label, []))
        if parent_label:
            entry["parentLabel"] = parent_label
        if leaf["hint"]:
            entry["description"] = leaf["hint"]
        if leaf["runtimeLabel"]:
            entry["runtimeType"] = "pageLabel"
        entries.append(entry)

    return entries


def shared_option_rows(qml_file, cards, conditions):
    """Entries for the rows a page shares with bar widget options. They have no settingKey, so a result opens the card around them."""
    cards = {card["section"]: card for card in cards}
    entries = []
    for label, (condition, target) in conditions.of_options(qml_file, OPTION_LABEL_PATTERN, OPTION_ROWS).items():
        card = cards.get(target)
        if not card or condition == "false":
            continue
        entry = {
            "section": target + re.sub(r"\W", "", label.title()),
            "label": label,
            "tabIndex": card["tabIndex"],
            "category": card["category"],
            "keywords": [],
            "parentLabel": card.get("parentLabel"),
            "card": card["label"],
            "target": target,
        }
        if "labelContext" in card:
            entry["cardContext"] = card["labelContext"]
        if condition != "true":
            entry["conditionKey"] = condition
        entries.append(entry)
    return entries


def extract_settings_index(root_dir, tab_meta, hub_meta, conditions, subject_tabs):
    settings_dir = Path(root_dir) / "Modules" / "Settings"
    wrappers = load_wrapper_components(root_dir)
    all_entries = []
    seen_keys = set()

    for qml_file in sorted(settings_dir.glob("*.qml")):
        if qml_file.name not in TAB_INDEX_MAP and qml_file.name not in FILE_PAGE_MAP:
            continue
        # Its options are found through what they belong to
        if qml_file.name not in PAGE_CONDITIONS and TAB_INDEX_MAP.get(qml_file.name) in subject_tabs:
            continue

        with open(qml_file, "r", encoding="utf-8") as f:
            content = inline_shared_cards(root_dir, f.read())

        entries = find_settings_components(content, qml_file.name, wrappers, tab_meta, hub_meta, lambda key: fold(f"({PAGE_CONDITIONS.get(qml_file.name, 'true')}) && ({conditions.of_setting(qml_file, key)})"))
        entries += shared_option_rows(qml_file, entries, conditions)
        for entry in entries:
            key = entry["section"]
            if key not in seen_keys:
                seen_keys.add(key)
                all_entries.append(entry)

    for part_file, (host_file, condition) in PAGE_PART_FILES.items():
        content = (settings_dir / part_file).read_text(encoding="utf-8")
        for entry in find_settings_components(content, host_file, wrappers, tab_meta, hub_meta, lambda key: fold(f"({condition}) && ({PART_ROW_CONDITIONS.get(key, 'true')})"), part_file):
            if entry["section"] in seen_keys:
                continue
            seen_keys.add(entry["section"])
            all_entries.append(entry)

    if "windowRules" not in seen_keys:
        category, parent_label = tab_meta.get(38, TAB_META_DEFAULT)
        entry = {
            "section": "windowRules",
            "label": "Window Rules",
            "tabIndex": 38,
            "category": category,
            "parentLabel": parent_label,
            "icon": "select_window",
            "description": "Define compositor rules for window behavior",
        }
        set_words(entry, row_words("Window Rules", ["matching", "floating", "fullscreen", "opacity"]), [])
        all_entries.append(entry)

    # The island bar's widget list is a section on the Bar widgets page, not a card.
    if "islandHomeLayout" not in seen_keys:
        entry = {
            "section": "islandHomeLayout",
            "label": "Island widgets",
            "tabIndex": 22,
            "category": "Bar widgets",
            "icon": "view_in_ar",
            "conditionKey": conditions.of_setting(settings_dir / "WidgetsTab.qml", "islandHomeLayout"),
        }
        tags = ["home", "compact", "layout", "groups", "order", "activities", "media", "launcher", "weather", "battery", "volume", "brightness", "notifications", "clock"]
        set_words(entry, row_words("Island widgets", tags), [])
        all_entries.append(entry)

    for entry in all_entries:
        if entry.get("parentLabel") is None:
            entry.pop("parentLabel", None)

    demote_shared_words(all_entries)
    return all_entries


OPTION_LABEL_PATTERN = re.compile(r'\b(?:text|title):\s*I18n\.tr\("((?:[^"\\]|\\.)*)"')


def extract_bar_widget_option_labels(root_dir, conditions):
    options_dir = Path(root_dir) / "Modules" / "Settings" / "BarWidgetOptions"
    entries = []
    # The page itself holds the options every widget has
    for qml_file in [*sorted(options_dir.glob("*Options.qml")), options_dir.parent / "BarWidgetTab.qml"]:
        content = inline_shared_cards(root_dir, qml_file.read_text(encoding="utf-8"))
        condition_of = conditions.of_options(qml_file, OPTION_LABEL_PATTERN)
        labels = []
        for match in OPTION_LABEL_PATTERN.finditer(content):
            label = match.group(1)
            condition, target = condition_of[label]
            if not label or label in labels or condition == "false":
                continue
            labels.append(label)
            entry = {
                "section": f"barWidgetOption:{qml_file.name}:{len(labels)}",
                "label": label,
                "tabIndex": 22,
                "keywords": [],
                "runtimeType": "barWidgetOption",
                "optionFile": qml_file.name,
            }
            if target:
                entry["target"] = target
            if condition != "true":
                entry["conditionKey"] = condition
            entries.append(entry)
    return entries


def name_conditions(entries, conditions):
    """Name each condition after the first setting that has it. The entries keep the name, the conditions come back by name."""
    names = {}
    for entry in sorted(entries, key=lambda entry: entry.get("runtimeType") == "barWidgetOption"):
        condition = entry.get("conditionKey")
        if condition is None:
            continue
        # barWidgetOption:ClockOptions.qml:3 becomes clockOptions3
        name = re.sub(r"^barWidgetOption:|\.qml:", "", entry["section"])
        entry["conditionKey"] = names.setdefault(condition, name[0].lower() + name[1:])
        selects = conditions.selections(condition)
        if selects:
            entry["selects"] = "".join(sorted(selects))
    return {name: condition for condition, name in names.items()}


def validate(all_entries, leaves, hubs, sidebar_file, root_dir, conditions):
    errors = []
    settings_dir = root_dir / "Modules" / "Settings"
    hub_ids = {hub["id"] for hub in hubs}
    for hub in hubs:
        header = string_prop(hub["own"], "hubHeader")
        if header and not (settings_dir / f"{header}.qml").exists():
            errors.append(f"{hub['id']}: hubHeader '{header}' has no Modules/Settings/{header}.qml")
    for page in FILE_PAGE_MAP.values():
        if page not in hub_ids:
            errors.append(f"FILE_PAGE_MAP page '{page}' is not a hub")
    seen_ids = Counter()
    for hub in hubs:
        seen_ids[hub["id"]] += 1
        for alias in re.findall(r'"([^"]+)"', (re.search(r'"aliases"\s*:\s*\[([^\]]*)\]', hub["own"]) or [None, ""])[1]):
            seen_ids[alias] += 1
    for leaf in leaves:
        if leaf["children"]:
            continue
        seen_ids[leaf["id"]] += 1
    for page_id, count in seen_ids.items():
        if count > 1:
            errors.append(f"page id '{page_id}' is declared {count} times")
    for tab_index, count in Counter(leaf["tabIndex"] for leaf in leaves).items():
        if count > 1:
            errors.append(f"tabIndex {tab_index} is used by {count} pages")
    for tab_file in sorted(settings_dir.glob("*Tab.qml")):
        if tab_file.name not in TAB_INDEX_MAP and tab_file.name not in FILE_PAGE_MAP:
            errors.append(f"{tab_file.name} missing from TAB_INDEX_MAP")

    with open(sidebar_file, "r", encoding="utf-8") as f:
        sidebar_content = f.read()
    sidebar_tabs = {leaf["tabIndex"] for leaf in leaves}
    file_backed_tabs = {leaf["tabIndex"] for leaf in leaves if not leaf["children"]}
    mapped_tabs = set(TAB_INDEX_MAP.values()) | TAB_INDEX_ALIASES
    for tab_index in sorted(file_backed_tabs - mapped_tabs):
        errors.append(f"tabIndex {tab_index} in sidebar has no file in TAB_INDEX_MAP")
    with open(Path(__file__).parent / "en.json", "r", encoding="utf-8") as f:
        catalog_terms = {entry["term"] for entry in json.load(f)}
    known_labels = catalog_terms | set(re.findall(r'I18n\.tr\("([^"]+)"', sidebar_content))

    for entry in all_entries:
        page = entry.get("page")
        if page and page not in hub_ids:
            errors.append(f"{entry['section']}: page '{page}' is not a hub")
        if entry["tabIndex"] == -1 and not page:
            errors.append(f"{entry['section']}: tabIndex -1 without a page")
        if entry["tabIndex"] != -1 and entry["tabIndex"] not in sidebar_tabs:
            errors.append(f"{entry['section']}: tabIndex {entry['tabIndex']} not in sidebar")
        for field in ("category", "parentLabel"):
            value = entry.get(field)
            if value and value not in known_labels:
                errors.append(f"{entry['section']}: {field} '{value}' is not a catalog term")
        if entry.get("selects") not in (None, "bar", "dock", "widget"):
            errors.append(f"{entry['section']}: its condition reads more than one of bar, dock and widget")

    errors = sorted(set(errors)) + conditions.errors()
    if not errors:
        return
    for error in errors:
        print(f"error: {error}", file=sys.stderr)
    sys.exit(1)


def main():
    script_dir = Path(__file__).parent
    root_dir = script_dir.parent
    sidebar_file = root_dir / "Common" / "SettingsTabs.qml"

    print("Extracting settings search index...")
    structure = parse_structure(sidebar_file)
    leaves = flatten_leaves(structure)
    hubs = hubs_of(structure)
    tab_meta = build_tab_meta(leaves)
    hub_meta = build_hub_meta(hubs)
    conditions = Conditions(root_dir)
    subject_tabs = {leaf["tabIndex"] for leaf in leaves if needs_subject(leaf)}
    settings_entries = extract_settings_index(root_dir, tab_meta, hub_meta, conditions, subject_tabs)
    tab_entries = generate_tab_entries(leaves) + generate_hub_entries(hubs)

    option_entries = extract_bar_widget_option_labels(root_dir, conditions)

    all_entries = tab_entries + settings_entries + option_entries

    all_entries.sort(key=lambda x: (x["tabIndex"], x["label"], x["section"]))
    named_conditions = name_conditions(all_entries, conditions)
    validate(all_entries, leaves, hubs, sidebar_file, root_dir, conditions)

    output_path = script_dir / "settings_search_index.json"
    with open(output_path, "w", encoding="utf-8") as f:
        json.dump(all_entries, f, indent=2, ensure_ascii=False)
        f.write("\n")
    conditions_path = root_dir / "Services" / "SettingsSearchConditions.qml"
    conditions_path.write_text(conditions.qml(named_conditions), encoding="utf-8")

    print(f"Found {len(settings_entries)} searchable settings")
    print(f"Found {len(tab_entries)} tab entries")
    print(f"Found {len(option_entries)} bar widget option labels")
    print(f"Total: {len(all_entries)} entries")
    print(f"Conditions: {len(named_conditions)}")
    print(f"Output: {output_path}, {conditions_path}")


if __name__ == "__main__":
    main()
