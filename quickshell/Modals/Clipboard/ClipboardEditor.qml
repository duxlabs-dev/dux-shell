pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import "ClipboardUtils.js" as ClipboardUtils

Item {
    id: root

    required property var modal
    property var keyController: null

    property var entry: null
    property string editorText: ""
    property bool textLoaded: false
    property bool loadFailed: false

    Timer {
        id: loadTimeoutTimer
        interval: Timing.timeoutShort
        repeat: false
        onTriggered: {
            if (!root.textLoaded) {
                root.loadFailed = true;
                ToastService.showError(I18n.tr("Failed to load clipboard entry", "clipboard editor: fetching the entry's full text failed"));
            }
        }
    }

    function releaseTextInputFocus() {
        if (editField) {
            editField.setFocus(false);
        }
    }

    function decodeEntryData(data) {
        return ClipboardUtils.decodeEntryData(data);
    }

    function fetchEntry(requestedId) {
        loadFailed = false;
        loadTimeoutTimer.restart();
        DMSService.sendRequest("clipboard.getEntry", {
            "id": requestedId
        }, function (response) {
            loadTimeoutTimer.stop();
            if (!root.entry || root.entry.id !== requestedId) {
                return;
            }
            if (response.error || !response.result) {
                root.loadFailed = true;
                ToastService.showError(I18n.tr("Failed to load clipboard entry", "clipboard editor: fetching the entry's full text failed"));
                if (!response.result) {
                    ClipboardService.refresh();
                }
                return;
            }
            const result = response.result;
            let fullText = "";
            if (result?.data) {
                fullText = root.decodeEntryData(result.data);
            } else {
                fullText = result?.preview ?? "";
            }

            if (!fullText || fullText.length === 0) {
                root.loadFailed = true;
                ToastService.showError(I18n.tr("Failed to load clipboard entry", "clipboard editor: fetching the entry's full text failed"));
                return;
            }
            root.loadFailed = false;
            root.textLoaded = true;
            root.editorText = fullText;
            if (editField) {
                if (fullText.length > 50000) {
                    Qt.callLater(function () {
                        if (editField) {
                            editField.text = fullText;
                            editField.cursorPosition = fullText.length;
                        }
                    });
                } else {
                    editField.text = fullText;
                    editField.cursorPosition = fullText.length;
                }
            }
        });
    }

    function setEntry(newEntry) {
        entry = newEntry;
        loadFailed = false;
        const hasFullText = typeof newEntry?.text === "string";
        textLoaded = !newEntry || !ClipboardService.canEditEntry(newEntry) || !(newEntry.id > 0) || hasFullText;
        editorText = newEntry?.text ?? newEntry?.preview ?? "";
        if (editField) {
            editField.text = editorText;
        }
        Qt.callLater(function () {
            if (editField) {
                editField.forceActiveFocus();
                editField.cursorPosition = editField.text.length;
            }
        });

        if (hasFullText || !newEntry || !ClipboardService.canEditEntry(newEntry) || !(newEntry.id > 0)) {
            loadTimeoutTimer.stop();
            return;
        }

        fetchEntry(newEntry.id);
    }

    function saveEntry(action) {
        const saveAction = action ?? "history";
        const entryId = root.entry?.id ?? 0;

        if (entryId > 0 && !root.textLoaded) {
            if (root.loadFailed) {
                ToastService.showError(I18n.tr("Failed to load clipboard entry", "clipboard editor: fetching the entry's full text failed"));
                root.fetchEntry(entryId);
            } else {
                ToastService.showWarning(I18n.tr("Loading full text, please wait...", "clipboard editor: save blocked while the entry's full text is still being fetched"));
            }
            return;
        }

        loadTimeoutTimer.stop();

        const onComplete = function () {
            if (saveAction === "history") {
                modal.mode = "history";
                Qt.callLater(function () {
                    ClipboardService.reset();
                    ClipboardService.refresh();
                    if (keyController) {
                        keyController.reset();
                    }
                });
                return;
            }
            if (saveAction === "close") {
                modal.hide();
                return;
            }
            if (saveAction === "paste") {
                ClipboardService.pasteClipboard(modal.hide);
            }
        };

        if (entryId > 0) {
            ClipboardService.editEntry(root.entry, root.editorText, function (response) {
                if (response.error) {
                    ToastService.showError(I18n.tr("Failed to update clipboard"));
                    return;
                }
                onComplete();
            });
            return;
        }

        DMSService.sendRequest("clipboard.copy", {
            "text": root.editorText
        }, function (response) {
            if (response.error) {
                ToastService.showError(I18n.tr("Failed to update clipboard"));
                return;
            }
            onComplete();
        });
    }

    function positionSaveMenu() {
        const pos = saveButton.mapToItem(Overlay.overlay, 0, 0);
        const popupW = saveMenu.width;
        const popupH = saveMenu.height;
        const overlayW = Overlay.overlay.width;
        const below = pos.y + saveButton.height + Theme.spacingXS;
        const y = below + popupH > Overlay.overlay.height ? pos.y - popupH - Theme.spacingXS : below;
        const x = pos.x + (saveButton.width - popupW) / 2;

        saveMenu.x = Math.max(Theme.spacingS, Math.min(x, overlayW - popupW - Theme.spacingS));
        saveMenu.y = Math.max(Theme.spacingS, y);
    }

    function toggleSaveMenu() {
        if (saveMenu.visible) {
            saveMenu.close();
            return;
        }
        saveMenu.open();
        positionSaveMenu();
        Qt.callLater(positionSaveMenu);
    }

    Shortcut {
        sequences: ["Escape"]
        enabled: modal.mode === "editor"
        onActivated: modal.mode = "history"
    }

    Column {
        anchors.fill: parent
        anchors.margins: PopoutMetrics.contentPadding
        spacing: PopoutMetrics.contentGap

        Item {
            id: editorHeader
            width: parent.width
            height: ClipboardConstants.headerHeight

            DActionButton {
                iconName: "arrow_back"
                Accessible.name: I18n.tr("Back")
                iconSize: Theme.iconSize - 4
                iconColor: Theme.surfaceText
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                onClicked: modal.mode = "history"
            }

            StyledText {
                text: I18n.tr("Edit Clipboard")
                font.pixelSize: Theme.fontSizeLarge
                color: Theme.surfaceText
                font.weight: Theme.fontWeightMedium
                anchors.centerIn: parent
            }

            DActionButton {
                iconName: "close"
                Accessible.name: I18n.tr("Close")
                iconSize: Theme.iconSize - 4
                iconColor: Theme.surfaceText
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                onClicked: modal.mode = "history"
            }
        }

        DTextEdit {
            id: editField
            width: parent.width
            height: Math.max(Theme.fontSizeMedium * 8, parent.height - editorHeader.height - editorActions.height - PopoutMetrics.contentGap * 2)
            leftIconName: "edit"
            placeholderText: I18n.tr("Edit clipboard text")
            backgroundColor: Theme.floatingWindowFieldColor
            normalBorderColor: Theme.outlineMedium
            focusedBorderColor: Theme.primary
            keyForwardTargets: [editorKeyHandler]

            onTextEdited: root.editorText = text

            Item {
                id: editorKeyHandler

                Keys.onPressed: function (event) {
                    const hasCtrl = (event.modifiers & Qt.ControlModifier) !== 0;
                    const hasShift = (event.modifiers & Qt.ShiftModifier) !== 0;

                    if (hasCtrl && event.key === Qt.Key_S) {
                        root.saveEntry(hasShift ? "close" : "history");
                        event.accepted = true;
                        return;
                    }
                    if (hasCtrl && hasShift && event.key === Qt.Key_V) {
                        root.saveEntry("paste");
                        event.accepted = true;
                        return;
                    }
                }
            }
        }

        RowLayout {
            id: editorActions
            width: parent.width
            spacing: Theme.spacingS

            Item {
                Layout.fillWidth: true
            }

            DButton {
                id: cancelButton
                text: I18n.tr("Cancel")
                backgroundColor: Theme.chipSurface
                textColor: Theme.surfaceText
                onClicked: modal.mode = "history"
            }

            RowLayout {
                id: saveButton
                spacing: Theme.spacingS
                opacity: root.textLoaded ? 1 : 0.6

                DButton {
                    text: I18n.tr("Save")
                    onClicked: root.saveEntry("history")
                }

                DIconButton {
                    variant: "filled"
                    iconName: saveMenu.visible ? "expand_less" : "expand_more"
                    tooltipText: I18n.tr("Save")
                    onClicked: root.toggleSaveMenu()
                }
            }
        }

        DMenu {
            id: saveMenu
            parent: root.Overlay.overlay

            DMenuItem {
                iconName: "save"
                text: I18n.tr("Save")
                onClicked: {
                    saveMenu.close();
                    root.saveEntry("history");
                }
            }

            DMenuItem {
                iconName: "close"
                text: I18n.tr("Save and close")
                onClicked: {
                    saveMenu.close();
                    root.saveEntry("close");
                }
            }

            DMenuItem {
                iconName: "content_paste"
                text: I18n.tr("Save and paste")
                enabled: modal.pasteAvailable
                onClicked: {
                    saveMenu.close();
                    root.saveEntry("paste");
                }
            }
        }
    }
}
