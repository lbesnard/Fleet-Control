# What fleet-compose needs on the host. The stacks themselves stay in that repo and are deployed as
# before (git pull, ./fleet decrypt, docker compose up -d); NixOS does not manage the containers.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  home = "/home/lbesnard";
  secret = ../../secrets/fleet-compose-vault-pass.age;
  hasSecret = builtins.pathExists secret;
in
{
  environment.systemPackages = [ pkgs.ansible ]; # ./fleet uses ansible-vault

  # Until the .age file exists, ./install.sh simply asks for the vault password.
  age.secrets = lib.mkIf hasSecret {
    fleet-compose-vault-pass = {
      file = secret;
      owner = "lbesnard";
      mode = "0400";
    };
  };

  systemd.tmpfiles.rules = [
    "d /opt/docker_config 0755 lbesnard lbesnard -"
    "d ${home}/.config 0755 lbesnard lbesnard -"
    "d ${home}/.config/fleet-compose 0700 lbesnard lbesnard -"
    "f ${home}/.config/fleet-compose/machine 0644 lbesnard lbesnard - ${config.networking.hostName}"
  ]
  ++ lib.optional hasSecret "L+ ${home}/.config/fleet-compose/vault-pass - - - - ${config.age.secrets.fleet-compose-vault-pass.path}";
}
