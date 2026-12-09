{ pkgs }:
let
  agent = pkgs.qubes-core-agent-linux;
in
pkgs.runCommand "qubes-rootfs-resize-check" { } ''
  # Exercise the packaged resize check against fake /dev and /sys trees,
  # substituting only the block-device tools and the resize itself so the
  # check runs without root or a Qubes guest.
  fake="$PWD/fake"
  mkdir -p bin
  cat > bin/blockdev <<'EOF'
  #!${pkgs.runtimeShell}
  echo "$TEST_RO"
  EOF
  cat > bin/dumpe2fs <<'EOF'
  #!${pkgs.runtimeShell}
  echo "Block count:              $TEST_FS_BLOCKS"
  echo "Block size:               4096"
  EOF
  cat > bin/resize-rootfs <<EOF
  #!${pkgs.runtimeShell}
  touch "$PWD/resized"
  EOF
  chmod +x bin/*

  cp ${agent}/lib/qubes/init/resize-rootfs-if-needed.sh ./resize-rootfs-if-needed.sh
  substituteInPlace ./resize-rootfs-if-needed.sh \
    --replace-fail '${pkgs.util-linux}/bin/blockdev' "$PWD/bin/blockdev" \
    --replace-fail '${pkgs.e2fsprogs}/bin/dumpe2fs' "$PWD/bin/dumpe2fs" \
    --replace-fail '${agent}/lib/qubes/resize-rootfs' "$PWD/bin/resize-rootfs" \
    --replace-fail '[ -b ' '[ -e ' \
    --replace-fail '/dev/mapper/dmroot' "$fake/dev/mapper/dmroot" \
    --replace-fail '/dev/xvda' "$fake/dev/xvda" \
    --replace-fail '/sys/class/block' "$fake/sys/class/block"
  chmod +x ./resize-rootfs-if-needed.sh

  # Sizes are in 512-byte sectors. A filesystem filling its device up to a
  # 1 MiB tail must be treated as already resized.
  small=20971520
  large=41943040
  qubes_start=415744   # standard Qubes layout: root partition at 203 MiB
  nixos_start=526336   # NixOS hybrid image: root partition at 257 MiB

  # layout <disk sectors> <dmroot target> [<partition start>]
  layout() {
    rm -rf "$fake"
    mkdir -p "$fake/dev/mapper" "$fake/sys/class/block/xvda"
    touch "$fake/dev/xvda"
    echo "$1" > "$fake/sys/class/block/xvda/size"
    case "$2" in
      xvda[0-9]*)
        mkdir -p "$fake/sys/class/block/$2"
        touch "$fake/dev/$2"
        if [ -n "''${3:-}" ]; then
          echo "$3" > "$fake/sys/class/block/$2/start"
        fi
        ;;
    esac
    ln -s "../$2" "$fake/dev/mapper/dmroot"
  }

  # dm_layout <disk sectors> <slave>...
  dm_layout() {
    layout "$1" dm-0
    shift
    touch "$fake/dev/dm-0"
    mkdir -p "$fake/sys/class/block/dm-0/dm" "$fake/sys/class/block/dm-0/slaves"
    for slave in "$@"; do
      mkdir -p "$fake/sys/class/block/$slave"
      ln -s "../../$slave" "$fake/sys/class/block/dm-0/slaves/$slave"
    done
  }

  # expect <resize|skip> <case name> <filesystem sectors> [<read-only flag>]
  expect() {
    rm -f resized
    TEST_FS_BLOCKS=$(( $3 / 8 )) TEST_RO=''${4:-0} \
      ./resize-rootfs-if-needed.sh > "$2.log" 2>&1 || {
        cat "$2.log"; echo "FAIL: $2 exited non-zero" >&2; exit 1; }
    case "$1" in
      resize) test -e resized || { cat "$2.log"; echo "FAIL: $2 did not resize" >&2; exit 1; } ;;
      skip) test ! -e resized || { cat "$2.log"; echo "FAIL: $2 resized unexpectedly" >&2; exit 1; } ;;
    esac
    echo "ok: $2"
  }

  layout "$small" xvda3 "$qubes_start"
  expect skip qubes-layout-expanded $(( small - qubes_start - 2048 ))
  layout "$large" xvda3 "$qubes_start"
  expect resize qubes-layout-grown $(( small - qubes_start - 2048 ))

  # Regression: with the hardcoded 203 MiB offset, an expanded NixOS
  # filesystem looked 54 MiB too small and was resized on every boot.
  layout "$small" xvda3 "$nixos_start"
  expect skip nixos-hybrid-expanded $(( small - nixos_start - 2048 ))
  layout "$large" xvda3 "$nixos_start"
  expect resize nixos-hybrid-grown $(( small - nixos_start - 2048 ))

  layout "$small" xvda
  expect skip whole-disk-expanded "$small"
  layout "$large" xvda
  expect resize whole-disk-grown "$small"

  dm_layout "$small" xvda
  expect skip dm-linear-expanded "$small"
  dm_layout "$large" xvda
  expect resize dm-linear-grown "$small"

  # Device-mapper roots over anything but xvda are not handled by
  # resize-rootfs; never fall back to a zero offset for them.
  dm_layout "$large" xvda3 xvdc2
  expect skip dm-snapshot-of-partition $(( small - qubes_start - 2048 ))
  grep -q 'not a mapping of xvda' dm-snapshot-of-partition.log

  layout "$large" xvda3
  expect skip partition-without-start $(( small - nixos_start - 2048 ))
  grep -q 'cannot read start of xvda3' partition-without-start.log

  layout "$large" xvda3 "$nixos_start"
  expect skip read-only $(( small - nixos_start - 2048 )) 1
  grep -q 'read-only' read-only.log

  touch "$out"
''
