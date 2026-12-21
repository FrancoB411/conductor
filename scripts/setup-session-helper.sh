#!/usr/bin/env bash
# Revertible: yes - installs root-owned files, a sudoers drop-in and the unit conductor, and makes the group
# dendral-cards; `off` removes each file and the unit.
# setup-session-helper.sh - the root setup of Conductor (conductor#107, conductor#622,
# guides/architecture/security-and-policy.md, section 3). Each Engineer runs as the Linux user of its Card,
# card-<repo>-<n>; systemd runs Conductor as its own user with the unit conductor.
#
#   sudo scripts/setup-session-helper.sh on <conductor user>   the one-time setup, as the Owner, in the conductor repo
#   <root copy>/setup-session-helper.sh repair <conductor user> the root step: systemd runs it as root at each start
#   sudo scripts/setup-session-helper.sh off                   removes all of it
#
# on (the one-time setup):
#  1. It copies this script, priv/adapters/shell/session-user-root.sh, scripts/conductor, the unit file, flake.nix and
#     flake.lock to the root copy, /usr/local/lib/conductor, root-owned. From that root-owned flake, it builds each tool
#     of Conductor's flake, Podman and tmux, into the out-link /usr/local/lib/conductor/<tool>, which keeps it safe from
#     garbage collection, and pins its /nix/store path in the root copy's session-tools.conf (conductor#653,
#     conductor#676). When a build fails, it stops: it writes no unit, no helper, no sudo rule and no command.
#  2. It fills the unit file priv/systemd/conductor.service and installs it as /etc/systemd/system/conductor.service.
#  3. It runs the root step of the root copy, then enables the unit. `conductor start` then starts Conductor.
# repair (the root step): it runs only as a root-owned file that no group and no other user can write, so no file that
# the Conductor user can change ever runs as root. It installs each part that is missing or differs from the root
# copy, and writes nothing when each part matches:
#  0. the pinned tools: when the path of a pin of the root copy does not exist, it builds each tool of the root-owned
#     flake again into its out-link and pins the new paths. When a build fails, the root step stops, so the start of
#     the unit fails and `conductor status` shows the error.
#  1. the group dendral-cards: each Card user joins it.
#  2. the helper /opt/dendral-session-helper/session-user-root.sh, mode 755.
#  3. the tool pins /opt/dendral-session-helper/session-tools.conf, mode 644: the helper reads the Podman, and
#     `conductor attach` the tmux.
#  4. the sudo rule /etc/sudoers.d/conductor-card-users, mode 440, after `visudo -c` passes. The Conductor user may run
#     the helper as root, pinned by its sha256, so sudo refuses a changed copy; act as any member of dendral-cards
#     (sudo -u); and start, stop and read the unit conductor.
#  5. the command /usr/local/bin/conductor, mode 755.
#  It warns when the root copy differs from the copy Blue, the newest master that Conductor runs: the Owner runs `on`
#  again to bring the change to root.
# **Bound:** the root step writes at most four files (the helper, the tool pins, the sudo rule and the command) and
#   one group, at each start; it writes nothing when each part matches. Only when a pinned tool is gone does it build
#   the tools again, and replace the out-links and the root copy's pins: one store path for each tool, kept by one
#   link. `on` adds the root copy, of seven files and two out-links, and the unit file. Each file is a few KB, and each start writes it new, so 1,000 starts leave the same files
#   (guides/architecture/capacity.md).
# **Remover:** none needed: each write replaces the file; `off` removes each one.
# Writes to production: none (local root files, the sudoers drop-in, the unit and the group only).
# Test mode: SETUP_HELPER_TEST=1 needs no root: it writes under SETUP_HELPER_ROOT, takes the home of the Conductor user
# from SETUP_HELPER_HOME, makes no group and changes no owner. The root step then takes the owner SETUP_HELPER_OWNER
# (default: the test's user) as root. It runs the `systemctl` and the `visudo` of PATH, when PATH has them.
set -euo pipefail

