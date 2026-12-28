{
  self,
  pkgs,
  ...
}:
pkgs.testers.runNixOSTest {
  name = "dms-nixos-module";

  nodes.machine = {
    imports = [
      self.nixosModules.dank-material-shell
    ];

    users.users.danklinux = {
      isNormalUser = true;
      extraGroups = [ "wheel" ];
    };

    programs.dank-material-shell = {
      enable = true;
      systemd.enable = true;
      lockscreen.securityKey.enable = true;
      lockscreen.faceAuth = {
        enable = true;
        # Stand-in face provider: only the generated service wiring is asserted.
        package = pkgs.pam_u2f;
        module = "pam_u2f.so";
      };
      plugins = {
        TestPlugin = {
          src = pkgs.emptyDirectory;
        };
      };
    };

    system.stateVersion = "25.11";
  };

  testScript = ''
    import json

    machine.wait_for_unit("multi-user.target")

    machine.succeed("command -v dms")
    machine.succeed("su -- danklinux -c 'dms --help >/dev/null'")
    machine.succeed("test -d /etc/xdg/quickshell/dms-plugins")
    machine.succeed("test -f /run/current-system/sw/lib/systemd/user/dms.service")
    machine.succeed("grep -q 'lib/security/pam_u2f.so cue' /etc/pam.d/dankshell-u2f")
    machine.succeed("grep -q 'lib/security/pam_u2f.so' /etc/pam.d/dankshell-face")

    payload = json.loads(machine.succeed("su -- danklinux -c 'dms doctor --json'"))
    t.assertIn("summary", payload)
    t.assertIsInstance(payload.get("results"), list)
  '';
}
