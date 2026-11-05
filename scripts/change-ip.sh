#!/usr/bin/env bash
# Find / change a hard-coded IPv4 address in BOTH repos: Fleet-Control (terraform, ansible, docs)
# and fleet-compose (new <project>-nas / <project>-media stacks, incl. the encrypted .env files).
#
#   scripts/change-ip.sh --list                  every IP found, how many times, in which files
#   scripts/change-ip.sh OLD NEW                 dry run: show what would change
#   scripts/change-ip.sh OLD NEW --apply         do it (then re-encrypts the fleet-compose secrets)
#
# Options:
#   --only control|compose   only touch one repo
#   --legacy                 also touch the legacy single-host stacks (machines/{brownfunk,beefunk,evryfunk,evryfunknuc});
#                            skipped by default: they run on the old hosts and keep their own addresses
#   --compose DIR            fleet-compose checkout (default: $FLEET_COMPOSE_DIR or ../fleet-compose)
#
# Works for any address: a VM / LXC (`10.0.0.5`), a Tailscale IP (`100.x.y.z`), a gateway, a subnet base...
# Whole addresses only: 10.0.0.5 does not match 10.0.0.50. Nothing is committed.
set -euo pipefail

SELF=$(readlink -f "$0")
CONTROL=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
COMPOSE=${FLEET_COMPOSE_DIR:-$CONTROL/../fleet-compose}
ONLY=""; LEGACY=0; APPLY=0; LIST=0; args=()
while [ $# -gt 0 ]; do
  case "$1" in
    --list) LIST=1; shift ;;
    --apply) APPLY=1; shift ;;
    --legacy) LEGACY=1; shift ;;
    --only) ONLY=${2:?control|compose}; shift 2 ;;
    --compose) COMPOSE=${2:?dir}; shift 2 ;;
    -h|--help) sed -n '2,19p' "$0"; exit 0 ;;
    -*) echo "unknown option: $1" >&2; exit 2 ;;
    *) args+=("$1"); shift ;;
  esac
done
COMPOSE=$(cd "$COMPOSE" 2>/dev/null && pwd) || { echo "fleet-compose not found (use --compose DIR)" >&2; exit 1; }

OCTET='(?:25[0-5]|2[0-4]\d|1?\d?\d)'
IPRE="(?<![0-9.])($OCTET(?:\\.$OCTET){3})(?![0-9])"
valid_ip() { perl -e 'exit !($ARGV[0] =~ /^(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)$/)' "$1"; }

