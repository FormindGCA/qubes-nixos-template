{callPackage, rev ? null}:
callPackage ./generic.nix {
  version = "4.3.8";
  hash = "sha256-7iPvP+oCuQ8FR6dtTFiTdFuY5bEyJ3mBsqGicIdfPzU=";
  inherit rev;
}
