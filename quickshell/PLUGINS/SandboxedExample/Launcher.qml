import QtQuick
import qs.Services

// A launcher provider in a sandbox: getItems and executeItem as for any launcher plugin.
Item {
    id: root

    property var pluginService: null

    signal itemsChanged

    readonly property var entries: [
        {
            name: "Copy the uptime",
            icon: "material:timer",
            comment: "Runs the 'uptime' grant and copies what it prints",
            action: "uptime"
        },
        {
            name: "Try something not granted",
            icon: "material:block",
            comment: "Asks for an exec grant the manifest does not have",
            action: "denied"
        }
    ]

    function getItems(query) {
        const needle = (query ?? "").toLowerCase();
        return entries.filter(entry => entry.name.toLowerCase().includes(needle));
    }

    function executeItem(item) {
        if (item?.action === "uptime") {
            PluginHost.exec("uptime", {}, (result, error) => {
                if (error) {
                    ToastService.showError(error);
                    return;
                }
                PluginHost.copy(result.stdout.trim(), () => ToastService.showInfo("Copied the uptime"));
            });
            return;
        }
        PluginHost.exec("shell", {
            command: "id"
        }, (result, error) => ToastService.showInfo(error ? "Refused: " + error : "This should not have run"));
    }
}
