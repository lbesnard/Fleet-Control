# Fleet-Control

NixOS for the home servers, one flake, no Proxmox. Docker stacks stay in
[fleet-compose](https://github.com/lbesnard/fleet-compose); this repo only provides the host under them.
(The laptops are in [nixos_config](https://github.com/lbesnard/nixos_config). `ansible/` is the older
Debian laptop provisioning, see [ansible/README.md](ansible/README.md).)

| server | status |
|---|---|
| beefunk | config ready, not installed yet |
| brownfunk, evryfunk | later, see [ROADMAP.md](ROADMAP.md) |

```
flake.nix                    one entry per server
nixos/hosts/<name>/          disks, bootloader, hardware of one server
nixos/modules/base.nix       user, SSH, Tailscale, Docker
nixos/modules/data-disks.nix encrypted disks, unlocked after boot (unlock-disks.sh does the work)
nixos/modules/fleet-compose.nix  what ./fleet needs on the host
secrets/                     agenix secrets, and who can read them
```

## How a server boots

1. The system disk is not encrypted: the server boots, SSH and Tailscale come up. No disk can block this.
2. Docker starts. Containers that need a missing disk don't start (the mount checks in fleet-compose).
3. `data-disks.service` unlocks the disks with a key file, mounts them, then starts the waiting containers.
   A missing disk is retried, first every 15 s, then up to every 15 min.

By hand: `sudo unlock-disks`. It asks for the passphrase if the key file doesn't work.
Logs: `journalctl -u data-disks`.

It starts every *stopped* container that uses a data disk and has a restart policy, so one you stopped on
purpose comes back at boot, or at the next retry while a disk is missing. Use `docker update --restart no`
to keep one off.

The key file protects a disk that is lost, sold or sent for repair. It does **not** protect a stolen server:
the key is on its system disk. Tang (roadmap) fixes that.

## What is secret, and where it lives

| what | where |
|---|---|
| Disk ids, mount points | plain Nix in `nixos/hosts/`, not secret |
| LUKS passphrases | password manager only, never in git |
| LUKS key file | `/var/lib/fleet/luks.key`, generated on each server, never in git |
| fleet-compose vault password | `secrets/fleet-compose-vault-pass.age` |
| Service passwords (`.env`...) | still in fleet-compose's ansible-vault for now |

An `.age` file is encrypted to a list of public keys (`secrets/secrets.nix`): your SSH key, and the host key of
each server that needs it. There is no shared password to type, leak or guess.

## Installing beefunk

Use a **spare SSD** and keep the old one untouched: to go back, swap it in again.

**1. On the old beefunk, write down the LUKS UUIDs** and put them in `nixos/hosts/beefunk/default.nix`
as `/dev/disk/by-uuid/<UUID>`. The ids in there now are dock slots, not disks.

```sh
lsblk -o NAME,FSTYPE,UUID,MOUNTPOINT      # the UUID on the crypto_LUKS line, not the one inside it
systemctl list-units --type=service       # anything outside Docker you rely on? (NUT for the UPS? Cockpit?)
```

**2. Stop everything and shut down**: `docker compose stop` in the stack's folder, then power off.

**3. Install plain NixOS 26.11** on the spare SSD, with the data dock **unplugged**: UEFI, user `lbesnard`,
no encryption, and "No desktop" in the installer. Set a password: it is your way in from the console. Then
generate `hardware.nix` (do it before plugging in the old SSD):

```sh
nix-shell -p git --run 'git clone -b nixos-bare-metal https://github.com/lbesnard/Fleet-Control ~/Fleet-Control'
cd ~/Fleet-Control
./scripts/setup-hardware.sh
```

**4. Copy the state from the old SSD** (plugged in over USB, mounted read-only on `/mnt`), as root:

```sh
cp -a /mnt/etc/ssh/ssh_host_* /etc/ssh/                   # same host key: no SSH warnings
mkdir -p /var/lib/tailscale && cp -a /mnt/var/lib/tailscale/. /var/lib/tailscale/   # same Tailscale IP
cp -a /mnt/opt/docker_config /opt/                        # the data of every app
```

Never run the old and new SSD at the same time: they would share one Tailscale identity. If Tailscale rejects
the copied state, run `sudo tailscale up` and update the `100.x` addresses in fleet-compose.
Data in named Docker volumes, if any, is in `/mnt/var/lib/docker/volumes` and is not copied by this.

**5. Build and reboot**

```sh
sudo env NIX_CONFIG='experimental-features = nix-command flakes' \
  nixos-rebuild boot --flake "path:$PWD#beefunk"
sudo reboot
```

**6. Plug the dock in and enroll the key** (asks for your passphrase, which keeps working):

```sh
sudo unlock-disks --enroll
sudo unlock-disks
```

If the disks don't share one passphrase, enroll fails for the others: run it again with the next one.

**7. Start the stack** as usual: clone fleet-compose into `~/github_repo/`, `./install.sh`,
`docker compose up -d`.

**8. Reboot once more and touch nothing.** The disks and containers should come back by themselves.

### Optional: the fleet-compose password as an age secret

Without it, `install.sh` asks for the vault password once. To automate it, on a machine with your SSH key:

```sh
ssh-keyscan -t ed25519 beefunk.lan        # put the key in secrets/keys.nix
cd secrets && agenix -e fleet-compose-vault-pass.age
```

`git add` the new file, then rebuild.

## Day to day

```sh
fr                                        # rebuild and apply (same alias as the laptops)
fu                                        # same, with new versions; commit flake.lock afterwards
sudo nixos-rebuild switch --rollback      # undo
nixos-rebuild build --flake .#beefunk     # only check that it builds
```

The servers have no desktop: use SSH, or a screen and keyboard for the text console.

- A new server: a folder in `nixos/hosts/`, and its name in `hosts` in `flake.nix`.
- Ports published by Docker bypass the NixOS firewall. Bind them to an address
  (`192.168.8.214:3306:3306`) if they shouldn't be open to the whole LAN.
