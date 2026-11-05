# TODO:

## Set up HDD passthrough with LUKS2 onto the nas VM
```variables.tf```

```tf
variable "vm_fleet" {
  type = map(object({
    id         = number
    ip         = string
    cores      = number
    memory     = number
    disk_size  = number
    # Add this line for passthrough support
    passthrough_disks = optional(list(string), [])
  }))
  default = {
    "bf-nas" = { 
      id = 181, ip = "192.168.8.181", cores = 1, memory = 1024, disk_size = 10,
      passthrough_disks = [
        "/dev/disk/by-id/ata-ST8000VN004-ID1",
        "/dev/disk/by-id/ata-ST8000VN004-ID2",
        "/dev/disk/by-id/ata-ST8000VN004-ID3",
        "/dev/disk/by-id/ata-ST8000VN004-ID4"
      ]
    },
    # ... other nodes stay the same as they'll use the empty default []
  }
}
```

```main.tf```

```tf
resource "proxmox_vm_qemu" "proxmox_vm" {
  for_each = var.vm_fleet
  name     = each.key
  vmid     = each.value.id
  # ... existing config ...

  # Standard OS Disk
  disk {
    size    = "${each.value.disk_size}G"
    type    = "scsi"
    storage = var.datastore_id
  }

  # Dynamic Passthrough Disks
  # This loops through your list and assigns them to scsi1, scsi2, etc.
  dynamic "disk" {
    for_each = each.value.passthrough_disks
    content {
      type    = "scsi"
      storage = "local" # Proxmox requires a storage name, but the 'file' override points to the ID
      file    = disk.value
      size    = "1G" # Size is ignored for passthrough, but required by the provider
    }
  }
}
```

## 🧠 AI Thoughts

Provider Syntax: Since you are using proxmox_virtual_environment_vm, remember that the disk and cpu settings must be inside blocks, not flat arguments.

The SCSI Offset: In the dynamic block, I added ${disk.key + 1}. This is crucial because scsi0 is usually your OS disk. If you start passthrough at scsi0, you'll overwrite your boot drive path in the config.

LUKS Performance: Ensure cpu { type = "host" } is set; otherwise, your NAS will struggle with the encryption overhead.

# Setup CyberPower UPS on Proxmox host

## 🧠 AI Thoughts
* NUT vs. PVE: I recommend using NUT (Network UPS Tools). Install the driver on the Proxmox host to manage the USB connection.

* Automated Shutdown: You can configure Proxmox to trigger a graceful shutdown of all VMs via ssh or pve-manager commands once the battery hits 20%. This is safer than letting the VMs crash.

# Setup remote access
Currently Tailscale is on the ```*-net-01``` VM with subnet routing. If the VM is down, remote access is lost.

