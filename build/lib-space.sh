# Shared free-space check. Source it, then: check_space <GB needed for this step>
# WSL's own disk reports ~1 TB free because it is a growable virtual disk; the
# real limit is free space on Windows drive C:, where that virtual disk lives.
check_space() {
  local need=$1 host wsl
  host=$(df -BG --output=avail /mnt/c | tail -1 | tr -dc '0-9')
  wsl=$(df -BG --output=avail "${WORK:-$HOME}" | tail -1 | tr -dc '0-9')
  echo "Free space: Windows C: ${host} GB, WSL ${wsl} GB; this step needs ${need} GB (+10 GB margin on C:)"
  if (( host < need + 10 || wsl < need )); then
    echo "ERROR: not enough free space. Stopping before doing anything." >&2
    exit 1
  fi
}
