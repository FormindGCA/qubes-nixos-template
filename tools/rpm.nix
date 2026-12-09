{
  lib,
  fetchFromGitHub,
  nixpkgs,
  pkgs,
  nixosConfig,
  qubesVersion,
  # The image is built in a QEMU VM that requires the kvm system feature, so
  # Nix only builds it where KVM is available. Set this to false to build on
  # hosts without KVM, e.g. Qubes VMs: QEMU then falls back to (much slower)
  # software emulation. Hosts with KVM still use it either way.
  requireKvm ? true,
}: let
  version = "4.0.6";
  rootImg =
    if requireKvm
    then diskImage
    else lib.overrideDerivation diskImage (_: {requiredSystemFeatures = [];});
  diskImage = import "${nixpkgs}/nixos/lib/make-disk-image.nix" {
    inherit lib pkgs;
    config = nixosConfig.config;
    contents = [
      {
        source = ../examples/configuration.nix;
        target = "/etc/nixos/configuration.nix";
      }
      {
        source = ../examples/flake.nix;
        target = "/etc/nixos/flake.nix";
      }
    ];
    diskSize = 10240; # 10G
    partitionTableType = "hybrid";
    name = "root";
  };
in
  pkgs.stdenvNoCC.mkDerivation {
    name = "qubes-template-rpm";

    src = fetchFromGitHub {
      owner = "QubesOS";
      repo = "qubes-linux-template-builder";
      rev = "v${version}";
      hash = "sha256-ABfhqyg9PypuKWYe6yhEr99hxf7qWsYCwRyToGhPKZA=";
    };

    nativeBuildInputs = [
      pkgs.rpm
      pkgs.coreutils
      pkgs.gnutar
    ];

    dontConfigure = true;
    dontFixup = true;

    passthru.rootImage = rootImg;

    buildPhase = ''
      set -x

      mkdir -p qubeized_images/nixos
      ln -s ${rootImg}/nixos.img qubeized_images/nixos/root.img

      ln -s "appmenus_generic" appmenus
      cp template_generic.conf template.conf

      date +"%Y%m%d%H%M" > build_timestamp_nixos
      echo ${qubesVersion} > version

      substituteInPlace templates.spec --replace-fail qubeized_images "$(pwd)/qubeized_images"
      substituteInPlace templates.spec --replace-fail " appmenus" " $(pwd)/appmenus"
      substituteInPlace templates.spec --replace-fail " template.conf" " $(pwd)/template.conf"

      DIST=nixos ./build_template_rpm nixos
    '';

    installPhase = ''
      mkdir "$out/"
      mv rpm/noarch/*.rpm "$out/"
    '';
  }
