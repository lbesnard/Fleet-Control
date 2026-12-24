# Roadmap

## Now: beefunk
- [ ] Put the LUKS UUIDs in `nixos/hosts/beefunk/default.nix` (README step 1)
- [ ] Install on a spare SSD, run it for a month, keep the old SSD
- [ ] Check what ran on the old host outside Docker (NUT for the UPS, which `peanut` reads? Cockpit?)
- [ ] fleet-compose: `piwigo` and one `samba` mount don't have the disk guard yet

## Next: brownfunk
- [ ] fleet-compose: add the mount checks, brownfunk has none. Worth doing before any migration
- [ ] Retire WordPress 5 / PHP 7.4 (end of life), fix the Traefik docs that describe public access
- [ ] Its disks are a mix: 3 plain partitions, 1 LUKS partition, 1 whole-disk LUKS (`data-disks.nix` handles all three)

## Last: evryfunk
- [ ] Get a network KVM first: it is far away, and a machine that doesn't boot needs a console

## Tang: protect against a stolen server
The key file unlocks the disks for anyone who takes the whole server. With Tang they only unlock at home.
- [ ] One Raspberry Pi per site, hidden away from the server: Raspberry Pi OS Lite, `apt install tang`, fixed IP
- [ ] LAN only, not on Tailscale, or a stolen server could still reach it. Works without internet
- [ ] Bind each disk with `clevis luks bind`, try it before the key file in `unlock-disks.sh`
- [ ] Then remove the key file **and** its LUKS slot, or it changes nothing. Keep the passphrase

## Secrets
- [ ] Rotate the secrets that were managed by the old Ansible setup
- [ ] Delete `ansible/vars/vault.yml` and `ansible/vars/paths.yml` once every disk is in the new config
- [ ] Move fleet-compose to age, with one set of secrets per server

## Later
- [ ] Backups of `/opt/docker_config`, with one copy the servers can't delete
- [ ] fleet-compose: delete the `-nas` and `-media` stacks, they were for the Proxmox VMs
- [ ] `scripts/change-ip.sh` skips the single-host stacks unless `--legacy`. They are the real ones now
