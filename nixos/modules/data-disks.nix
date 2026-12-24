# Encrypted data disks, unlocked in the background AFTER boot with a key file on the system disk.
#
# They are deliberately not in fileSystems/crypttab: nothing in the boot sequence knows about them,
# so a missing, dead or locked disk can never block it. See unlock-disks.sh for what happens.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.fleet;
  settings = pkgs.writeText "data-disks.json" (
    builtins.toJSON {
      inherit (cfg) keyFile;
      disks = lib.mapAttrsToList (name: d: { inherit name; } // d) cfg.dataDisks;
    }
  );
  unlock-disks = pkgs.writeShellApplication {
    name = "unlock-disks";
    runtimeInputs = with pkgs; [
      config.virtualisation.docker.package
      coreutils
      cryptsetup
      e2fsprogs
      findutils
      jq
      util-linux
    ];
    text = ''
      SETTINGS=''${FLEET_DISKS:-${settings}}
      ${builtins.readFile ./unlock-disks.sh}
    '';
  };
in
{
  options.fleet = {
    keyFile = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/fleet/luks.key";
      description = "LUKS key file, created on the server by `unlock-disks --enroll`. Never in git.";
    };
    dataDisks = lib.mkOption {
      default = { };
      description = "Data disks, by device-mapper name. LUKS or a plain filesystem, both work.";
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            device = lib.mkOption { type = lib.types.str; };
            mountPoint = lib.mkOption { type = lib.types.str; };
            fsType = lib.mkOption {
              type = lib.types.str;
              default = "auto";
            };
            options = lib.mkOption {
              type = lib.types.str;
              default = "defaults,noatime";
            };
          };
        }
      );
    };
  };

  config = lib.mkIf (cfg.dataDisks != { }) {
    environment.systemPackages = [ unlock-disks ];

    systemd.services.data-disks = {
      description = "Unlock and mount the data disks, then start the containers that need them";
      wantedBy = [ "multi-user.target" ];
      wants = [ "docker.service" ];
      after = [ "docker.service" ];
      startLimitIntervalSec = 0; # keep retrying: a dock can be switched on hours later
      serviceConfig = {
        Type = "exec"; # don't make the boot or nixos-rebuild wait for it
        ExecStart = lib.getExe unlock-disks;
        Restart = "on-failure";
        RestartSec = 15;
        RestartSteps = 6;
        RestartMaxDelaySec = "15min";
      };
    };
  };
}
