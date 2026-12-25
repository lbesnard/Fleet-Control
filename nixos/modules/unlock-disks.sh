# unlock-disks            unlock + mount every data disk, then start the containers that use them
# unlock-disks --enroll   create this server's key file and add it to every LUKS disk (once)
#
# Runs at boot (data-disks.service) and by hand. The key file is tried first; on a terminal it
# falls back to asking for the passphrase, once for all disks. Safe to run again at any time.
# $SETTINGS is set by data-disks.nix.

[ "$(id -u)" = 0 ] || { echo "run it with sudo" >&2; exit 1; }
exec 9>/run/unlock-disks.lock
flock 9

KEY=$(jq -r .keyFile "$SETTINGS")
PASS=""
FAILED=0
MOUNTED=() # mount points that are usable
MISSING=() # mount points that are not

# Never offers to ask when there is no terminal (at boot).
ask_pass() {
  [ -n "$PASS" ] && return 0
  [ -t 0 ] || return 1
  read -r -s -p "LUKS passphrase: " PASS
  echo
  [ -n "$PASS" ]
}

disks() { jq -r '.disks[] | [.name, .device, .mountPoint, .fsType, .options] | @tsv' "$SETTINGS"; }

enroll() {
  if [ ! -s "$KEY" ]; then
    install -d -m 700 "$(dirname "$KEY")"
    (umask 377 && head -c 64 /dev/urandom >"$KEY")
    echo "created $KEY"
  fi
  local name dev rest
  while IFS=$'\t' read -r -u 3 name dev rest; do
    if [ ! -e "$dev" ]; then
      echo "ERROR: $name: $dev not found" >&2
      FAILED=1
    elif ! cryptsetup isLuks "$dev"; then
      echo "$name: not LUKS, nothing to do"
    elif cryptsetup open --test-passphrase --key-file "$KEY" "$dev" 2>/dev/null; then
      echo "$name: key already enrolled"
    elif ask_pass && printf '%s' "$PASS" | cryptsetup luksAddKey --key-file=- "$dev" "$KEY"; then
      echo "$name: key added (your passphrase still works)"
    else
      echo "ERROR: $name: could not add the key" >&2
      FAILED=1
    fi
  done 3< <(disks)
}

# unlock NAME DEVICE: prints nothing, leaves the node to mount in $NODE
unlock() {
  local name=$1 dev=$2
  NODE=$dev
  cryptsetup isLuks "$dev" || return 0
  NODE=/dev/mapper/$name
  [ -e "$NODE" ] && return 0
  if [ -s "$KEY" ] && cryptsetup open --key-file "$KEY" "$dev" "$name" 2>/dev/null; then return 0; fi
  ask_pass || return 1
  printf '%s' "$PASS" | cryptsetup open --key-file=- "$dev" "$name"
}

mount_disk() {
  local name=$1 dev=$2 mp=$3 fs=$4 opts=$5
  if mountpoint -q "$mp"; then
    echo "$name: already mounted"
    return 0
  fi
  # Nothing may be written under the mount point while the disk is away: containers would start
  # on that empty folder. Make it immutable (this is the folder on the system disk, not the disk).
  mkdir -p "$mp"
  if [ -n "$(ls -A "$mp")" ]; then
    echo "WARNING: $mp has files in it on the system disk, hidden once mounted. Clean them up." >&2
  else
    chattr +i "$mp" 2>/dev/null || true
  fi
  [ -e "$dev" ] || { echo "ERROR: $name: $dev not found" >&2; return 1; }
  unlock "$name" "$dev" || { echo "ERROR: $name: could not unlock it" >&2; return 1; }
  mount -t "$fs" -o "$opts" "$NODE" "$mp" || { echo "ERROR: $name: could not mount it" >&2; return 1; }
  echo "$name: mounted on $mp"
}

# Is $1 one of the remaining arguments, or inside one?
under() {
  local path=$1 mp
  shift
  for mp in "$@"; do
    case $path in "$mp" | "$mp"/*) return 0 ;; esac
  done
  return 1
}

# Look only at containers that bind a data disk, have a restart policy, and whose disks are ALL
# mounted. Start the stopped ones. Restart the running ones that still see the empty folder from
# before the mount (their bind is on another device than the host's path).
containers() {
  docker info >/dev/null 2>&1 || { echo "docker is not running, containers left alone"; return 0; }
  local pass id cname running pid src dst uses blocked stale again
  for pass in 1 2 3; do # a container can depend on another one (network_mode: service:...)
    again=0
    while IFS=$'\t' read -r -u 4 id cname running pid; do
      uses=0 blocked=0 stale=0
      while IFS=$'\t' read -r -u 5 src dst; do
        if under "$src" "${MISSING[@]}"; then blocked=1; fi
        under "$src" "${MOUNTED[@]}" || continue
        uses=1
        if [ "$running" = true ] &&
          [ "$(stat -Lc %d "$src" 2>/dev/null)" != "$(stat -Lc %d "/proc/$pid/root$dst" 2>/dev/null)" ]; then
          stale=1
        fi
      done 5< <(docker inspect "$id" | jq -r '.[0].Mounts[] | select(.Type == "bind") | [.Source, .Destination] | join("\t")')
      if [ "$uses" = 0 ] || [ "$blocked" = 1 ]; then continue; fi
      if [ "$running" != true ]; then
        echo "starting $cname"
        docker start "$id" >/dev/null || again=1
      elif [ "$stale" = 1 ] && [ "$pass" = 1 ]; then
        echo "restarting $cname (it was looking at the empty folder)"
        docker restart "$id" >/dev/null || again=1
      fi
    done 4< <(docker ps -aq | xargs -r docker inspect | jq -r '.[]
      | select(.HostConfig.RestartPolicy.Name | IN("always", "unless-stopped"))
      | [.Id, .Name[1:], .State.Running, .State.Pid] | @tsv')
    [ "$again" = 1 ] || return 0
    sleep 5
  done
  echo "WARNING: some containers did not start, see docker ps -a" >&2
}

case "${1:-}" in
  --enroll) enroll ;;
  "")
    while IFS=$'\t' read -r -u 3 name dev mp fs opts; do
      if mount_disk "$name" "$dev" "$mp" "$fs" "$opts"; then
        MOUNTED+=("$mp")
      else
        MISSING+=("$mp")
        FAILED=1
      fi
    done 3< <(disks)
    containers
    ;;
  *) echo "usage: unlock-disks [--enroll]" >&2; exit 2 ;;
esac
exit "$FAILED"
