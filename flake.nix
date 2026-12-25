{
  description = "Fleet-Control: NixOS servers (beefunk first, then brownfunk and evryfunk)";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.11";
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    { nixpkgs, agenix, ... }:
    let
      system = "x86_64-linux";
      # One entry per server. Each name needs a folder in nixos/hosts/.
      hosts = [ "beefunk" ];

      mkHost =
        host:
        nixpkgs.lib.nixosSystem {
          modules = [
            { nixpkgs.hostPlatform = system; }
            { networking.hostName = host; }
            agenix.nixosModules.default
            { environment.systemPackages = [ agenix.packages.${system}.default ]; }
            ./nixos/modules/base.nix
            ./nixos/modules/data-disks.nix
            ./nixos/modules/fleet-compose.nix
            ./nixos/hosts/${host}
          ];
        };
    in
    {
      nixosConfigurations = nixpkgs.lib.genAttrs hosts mkHost;
    };
}
