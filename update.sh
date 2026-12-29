#!/usr/bin/env nix
#!nix shell nixpkgs#gnused nixpkgs#curl nixpkgs#jq nixpkgs#nix --command bash
set -euo pipefail

qubesVersion="${1:-${QUBES_VERSION:-4.3}}"
qubesVersionRegex="${qubesVersion//./[.]}"
qubesOldVersion="${1:-${QUBES_OLD_VERSION:-4.2}}"
qubesOldVersionRegex="${qubesOldVersion//./[.]}"
usbProxyMajorVersion="${USB_PROXY_MAJOR_VERSION:-${qubesVersion}}"
# Set QUBES_BRANCH to an empty value to update hashes for the selected tags.
qubesBranch="${QUBES_BRANCH-release${qubesVersion}}"

latest_tag() {
  local version_regex="$1"
  local repository="$2"
  local endpoint latest

  # Some Qubes repositories publish tags but no GitHub releases.
  for endpoint in releases tags; do
    latest="$(curl --fail --silent --show-error \
      "https://api.github.com/repos/QubesOS/${repository}/${endpoint}?per_page=100" \
      | jq -r --arg pattern "^${version_regex}$" \
          '.[] | select(.draft != true and .prerelease != true)
           | .tag_name // .name | select(test($pattern))' \
      | sort -V | tail -n 1)" || return 1
    if [[ -n "$latest" ]]; then
      printf '%s\n' "$latest"
      return
    fi
  done
  printf 'no matching tag found for %s in %s\n' "$version_regex" "$repository" >&2
  return 1
}

source_hash() {
  local repository="$1"
  local ref="$2"

  nix store prefetch-file --unpack --json \
    "https://github.com/QubesOS/${repository}/archive/refs/${ref}.tar.gz" \
    | jq -er '.hash | select(type == "string" and length > 0)'
}

update_package() {
  local version_regex="$1"
  local package="$2"
  local repository="${3:-$package}"
  local pin_file="pkgs/$package/default.nix"
  local current_version
  local current_hash
  local version
  local hash

  current_version="$(sed -n -E 's|^[[:space:]]+version = "([^"]*)";|\1|p' "$pin_file")"
  current_hash="$(sed -n -E 's|^ +hash = "([^"]*)";|\1|p' "$pin_file")"
  [[ -n "$current_version" && -n "$current_hash" ]] || {
    printf 'unable to read package pin from %s\n' "$pin_file" >&2
    return 1
  }

  version="$(latest_tag "$version_regex" "$repository")"
  version="${version#v}"
  if [[ -n "$qubesBranch" ]]; then
    hash="$(source_hash "$repository" "heads/$qubesBranch")"
  else
    hash="$(source_hash "$repository" "tags/v$version")"
  fi

  if [[ "$current_version" == "$version" && "$current_hash" == "$hash" ]]; then
    printf '[-] No update: %s %s\n' "$package" "$current_version"
    return
  fi

  printf '[+] Update available: %s %s -> %s\n' "$package" "$current_version" "$version"
  printf '    hash: %s -> %s\n' "$current_hash" "$hash"
  sed -i -E \
    -e "s|^([[:space:]]+)version = \"[^\"]*\";|\1version = \"$version\";|" \
    -e "s|^([[:space:]]+)hash = \"[^\"]*\";|\1hash = \"$hash\";|" \
    "$pin_file"
  printf '    applied: %s\n' "$pin_file"
}

suffix='([.][0-9]+)+'
for package in qubes-core-qubesdb qubes-gui-common qubes-core-agent-linux \
  qubes-core-qrexec qubes-gui-agent-linux qubes-linux-utils; do
  update_package "v${qubesVersionRegex}${suffix}" "$package"
done
update_package "v${qubesOldVersionRegex}${suffix}" qubes-core-vchan-xen
update_package "v${usbProxyMajorVersion//./[.]}${suffix}" qubes-usb-proxy qubes-app-linux-usb-proxy

# split-gpg publishes tags but has no release4.x branch.
qubesBranch="" update_package "v[0-9]+${suffix}" qubes-gpg-split qubes-app-linux-split-gpg

# video-companion publishes Qubes-versioned tags but has no release4.x branch.
qubesBranch="" update_package "v${qubesVersionRegex}${suffix}-[0-9]+" qubes-video-companion