say() { echo "setup-session-helper: $*"; }
die() { echo "setup-session-helper: $*" >&2; exit 1; }

verb=${1:-}
user=${2:-}
root=${SETUP_HELPER_ROOT:-}
test_mode=${SETUP_HELPER_TEST:-}
root_copy=$root/usr/local/lib/conductor
helper_dir=$root/opt/dendral-session-helper
helper=$helper_dir/session-user-root.sh
tools=$helper_dir/session-tools.conf
drop_in=$root/etc/sudoers.d/conductor-card-users
command=$root/usr/local/bin/conductor
unit=$root/etc/systemd/system/conductor.service
self=$(readlink -f "${BASH_SOURCE[0]}")
here=$(dirname "$self")

[ -n "$test_mode" ] || [ "$(id -u)" = 0 ] || die "run it with sudo: it installs root files and a sudo rule"

check_user() {
  [ -n "$user" ] || die "usage: $0 $verb <conductor user>"
  [[ "$user" =~ ^[a-z_][a-z0-9_-]*$ ]] || die "refused: $user is not a Linux user name"
  [ -n "$test_mode" ] || id "$user" >/dev/null 2>&1 || die "no Linux user $user"
}

# The home of the Conductor user. Its path goes into the unit, so it holds no space and no quote.
home_of() {
  local home
  if [ -n "$test_mode" ]; then home=${SETUP_HELPER_HOME:?SETUP_HELPER_HOME is required in test mode}
  else home=$(getent passwd "$user" | cut -d: -f6); fi
  [[ "$home" =~ ^/[A-Za-z0-9._/-]+$ ]] || die "refused: the home $home of $user holds a character that the unit cannot hold"
  echo "$home"
}

# -h: each out-link points into /nix/store, which no chown changes.
root_owned() { [ -n "$test_mode" ] || chown -h root:root "$@"; }

# The systemctl of the machine; in test mode, only the one of PATH, when there is one.
systemctl_run() {
  if [ -z "$test_mode" ] || command -v systemctl >/dev/null; then systemctl "$@"; fi
}

# The nix of PATH, else of the Nix daemon's profile: a plain root shell (`wsl -u root`) has no Nix on PATH. In test
# mode, only the one of PATH, so no test runs the nix of the machine.
nix_bin() {
  command -v nix && return 0
  local daemon=/nix/var/nix/profiles/default/bin/nix
  if [ -z "$test_mode" ] && [ -x "$daemon" ]; then echo "$daemon"; return 0; fi
  die "no nix on PATH or at $daemon: the root step cannot build the tools of Conductor's flake"
}

# The tools that the root step pins: the flake's package name, then the name in its messages. The helper reads the
# Podman; `conductor attach` reads the tmux, the version of Conductor's tmux server (conductor#676).
TOOLS="podman:Podman tmux:tmux"

# Builds the tool `name` of the root-owned flake of the copy `dir` into the out-link `dir`/`name`, a garbage-collection
# root, and prints the /nix/store path of its program. Dies when the build fails.
build_tool() {
  local dir=$1 name=$2 label=$3 nix program
  nix=$(nix_bin)
  "$nix" --extra-experimental-features 'nix-command flakes' build "path:$dir/flake#$name" --out-link "$dir/$name" >&2 ||
    die "the build of the $label of Conductor's flake failed ($nix build path:$dir/flake#$name): no $label is pinned"
  program=$(readlink -f "$dir/$name/bin/$name")
  [ -n "$test_mode" ] || [[ "$program" =~ ^/nix/store/[A-Za-z0-9._+/-]+$ ]] ||
    die "the build of the $label of Conductor's flake gave $program, not a path of /nix/store"
  [ -x "$program" ] || die "the build of the $label of Conductor's flake gave no program $program"
  say "pinned the $label of Conductor's flake: $program" >&2
  echo "$program"
}

