{
  description = "nixos templatevm configurations";

  inputs = {
    nixpkgs.url = "nixpkgs/nixos-unstable";
  };

  outputs = {
    self,
    nixpkgs,
    ...
  }: let
    lib = nixpkgs.lib;
    system = "x86_64-linux";
    # Set this to "release4.3" to build package sources from the Qubes 4.3 branch.
    # Leave null to keep the current pinned v<version> tags.
    qubesBranch = "release4.3";
    qubesPackages = final: prev: {
      qubes-core-qubesdb = prev.callPackage ./pkgs/qubes-core-qubesdb { rev = qubesBranch; };
      qubes-core-vchan-xen = prev.callPackage ./pkgs/qubes-core-vchan-xen { rev = qubesBranch; };
      qubes-core-qrexec = prev.callPackage ./pkgs/qubes-core-qrexec { rev = qubesBranch; };
      qubes-core-agent-linux = prev.callPackage ./pkgs/qubes-core-agent-linux { rev = qubesBranch; };
      qubes-linux-utils = prev.callPackage ./pkgs/qubes-linux-utils { rev = qubesBranch; };
      qubes-gui-common = prev.callPackage ./pkgs/qubes-gui-common { rev = qubesBranch; };
      qubes-gui-agent-linux = prev.callPackage ./pkgs/qubes-gui-agent-linux { rev = qubesBranch; };
      qubes-usb-proxy = prev.callPackage ./pkgs/qubes-usb-proxy { rev = qubesBranch; };
      qubes-video-companion = prev.callPackage ./pkgs/qubes-video-companion {};
      qubes-gpg-split = prev.callPackage ./pkgs/qubes-gpg-split {};
    };
    pkgs = import nixpkgs {
      inherit system;
      overlays = [qubesPackages];
    };
  in rec {
    checks.${system} = {
      home-skeleton = import ./tests/home-skeleton.nix { inherit pkgs; };
      # The default RPM keeps the kvm requirement; only rpmWithoutKvm drops it.
      rpm-kvm-feature =
        assert rpm.rootImage.requiredSystemFeatures == ["kvm"];
        assert rpmWithoutKvm.rootImage.requiredSystemFeatures == [];
          pkgs.runCommand "rpm-kvm-feature-check" {} "touch $out";
    };
    overlays.default = qubesPackages;
    nixosModules.default = {
      imports = [
        ./modules/qubes/core.nix
        ./modules/qubes/db.nix
        ./modules/qubes/gui.nix
        ./modules/qubes/gpg-split.nix
        ./modules/qubes/networking.nix
        ./modules/qubes/qrexec.nix
        ./modules/qubes/ssh-proxy.nix
        ./modules/qubes/sshd.nix
        ./modules/qubes/updates.nix
        ./modules/qubes/usb.nix
        ./modules/qubes/video-companion.nix
      ];
    };
    nixosProfiles.default = {
      imports = [
        ./profiles/qubes.nix
      ];
    };
    nixosConfigurations = {
      nixos =
        lib.nixosSystem
        {
          inherit pkgs system;
          modules = [
            self.nixosModules.default
            self.nixosProfiles.default
            ./examples/configuration.nix
          ];
        };
      iso = lib.nixosSystem {
        inherit system;
        specialArgs = {
          targetSystem = nixosConfigurations.nixos;
        };
        modules = [
          ./tools/iso.nix
        ];
      };
    };
    rpm = pkgs.callPackage ./tools/rpm.nix {
      inherit nixpkgs;
      qubesVersion = "4.3.0";
      nixosConfig = nixosConfigurations.nixos;
    };
    # For builders without KVM; see tools/rpm.nix.
    rpmWithoutKvm = rpm.override {requireKvm = false;};
    iso = nixosConfigurations.iso.config.system.build.isoImage;
    packages.x86_64-linux = pkgs;
  };
}
