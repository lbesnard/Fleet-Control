# Shared by every server: user, SSH, Tailscale, Docker. No desktop.
{
  config,
  lib,
  pkgs,
  ...
}:
{
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };

  time.timeZone = lib.mkDefault "Europe/Oslo";
  i18n.defaultLocale = "en_US.UTF-8";

  # Not pihole: it runs in a container on this very machine, so Docker could not pull it at first.
  networking.nameservers = [
    "1.1.1.1"
    "9.9.9.9"
  ];

  # Ports published by Docker containers BYPASS this firewall. It only covers the host itself.
  networking.firewall.enable = true;

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };
  services.tailscale = {
    enable = true;
    openFirewall = true;
  };

  # uid/gid 1000 like the old Debian-style hosts: containers run as PUID/PGID 1000 and the files on
  # the data disks belong to it. NixOS would otherwise put the user in group 100 (users).
  users.groups.lbesnard.gid = 1000;
  users.users.lbesnard = {
    isNormalUser = true;
    uid = 1000;
    group = "lbesnard";
    extraGroups = [
      "wheel"
      "docker"
    ];
    openssh.authorizedKeys.keys = [ (import ../../secrets/keys.nix).lbesnard ];
    # The password is the one set in the installer; it is not managed here.
  };

  virtualisation.docker = {
    enable = true;
    autoPrune.enable = true;
  };
  boot.kernelModules = [
    "wireguard" # wg-easy
    "tun" # gluetun
  ];
  hardware.enableRedistributableFirmware = true; # iGPU, for jellyfin & co

  # Same names as on the laptops. The clone must be at ~/Fleet-Control.
  environment.shellAliases =
    let
      nh = "nh os switch --hostname ${config.networking.hostName}";
      repo = "/home/lbesnard/Fleet-Control";
    in
    {
      fr = "${nh} ${repo}"; # rebuild and apply
      fu = "${nh} --update ${repo}"; # same, with new versions: commit flake.lock afterwards
    };

  environment.systemPackages = with pkgs; [
    curl
    git
    htop
    ncdu
    nh
    smartmontools
    tmux
    vim
  ];
}