# Builds each tool of TOOLS and pins its path in `dir`/session-tools.conf, one line TOOL=<name>:<path> for each (the
# helper reads no other path). Writes no pin when a build fails.
pin_tools() {
  local dir=$1 tool program
  : > "$dir/session-tools.conf.new"
  for tool in $TOOLS; do
    program=$(build_tool "$dir" "${tool%%:*}" "${tool#*:}") || { rm -f "$dir/session-tools.conf.new"; exit 1; }
    echo "TOOL=${tool%%:*}:$program" >> "$dir/session-tools.conf.new"
  done
  chmod 644 "$dir/session-tools.conf.new"
  root_owned "$dir/session-tools.conf.new"
  mv -f "$dir/session-tools.conf.new" "$dir/session-tools.conf"
}

# The user unit of the start at boot before conductor#622: with lingering on, it would still run make start at each boot,
# next to the system unit. The Conductor user deletes it from its own home, so root follows no link of that home.
old_user_unit() {
  local dir=$1/.config/systemd/user
  [ -e "$dir/conductor.service" ] || [ -L "$dir/default.target.wants/conductor.service" ] || return 0
  if [ -n "$test_mode" ]; then rm -f "$dir/conductor.service" "$dir/default.target.wants/conductor.service"
  else runuser -u "$user" -- rm -f "$dir/conductor.service" "$dir/default.target.wants/conductor.service"; fi
  say "removed the old user unit $dir/conductor.service: the unit conductor of systemd starts Conductor at boot now"
}

