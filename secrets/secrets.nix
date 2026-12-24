# Which keys can decrypt which secret (agenix). Edit one with: cd secrets && agenix -e NAME.age
let
  keys = import ./keys.nix;
in
{
  "fleet-compose-vault-pass.age".publicKeys = [
    keys.lbesnard
    keys.beefunk
  ];
}
