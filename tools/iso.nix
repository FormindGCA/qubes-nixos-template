{
  config,
  pkgs,
  lib,
  modulesPath,
  targetSystem,
  ...
}: let
  # this installer is based on
  # https://gitlab.com/misuzu/nixos-unattended-install-iso
  # Copyright (c) 2024 misuzu
  # MIT License
  # and https://github.com/NixOS/nixpkgs/blob/master/nixos/lib/make-disk-image.nix
  # Copyright (c) 2003-2025 Eelco Dolstra and the Nixpkgs/NixOS contributors
  # MIT License
  label = "nixos";
  bootSize = "256M";
  blockSize = toString (4 * 1024); # ext4fs block size (not block device sector size)
  configuration = ../examples/configuration.nix;
  flake = ../examples/flake.nix;
  installer = pkgs.writeShellApplication {
    name = "installer";
    runtimeInputs = with pkgs; [
      dosfstools
      e2fsprogs
      gawk
      nixos-install-tools
      parted
      util-linux
      config.nix.package
    ];
    text = ''
      set -euo pipefail

      echo "Setting up disks..."
      DEVICE_MAIN=""
      for i in $(lsblk -pln -o NAME,TYPE | grep disk | awk '{ print $1 }'); do
        if [[ "$i" == "/dev/fd0" ]]; then
          echo "$i is a floppy, skipping..."
          continue
        fi
        if grep -ql "^$i" <(mount); then
          echo "$i is in use, skipping..."
        else
          DEVICE_MAIN="$i"
          break
        fi
      done
      if [[ -z "$DEVICE_MAIN" ]]; then
        echo "ERROR: No usable disk found on this machine!"
        exit 1
      fi

      # Nothing has been written yet. Show the target and require its exact
      # path before erasing it; a mismatch, empty input or EOF aborts.
      echo "Found installation target $DEVICE_MAIN:"
      lsblk -o NAME,SIZE,TYPE,FSTYPE,LABEL,MODEL "$DEVICE_MAIN" || true
      echo "WARNING: All data on $DEVICE_MAIN will be erased."
      if ! read -r -p "Type $DEVICE_MAIN to erase it and install NixOS: " confirmed_device; then
        echo
        echo "ERROR: Installation cancelled; no confirmation received."
        exit 1
      fi
      if [[ "$confirmed_device" != "$DEVICE_MAIN" ]]; then
        echo "ERROR: Installation cancelled; confirmation did not match $DEVICE_MAIN."
        exit 1
      fi
      echo "Erasing $DEVICE_MAIN..."

      # Partition names of disks ending in a digit (nvme0n1, loop0) use a
      # "p" separator.
      partition_path() {
        if [[ "$1" =~ [0-9]$ ]]; then
          printf '%sp%s\n' "$1" "$2"
        else
          printf '%s%s\n' "$1" "$2"
        fi
      }
      DEVICE_BOOT=$(partition_path "$DEVICE_MAIN" 1)
      DEVICE_ROOT=$(partition_path "$DEVICE_MAIN" 3)

      mebibyte=$(( 1024 * 1024 ))
      bootSize=$(( ( $(numfmt --from=iec '${bootSize}') / mebibyte + 1) * mebibyte ))
      bootSizeMiB=$(( bootSize / 1024 / 1024 ))MiB

      parted --script "$DEVICE_MAIN" -- \
          mklabel gpt \
          mkpart ESP fat32 8MiB $bootSizeMiB \
          set 1 boot on \
          align-check optimal 1 \
          mkpart no-fs 0 1024KiB \
          set 2 bios_grub on \
          mkpart primary ext4 $bootSizeMiB 100% \
          align-check optimal 3 \
          print

      mkfs.ext4 -b ${blockSize} -L ${label} "$DEVICE_ROOT"

      mkdir /mnt
      mount "$DEVICE_ROOT" /mnt

      mkdir -p /mnt/boot
      mkfs.vfat -n ESP "$DEVICE_BOOT"
      mount "$DEVICE_BOOT" /mnt/boot

      echo "Installing the system..."
      nixos-install --no-channel-copy --no-root-password --option substituters "" --system ${targetSystem.config.system.build.toplevel}

      mkdir -p /mnt/etc/nixos
      cp ${configuration} /mnt/etc/nixos/configuration.nix
      cp ${flake} /mnt/etc/nixos/flake.nix

      echo "Done! Rebooting..."
      sleep 3
      reboot
    '';
  };
in {
  imports = [
    (modulesPath + "/installer/cd-dvd/iso-image.nix")
    (modulesPath + "/profiles/all-hardware.nix")
  ];

  boot.kernelParams = ["systemd.unit=serial-getty.target"];

  console = {
    earlySetup = true;
    font = "ter-v16n";
    packages = [pkgs.terminus_font];
  };

  services.getty.autologinUser = "root";
  programs.bash.interactiveShellInit = ''
    if [[ "$(tty)" =~ /dev/(tty1)$ ]]; then
      # workaround for https://github.com/NixOS/nixpkgs/issues/219239
      systemctl restart systemd-vconsole-setup.service

      reset

      ${lib.getExe installer} || echo "ERROR: Installation failure!"
      sleep 3600
    fi
  '';

  isoImage.isoName = "${config.isoImage.isoBaseName}-${config.system.nixos.label}-${pkgs.stdenv.hostPlatform.system}.iso";
  isoImage.makeEfiBootable = true;
  isoImage.makeUsbBootable = true;
  isoImage.squashfsCompression = "zstd -Xcompression-level 15"; # xz takes forever

  # exposed for the installer check
  system.build.qubesInstaller = installer;
}