on() {
  check_user
  local home repo src
  home=$(home_of)
  repo=$(cd "$here/.." && pwd)
  [[ "$repo" =~ ^/[A-Za-z0-9._/-]+$ ]] || die "refused: the path $repo holds a character that the unit cannot hold"
  src=$repo/priv/adapters/shell/session-user-root.sh
  [ -f "$src" ] || die "no helper at $src"

  install -d -m 755 "$root_copy" "$root_copy/flake" "$(dirname "$unit")" "$(dirname "$command")"
  install -m 755 "$self" "$root_copy/setup-session-helper.sh"
  install -m 755 "$src" "$root_copy/session-user-root.sh"
  install -m 755 "$repo/scripts/conductor" "$root_copy/conductor"
  install -m 644 "$repo/priv/systemd/conductor.service" "$root_copy/conductor.service"
  install -m 644 "$repo/flake.nix" "$repo/flake.lock" "$root_copy/flake/"
  root_owned "$root_copy" "$root_copy"/* "$root_copy"/flake/*
  # Each `on` builds again, so a new flake.lock brings its tools.
  pin_tools "$root_copy"

  sed -e "s|@USER@|$user|g" -e "s|@HOME@|$home|g" -e "s|@REPO@|$repo|g" \
      -e "s|@ROOT_COPY@|$root_copy|g" -e "s|@BIN@|$command|g" "$repo/priv/systemd/conductor.service" > "$unit.new"
  chmod 644 "$unit.new"
  root_owned "$unit.new"
  mv -f "$unit.new" "$unit"

  "$root_copy/setup-session-helper.sh" repair "$user"
  old_user_unit "$home"
  systemctl_run daemon-reload
  systemctl_run enable conductor
  say "installed the unit $unit for $user. Run conductor start to start Conductor."
}

# Installs `source` as `target` with `mode`, unless it is there, the same and of that mode. Sets `wrote`.
put() {
  local mode=$1 source=$2 target=$3
  if [ -f "$target" ] && [ ! -L "$target" ] && cmp -s "$source" "$target" &&
     [ "$(stat -c %a "$target")" = "$mode" ]; then return 0; fi
  install -d -m 755 "$(dirname "$target")"
  install -m "$mode" "$source" "$target"
  root_owned "$target"
  say "root step: wrote $target"
  wrote=1
}

repair() {
  check_user
  # Only a root-owned file that no group and no other user can write runs as root.
  local owner=0 home run sha pinned tool gone=
  [ -z "$test_mode" ] || owner=${SETUP_HELPER_OWNER:-$(id -u)}
  # The flake too: root builds it.
  for f in "$self" "$here" "$here/flake" "$here/flake/flake.nix" "$here/flake/flake.lock"; do
    [ "$(stat -c %u "$f")" = "$owner" ] && [ -z "$(find "$f" -maxdepth 0 -perm /022)" ] ||
      die "refused: $f is not a root-owned file that only root can write. Run sudo scripts/setup-session-helper.sh on $user."
  done
  wrote=
  # A file test only, when each pinned tool exists: a garbage collection deletes a store path with no root.
  for tool in $TOOLS; do
    pinned=$(sed -n "s/^TOOL=${tool%%:*}://p" "$here/session-tools.conf" 2>/dev/null | head -n1)
    if [ -z "$pinned" ] || [ ! -x "$pinned" ]; then
      say "root step: the pinned ${tool#*:} ${pinned:-of session-tools.conf} is gone: building it again"
      gone=1
    fi
  done
  [ -z "$gone" ] || pin_tools "$here"
  if [ -z "$test_mode" ] && ! getent group dendral-cards >/dev/null; then
    groupadd --system dendral-cards
    say "root step: made the group dendral-cards"
    wrote=1
  fi
  put 755 "$here/session-user-root.sh" "$helper"
  put 644 "$here/session-tools.conf" "$tools"
  sha=$(sha256sum "$helper" | cut -d' ' -f1)
  # A global: the trap runs after this function returns.
  rule=$(mktemp)
  trap 'rm -f "$rule"' EXIT
  {
    echo "# Conductor's Card users and its unit (conductor#107, conductor#622): written by scripts/setup-session-helper.sh."
    echo "$user ALL=(root) NOPASSWD: sha256:$sha $helper *"
    echo "$user ALL=(%dendral-cards) NOPASSWD: ALL"
    echo "$user ALL=(root) NOPASSWD: /usr/bin/systemctl reload-or-restart conductor, /usr/bin/systemctl stop conductor"
  } >"$rule"
  if ! cmp -s "$rule" "$drop_in"; then
    if [ -z "$test_mode" ] || command -v visudo >/dev/null; then
      visudo -cf "$rule" >/dev/null || die "visudo refused the rule; nothing changed"
    fi
  fi
  put 440 "$rule" "$drop_in"
  put 755 "$here/conductor" "$command"
  [ -n "$wrote" ] || say "root step: each part matches the root copy"

  home=$(home_of)
  run=$home/conductor/blue
  for pair in setup-session-helper.sh:scripts/setup-session-helper.sh \
              session-user-root.sh:priv/adapters/shell/session-user-root.sh \
              conductor:scripts/conductor conductor.service:priv/systemd/conductor.service \
              flake/flake.nix:flake.nix flake/flake.lock:flake.lock; do
    if [ -f "$run/${pair#*:}" ] && ! cmp -s "$here/${pair%%:*}" "$run/${pair#*:}"; then
      say "warning: the root copy of ${pair#*:} differs from the copy Blue. Run sudo scripts/setup-session-helper.sh on $user in the conductor repo."
    fi
  done
}

off() {
  systemctl_run disable conductor 2>/dev/null || true
  rm -f "$unit" "$command" "$drop_in" "$helper" "$tools"
  rm -rf "$root_copy"
  systemctl_run daemon-reload 2>/dev/null || true
  say "removed the unit conductor, the command, the sudo rule, the helper and the root copy; the group dendral-cards stays and grants nothing"
}

case "$verb" in
  on) on ;;
  repair) repair ;;
  off) off ;;
  *) die "usage: $0 on <conductor user> | repair <conductor user> | off" ;;
esac
