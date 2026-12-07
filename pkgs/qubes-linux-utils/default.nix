{callPackage, rev ? null}:
callPackage ./generic.nix {
  version = "4.3.20";
  hash = "sha256-qvsc+rZsYFJMd+scMQJm7JXvGjPLhxOK9jGSeFX3Qr0=";
  inherit rev;
}
