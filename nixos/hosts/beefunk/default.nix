# beefunk: only what is specific to this machine. Everything shared is in ../../modules.
{
  imports = [ ./hardware.nix ];

  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 15;
  boot.loader.efi.canTouchEfiVariables = true;

  # LUKS on the whole disk. These ids name the *slot* in the USB dock, not the disk, so swapping
  # two disks would swap their mount points. Replace each with /dev/disk/by-uuid/<LUKS UUID>
  # (README, step 1) before the first boot.
  fleet.dataDisks = {
    beefunk_12tb_a = {
      device = "/dev/disk/by-id/usb-WDC_WD12_0EFBX-68B0EN0_152D00539000-0:0";
      mountPoint = "/media/lbesnard/beefunk_12tb_a";
    };
    beefunk_12tb_b = {
      device = "/dev/disk/by-id/usb-WDC_WD12_0EFBX-68B0EN0_152D00539000-0:1";
      mountPoint = "/media/lbesnard/beefunk_12tb_b";
    };
    beefunk_12tb_c = {
      device = "/dev/disk/by-id/usb-WDC_WD12_0EFBX-68B0EN0_152D00539000-0:2";
      mountPoint = "/media/lbesnard/beefunk_12tb_c";
    };
    beefunk_12tb_d = {
      device = "/dev/disk/by-id/usb-WDC_WD12_0EFBX-68B0EN0_152D00539000-0:3";
      mountPoint = "/media/lbesnard/beefunk_12tb_d";
    };
  };

  # The `nfs` container uses the host network, so unlike the others it needs firewall ports.
  # The laptops mount with NFSv3: portmapper, nfs, statd, mountd.
  # It also needs these modules loaded on the host. Don't enable NixOS' own NFS support here:
  # it starts rpcbind, which would take port 111 from the container.
  boot.kernelModules = [
    "nfs"
    "nfsd"
  ];
  networking.firewall = {
    allowedTCPPorts = [ 111 2049 32765 32767 ];
    allowedUDPPorts = [ 111 2049 32765 32767 ];
  };

  # The release this machine was first installed with. Never bump it on an existing install.
  system.stateVersion = "26.11";
}