Solutions?:
- install tailscale or Proxmox host (don't like it)
- RPI 


## 🧠 AI Thoughts
* Subnet Router Failover: You’re right—if *-net-01 dies, you're locked out.
* High Availability: Since you have multiple nodes, you can run Tailscale on a second VM (e.g., the NAS) as a High Availability (HA) Subnet Router. Tailscale will automatically failover if one goes down.
* The RPi Option: A Raspberry Pi is the "gold standard" out-of-band management. If Proxmox itself hangs, you can still access the network to trigger a hardware reset via a smart plug or IPMI.
* AC power on in the bios should power on when the power is back on. 

# Setup Docker Volume + backups
* See Blog https://blog.gurucomputing.com.au/Homelabbing%20with%20Proxmox/Backing%20up%20Proxmox/

Old docker volumes should be "downloaded"/SCP'd from a different location on the first provisioning.
This is a chicken and egg thing. But each node could have a replica and be used for this?
 
## 🧠 AI Thoughts
* The Chicken & Egg: For the first run, Ansible can check if a volume is empty. If empty, it can rsync from a "Master Backup" (like an S3 bucket or your old laptop).
* Syncthing: Consider running Syncthing across your nodes. It can keep your /var/lib/docker/volumes/ (or specific data paths) in sync across nodes in real-time, making a "replica" node always ready to take over.
* Backups: Look into Restic or Borg. They handle deduplication beautifully for Docker volumes.


# Findings from the fleet-compose migration (Nov 2026)

Not done yet, in rough priority order.

## Before / while bringing the new VMs up
- [ ] `terraform apply` for brownfunk and beefunk: regenerates `inventories/*.ini` (the committed `brownfunk.ini` is stale: one old WD Elements disk) and adds `project_dir` to the `[lxcs]` group.
- [ ] Terraform: removing `bee-net` / `bf-net` from `vm_fleet` does not destroy existing net VMs (prevent_destroy); remove them by hand in Proxmox if they exist.
- [ ] Run `ansible-playbook --syntax-check` / `--check` on `setup_homelabs.yml`: the new tasks (`fleet_compose_sync`, `storage_setup` partition detection, no_log LUKS unlock, pihole on the media VM) have never been run.
- [ ] The VMs clone fleet-compose over ssh with the forwarded agent: it must be pushed first (it is).
- [ ] **Tailscale IPs in `pihole/etc-dnsmasq.d/02-custom.conf` are stale** (old hosts, e.g. `100.107.210.10`). Fix once the new machines exist and are on the tailnet; same for the cross-host `funkybeefunk` line in brownfunk's file.
- [ ] Old pihole local records (`*.brownfunk.lan`...) were stored in the old host's docker config, not in git. The new pihole starts empty, so brownfunk's `homer-lan` (41 links on `brownfunk.lan`) will not resolve by name. Decided to just use `*.funkybrownfunk.duckdns.org` / `*.funkybeefunk.duckdns.org`.
- [ ] Verify the beefunk dock ids are exactly as listed (done for beefunk: sda..sdd, whole-disk LUKS). brownfunk is a mix (3 plain partitions, 1 LUKS on partition, 1 whole-disk LUKS), handled by the partition check in `storage_setup.yml`, but untested.
- [ ] Brownfunk data to move/confirm: `games_nintendo_b` now points at `bfunk_12tb_1/games/emulation/Nintendo/`, check the folder exists (ansible creates missing export dirs, empty); `bfunk_4tb_1/self_improvement` holds a stray partial copy (`music_learning`, `sailing`).

## Jellyfin LXC
- [ ] Copy the old Jellyfin config/metadata (`bfunk_10tb_2/jellyfin`, beefunk equivalent) to `/opt/jellyfin/config` in the LXC, otherwise users/watch history/libraries start empty. Libraries are now `/data/movies` and `/data/shows`.
- [ ] NFS mount inside an **unprivileged** LXC usually fails (`mount=nfs` feature is not enough). If so: mount on the Proxmox host and bind-mount into the LXC, or make it privileged.
- [ ] `/dev/dri` permissions in an unprivileged LXC (gid mapping) for hardware transcoding.
- [ ] Once it works, delete the commented docker `jellyfin` block from the media composes (and the JELLYFIN stuff in `.env`).

## Storage / NFS
- [ ] NFS client options are `rw,soft,intr,bg,nfsvers=4.1` (`nfs_client_media.yml`). `soft` can corrupt writes on a timeout (nextcloud data!). Use `hard`; `intr` is a no-op.
- [ ] `Setup NFS` in the NAS play has `ignore_errors: yes`: a failed export is silent until a media mount fails.
- [ ] Scrutiny in the NAS VM: passthrough disks are virtual SCSI, SMART is probably not available. If so, run the scrutiny collector on the Proxmox host instead.
- [ ] Unmanic scratch is now `$DOCKER_CONFIG_PATH/unmanic_tmp` on the media VM's local disk (100 GB): check it is big enough, or give it a dedicated disk.
- [ ] Terraform `ignore_changes = [disk]` + `prevent_destroy`: adding a passthrough disk to an existing NAS VM will NOT be applied by terraform; add by hand (`qm set`) or recreate.
- [ ] Cleanup of `disk_configs.legacy` in `vars/vault.yml` (`beefunk_12tb_2`, `efunk_4tb_1`: not passed through by any terraform project).

## Backups
- [ ] rsync-server on the NAS used to expose `$DOCKER_CONFIG_PATH` (and navidrome's) for backup; removed because the docker configs now live on the media VM, not the NAS. Need a real backup for `/opt/docker_config` (restic/borg to the NAS, see "Setup Docker Volume + backups" above).

## Network
- [ ] The `*-net` VM no longer exists (pihole/traefik/wireguard/duckdns *and* the Tailscale subnet router run on the media VM). Decide for good where Tailscale lives: media VM (current), the Proxmox host, or an RPi / second HA router (see "Setup remote access" above). With it on the media VM, remote access is lost when that VM is down.
- [ ] `tasks/dotfiles.yml` clones with `become_user: {{ ansible_user }}` + `ignore_errors: yes`: sudo drops the forwarded ssh agent, so it can fail silently. Same fix as `fleet_compose_sync.yml` (run without become).

## Cleanup after the migration
- [ ] Remove the legacy single-host stacks from fleet-compose (`machines/brownfunk`, `machines/beefunk`) and their entries in `secrets.yml` / `vendor.yml` once the VMs are live.
- [ ] Delete `~/.config/fleet-control/vault-pass` if it was created only for the migration.

