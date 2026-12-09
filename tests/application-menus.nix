{ pkgs, nixos }:
let
  agent = pkgs.qubes-core-agent-linux;
  rpc = "${agent}/etc/qubes-rpc";
in
pkgs.runCommand "qubes-application-menus-check" { } ''
  fail() { echo "FAIL: $*" >&2; exit 1; }

  # No service may assume the default user name or home directory.
  ! grep -rlF -e /home/user -e /per-user/user/ ${rpc} ${agent}/lib/qubes/xdg-icon ||
    fail 'hard-coded user paths'

  # qubes.StartApp gets the Nix profiles of the user running it.
  # (resholve builds the wrappers in an intermediate output, so match the
  # wrapped script by name)
  sed -E 's|^exec -a "\$0" "[^"]*/\.qubes\.StartApp-wrapped"|exec ${pkgs.coreutils}/bin/env|' \
    ${rpc}/qubes.StartApp > ./start-app-env
  grep -q '^exec ${pkgs.coreutils}/bin/env' ./start-app-env || fail 'unexpected StartApp wrapper'
  chmod +x ./start-app-env
  user=$(id -un)
  env -i HOME=/home/alice PATH=/usr/bin XDG_DATA_DIRS=/existing/share ./start-app-env > env.out
  grep -qx "XDG_DATA_DIRS=/home/alice/.nix-profile/share:/home/alice/.local/state/nix/profile/share:/etc/profiles/per-user/$user/share:/nix/var/nix/profiles/default/share:/run/current-system/sw/share:/existing/share" env.out ||
    { cat env.out; fail 'StartApp XDG_DATA_DIRS'; }
  grep -qx "PATH=/run/wrappers/bin:/home/alice/.nix-profile/bin:/home/alice/.local/state/nix/profile/bin:/etc/profiles/per-user/$user/bin:/nix/var/nix/profiles/default/bin:/run/current-system/sw/bin:/usr/bin" env.out ||
    { cat env.out; fail 'StartApp PATH'; }
  env -i HOME=/home/alice XDG_STATE_HOME=/state ./start-app-env > env.out
  grep -q '^XDG_DATA_DIRS=/home/alice/.nix-profile/share:/state/nix/profile/share:' env.out ||
    { cat env.out; fail 'StartApp ignores XDG_STATE_HOME'; }
  grep -Fq '/etc/profiles/per-user/$(${pkgs.coreutils}/bin/id -un)/share' ${agent}/lib/qubes/xdg-icon ||
    fail 'xdg-icon lacks the user profiles'

  # qubes.GetAppmenus run as root (template update) also lists the default
  # user's Nix profiles, and skips profile directories that do not exist.
  mkdir stubs rw
  printf '#!${pkgs.runtimeShell}\necho "$TEST_WHOAMI"\n' > stubs/whoami
  printf '#!${pkgs.runtimeShell}\ncase "$1" in /default-user) echo alice;; /qubes-vm-persistence) echo "$TEST_PERSISTENCE";; *) exit 1;; esac\n' > stubs/qubesdb-read
  chmod +x stubs/*
  cp ${rpc}/.qubes.GetAppmenus-wrapped ./get-appmenus
  substituteInPlace ./get-appmenus \
    --replace-fail 'source /etc/profile' ':' \
    --replace-fail 'eval echo "~$user"' 'echo "$PWD/home/$user"' \
    --replace-fail 'stat -c %D /rw' "stat -c %D $PWD/rw" \
    --replace-fail '/etc/profiles/per-user/' "$PWD/profiles/per-user/"
  chmod +x ./get-appmenus
  app() {
    mkdir -p "$1/applications"
    printf '[Desktop Entry]\nName=%s\nExec=%s\n' "$2" "$2" > "$1/applications/$2.desktop"
  }
  app home/alice/.nix-profile/share legacy-profile-app
  app home/alice/.local/state/nix/profile/share state-profile-app
  app profiles/per-user/alice/share per-user-app
  app system/share system-app
  get_appmenus() {
    env -i PATH="$PWD/stubs:${pkgs.lib.makeBinPath [pkgs.coreutils pkgs.findutils pkgs.gawk]}" \
      TEST_WHOAMI="$1" TEST_PERSISTENCE="$2" XDG_DATA_DIRS="$PWD/system/share:$PWD/missing/share" \
      ${pkgs.bash}/bin/bash ./get-appmenus > menus.out 2> menus.err
  }
  get_appmenus root full
  for name in legacy-profile-app state-profile-app per-user-app system-app; do
    grep -q "^$name.desktop:Name=$name$" menus.out || { cat menus.out menus.err; fail "root sync misses $name"; }
  done
  get_appmenus alice full
  grep -q '^system-app.desktop:' menus.out || fail 'user sync misses system-app'
  ! grep -q '^per-user-app.desktop:' menus.out || fail 'user sync adds profiles beyond XDG_DATA_DIRS'
  get_appmenus root rw-only
  grep -q '^system-app.desktop:' menus.out || fail 'rw-only sync'
  test ! -s menus.err || { cat menus.err; fail 'errors for missing directories'; }

  # Template updates run the post-install hooks from the Nix store.
  grep -aEq -- '-qubes-core-agent-linux[^/:]*/bin:' ${rpc}/qubes.PostInstall || fail 'PostInstall PATH'
  test -x ${agent}/bin/qvm-features-request || fail 'qvm-features-request missing'
  ! grep -Fq -e /usr/share/qubes/marker-vm -e /usr/bin/qubes-gui \
    ${agent}/etc/qubes/post-install.d/10-qubes-core-agent-features.sh || fail 'features hook FHS paths'
  test -r ${agent}/share/qubes/marker-vm || fail 'marker-vm missing'

  # The RPM's default menu entries exist in the example template.
  for list in ${../appmenus}/*.list; do
    while IFS= read -r desktop_id; do
      test -f ${nixos.config.system.path}/share/applications/$desktop_id ||
        fail "$desktop_id from $list is not installed"
    done < "$list"
  done

  touch "$out"
''
