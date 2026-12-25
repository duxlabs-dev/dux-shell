pragma Singleton
pragma ComponentBehavior: Bound

import Quickshell

// The shell's VPNService as a sandboxed plugin sees it: what kind a VPN is, which the shell
// sends with each.
Singleton {
    function getVpnTypeFromProfile(profile) {
        return profile?.typeLabel || "VPN";
    }
}
