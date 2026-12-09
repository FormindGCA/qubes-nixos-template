{ pkgs, installer }:
pkgs.runCommand "qubes-iso-installer-check" { } ''
  # Run the packaged installer with stubs for the disk tools, so the check
  # can see which destructive commands would run without touching a disk.
  mkdir stubs
  stub() {
    printf '#!${pkgs.runtimeShell}\n%s\n' "$2" > "stubs/$1"
    chmod +x "stubs/$1"
  }
  for cmd in parted mkfs.ext4 mkfs.vfat nixos-install reboot mkdir cp; do
    stub "$cmd" 'echo "$(basename "$0") $*" >> "$TEST_LOG"'
  done
  stub sleep 'true'
  # mount without arguments lists mounts: report none
  stub mount '[ "$#" -eq 0 ] || echo "mount $*" >> "$TEST_LOG"'
  stub lsblk 'if [ "$1" = -pln ]; then echo "$TEST_DISK disk"; else echo "$TEST_DISK 10G disk"; fi'

  cp ${installer}/bin/installer ./installer
  substituteInPlace ./installer --replace-fail 'export PATH="' "export PATH=\"$PWD/stubs:"
  chmod +x ./installer

  # run <case> <disk> [<input>]; without an input, stdin is at EOF
  run() {
    : > "$1.log"
    if [ "$#" -ge 3 ]; then
      printf '%s\n' "$3" | TEST_LOG="$PWD/$1.log" TEST_DISK="$2" ./installer > "$1.out" 2>&1
    else
      TEST_LOG="$PWD/$1.log" TEST_DISK="$2" ./installer < /dev/null > "$1.out" 2>&1
    fi
  }
  # refused <case>: the installer failed before any destructive command
  refused() {
    if [ -s "$1.log" ]; then
      cat "$1.out" "$1.log"; echo "FAIL: $1 modified the disk" >&2; exit 1
    fi
    grep -q 'Installation cancelled' "$1.out" || { cat "$1.out"; echo "FAIL: $1" >&2; exit 1; }
    echo "ok: $1"
  }

  ! run eof /dev/vda
  refused eof
  ! run empty /dev/vda ""
  refused empty
  ! run wrong-disk /dev/vda /dev/vdb
  refused wrong-disk
  ! run partial-path /dev/vda vda
  refused partial-path

  run confirmed /dev/vda /dev/vda || { cat confirmed.out; exit 1; }
  grep -q 'All data on /dev/vda will be erased' confirmed.out
  grep -q '^parted --script /dev/vda ' confirmed.log
  grep -q '^mkfs.ext4 .* /dev/vda3$' confirmed.log
  grep -q '^mkfs.vfat -n ESP /dev/vda1$' confirmed.log
  grep -q '^nixos-install ' confirmed.log
  echo "ok: confirmed"

  run nvme /dev/nvme0n1 /dev/nvme0n1 || { cat nvme.out; exit 1; }
  grep -q '^mkfs.ext4 .* /dev/nvme0n1p3$' nvme.log
  grep -q '^mkfs.vfat -n ESP /dev/nvme0n1p1$' nvme.log
  echo "ok: nvme partition names"

  touch "$out"
''