# files that can hold an address: tracked + untracked-not-ignored text files, minus vendored/generated noise
SKIP='(^|/)(apaxy|crowdsec|evandam\.conda|webarchitect609[^/]*|\.terraform)/|/homer(-lan)?/local/|package-lock\.json$|\.(png|ico|svg|jpg|gif|vault|tfstate|backup)$'
LEGACY_RE='^machines/(brownfunk|beefunk|evryfunk|evryfunknuc)/'
repo_files() { # $1 = repo root, $2 = control|compose ; prints absolute paths, NUL separated
  local root=$1 kind=$2
  { git -C "$root" ls-files -co --exclude-standard -z
    if [ "$kind" = compose ] && command -v yq >/dev/null; then  # plaintext copies of the vaulted secrets (gitignored)
      yq -r '.fleet_secrets | to_entries[] | .key as $m | .value[] | "machines/" + $m + "/" + .' "$root/secrets.yml" | tr '\n' '\0'
    fi; } |
  while IFS= read -r -d '' f; do
    [[ $f =~ $SKIP ]] && continue
    [ "$root/$f" = "$SELF" ] && continue
    [ "$LEGACY" = 0 ] && [ "$kind" = compose ] && [[ $f =~ $LEGACY_RE ]] && continue
    [ -f "$root/$f" ] && [ "$(stat -c %s "$root/$f")" -lt 3000000 ] && grep -Iq . "$root/$f" && printf '%s\0' "$root/$f"
  done | sort -zu
}
all_files() {
  [ "$ONLY" != compose ] && repo_files "$CONTROL" control
  [ "$ONLY" != control ] && repo_files "$COMPOSE" compose
  return 0
}
rel() { case $1 in "$COMPOSE"/*) printf 'fleet-compose/%s' "${1#"$COMPOSE"/}" ;; *) printf '%s' "${1#"$CONTROL"/}" ;; esac; }

if [ "$LIST" = 1 ]; then
  echo "count  address            where (repo-relative; noise like 127.*, 0.0.0.0, 255.*, 1.1.1.1, 8.8.* hidden)"
  all_files | xargs -0 perl -ne "while(/$IPRE/g){print \"\$1\\t\$ARGV\\n\"}" |
    grep -vE '^(0\.0\.0\.0|127\.|255\.|1\.1\.1\.1|8\.8\.)' |
    awk -F'\t' '{c[$1]++; if(!(($1 SUBSEP $2) in s)){s[$1,$2]=1; n[$1]++; if(n[$1]<=3) f[$1]=f[$1] " " $2}}
         END{for(i in c) printf "%5d  %-17s%s%s\n", c[i], i, f[i], (n[i]>3 ? sprintf("  (+%d more files)", n[i]-3) : "")}' |
    sort -k2,2V | while IFS= read -r line; do
      printf '%s\n' "$line" | sed -E "s#$CONTROL/##g; s#$COMPOSE/#fleet-compose:#g" | cut -c1-230
    done
  exit 0
fi

[ ${#args[@]} -eq 2 ] || { sed -n '2,19p' "$0" >&2; exit 2; }
OLD=${args[0]}; NEW=${args[1]}
valid_ip "$OLD" && valid_ip "$NEW" || { echo "OLD and NEW must be IPv4 addresses" >&2; exit 2; }
[ "$OLD" != "$NEW" ] || { echo "OLD and NEW are the same" >&2; exit 2; }

PAT="(?<![0-9.])\\Q$OLD\\E(?![0-9])"
hits=(); total=0
while IFS= read -r -d '' f; do
  n=$(perl -ne "\$c++ while /$PAT/g; END{print \$c+0}" "$f")
  [ "$n" -gt 0 ] || continue
  hits+=("$f"); total=$((total+n))
  printf '\n\033[1m%s\033[0m  (%s)\n' "$(rel "$f")" "$n"
  perl -ne "if (/$PAT/) { my \$o=\$_; (my \$x=\$o) =~ s/$PAT/$NEW/g; chomp \$o; chomp \$x; printf \"  %4d - %s\\n       + %s\\n\", \$., substr(\$o,0,150), substr(\$x,0,150); last if ++\$k>=4 }" "$f"
done < <(all_files)

echo
if [ ${#hits[@]} -eq 0 ]; then echo "no occurrence of $OLD (try --list, or --legacy)"; exit 0; fi
if grep -rIqF -- "$NEW" "${hits[@]}" 2>/dev/null; then echo "note: $NEW is already present in some of these files"; fi
echo "$total occurrence(s) in ${#hits[@]} file(s): $OLD -> $NEW"
[ "$APPLY" = 1 ] || { echo "dry run, nothing changed. Re-run with --apply."; exit 0; }

for f in "${hits[@]}"; do perl -pi -e "s/$PAT/$NEW/g" "$f"; done
echo "changed."

# fleet-compose secrets: only the plaintext copies were edited, re-encrypt what changed
if [ "$ONLY" != control ] && printf '%s\n' "${hits[@]}" | grep -q "^$COMPOSE/"; then
  # encrypt only rewrites a .vault when its plaintext differs from the vault content, so this is always safe
  (cd "$COMPOSE" && ./fleet encrypt all >/dev/null) && echo "fleet-compose: secrets re-encrypted where needed (.vault files updated)."
  # vaulted files for which no plaintext exists here could not be checked
  missing=$(cd "$COMPOSE" && yq -r '.fleet_secrets | to_entries[] | .key as $m | .value[] | "machines/" + $m + "/" + .' secrets.yml |
            while read -r p; do m=${p#machines/}; m=${m%%/*}; [ "$LEGACY" = 0 ] && [[ $p =~ $LEGACY_RE ]] && continue; [ -f "$p" ] || echo "  $p"; done)
  [ -z "$missing" ] || printf 'warning: vaulted secrets with no plaintext here were NOT checked (run ./fleet decrypt <machine> in fleet-compose, then re-run):\n%s\n' "$missing"
fi

echo
echo "next:"
printf '%s\n' "${hits[@]}" | grep -q "$CONTROL/terraform/" && echo "  - terraform: cd terraform/<project> && terraform apply   (new VM/LXC address; regenerates ansible/inventories/<project>.ini)"
printf '%s\n' "${hits[@]}" | grep -q "$COMPOSE/" && echo "  - fleet-compose: review with git diff, commit, push, then on the VMs: re-run ansible (or git pull && ./fleet decrypt, docker compose up -d)"
printf '%s\n' "${hits[@]}" | grep -q "$CONTROL/" && echo "  - Fleet-Control: git diff, commit, push"
exit 0
