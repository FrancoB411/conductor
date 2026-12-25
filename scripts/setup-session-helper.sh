#!/usr/bin/env bash
# Revertible: yes - installs root-owned files, a sudoers drop-in, the unit conductor and the two units of the machine
# metrics, and makes the group dendral-cards; `off` removes each file and unit.
# setup-session-helper.sh - the root setup of Conductor (conductor#107, conductor#622,
# guides/architecture/security-and-policy.md, section 3). Each Engineer runs as the Linux user of its Card,
# card-<repo>-<n>; systemd runs Conductor as its own user with the unit conductor.
#
#   sudo scripts/setup-session-helper.sh on <conductor user>   the one-time setup, as the Owner, in the conductor repo
#   <root copy>/setup-session-helper.sh repair <conductor user> the root step: systemd runs it as root at each start
#   sudo scripts/setup-session-helper.sh off                   removes all of it
#
# on (the one-time setup):
#  1. It copies this script, priv/adapters/shell/session-user-root.sh, scripts/conductor, the files of priv/systemd,
#     flake.nix and flake.lock to the root copy, /usr/local/lib/conductor, root-owned. From that root-owned flake, it
#     builds each tool of TOOLS into the out-link /usr/local/lib/conductor/<tool>, which keeps it safe from garbage
#     collection, and pins its /nix/store path in the root copy's session-tools.conf (conductor#653, conductor#676,
#     conductor#668). When a build fails, it stops: it writes no unit, no helper, no sudo rule and no command.
#  2. It fills each unit file of priv/systemd and installs it in /etc/systemd/system.
#  3. It runs the root step of the root copy, then enables the units. It starts the units of the machine metrics,
#     conductor-metrics and conductor-node-exporter (conductor#668). `conductor start` then starts Conductor.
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
#  It warns when the root copy differs from the newest copy of Conductor, and names that copy: the Owner runs `on` again
#  to bring the change to root. Each Deploy goes to the other copy, so the newest copy is Blue or Green: the one with the
#  newest smoke file that says "ok" (conductor#755). With no such file, as at the first start, it compares nothing.
# **Bound:** the root step writes at most four files (the helper, the tool pins, the sudo rule and the command) and
#   one group, at each start; it writes nothing when each part matches. Only when a pinned tool is gone does it build
#   the tools again, and replace the out-links and the root copy's pins: one store path for each tool, kept by one
#   link. `on` adds the root copy, of ten files and four out-links, and three unit files. Each file is a few KB, and each
#   write replaces the file, so 1,000 starts leave the same files (guides/architecture/capacity.md). The unit file
#   conductor-metrics.service states the bound of the stored metrics.
# **Remover:** none needed: each write replaces the file; `off` removes each one, and keeps the stored metrics.
# Writes to production: none (local root files, the sudoers drop-in, the units and the group only).
# Test mode: SETUP_HELPER_TEST=1 needs no root: it writes under SETUP_HELPER_ROOT, takes the home of the Conductor user
# from SETUP_HELPER_HOME, makes no group and changes no owner. The root step then takes the owner SETUP_HELPER_OWNER
# (default: the test's user) as root. It runs the `systemctl`, `visudo` and `tailscale` of PATH, when PATH has them.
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
unit_dir=$root/etc/systemd/system
unit=$unit_dir/conductor.service
# The units of the machine metrics, in the order of their start.
METRICS_UNITS="conductor-node-exporter conductor-metrics"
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

# The tools that the root step pins: the flake's package name, its program, then the name in its messages. The helper
# reads the Podman; `conductor attach` reads the tmux, the version of Conductor's tmux server (conductor#676). The units
# of the machine metrics run the last two through their out-links (conductor#668).
TOOLS="podman:podman:Podman tmux:tmux:tmux victoriametrics:victoria-metrics:VictoriaMetrics
  node-exporter:node_exporter:node_exporter"

# Builds the tool `name` of the root-owned flake of the copy `dir` into the out-link `dir`/`name`, a garbage-collection
# root, and prints the /nix/store path of its program `bin`. Dies when the build fails.
build_tool() {
  local dir=$1 name=$2 bin=$3 label=$4 nix program
  nix=$(nix_bin)
  "$nix" --extra-experimental-features 'nix-command flakes' build "path:$dir/flake#$name" --out-link "$dir/$name" >&2 ||
    die "the build of the $label of Conductor's flake failed ($nix build path:$dir/flake#$name): no $label is pinned"
  program=$(readlink -f "$dir/$name/bin/$bin")
  [ -n "$test_mode" ] || [[ "$program" =~ ^/nix/store/[A-Za-z0-9._+/-]+$ ]] ||
    die "the build of the $label of Conductor's flake gave $program, not a path of /nix/store"
  [ -x "$program" ] || die "the build of the $label of Conductor's flake gave no program $program"
  say "pinned the $label of Conductor's flake: $program" >&2
  echo "$program"
}

# Builds each tool of TOOLS and pins its path in `dir`/session-tools.conf, one line TOOL=<name>:<path> for each (the
# helper reads no other path). Writes no pin when a build fails.
pin_tools() {
  local dir=$1 tool name bin label program
  : > "$dir/session-tools.conf.new"
  for tool in $TOOLS; do
    IFS=: read -r name bin label <<<"$tool"
    program=$(build_tool "$dir" "$name" "$bin" "$label") || { rm -f "$dir/session-tools.conf.new"; exit 1; }
    echo "TOOL=$name:$program" >> "$dir/session-tools.conf.new"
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

# The addresses of VictoriaMetrics: localhost, and the Tailscale address of this machine, where another machine sends its
# metrics. Without a Tailscale address, localhost only.
metrics_listen() {
  local ip
  ip=$(timeout 10 tailscale ip -4 2>/dev/null | head -n1) || true
  if [[ "$ip" =~ ^[0-9]+(\.[0-9]+){3}$ ]]; then echo "127.0.0.1:8428,$ip:8428"; return 0; fi
  say "warning: this machine has no Tailscale address, so VictoriaMetrics listens on localhost only and no other machine can send its metrics. Start Tailscale, then run this setup again." >&2
  echo "127.0.0.1:8428"
}

# Fills each @NAME@ of the unit file `name` of priv/systemd with the globals of `on`, and installs it.
install_unit() {
  local target=$unit_dir/$1.service
  sed -e "s|@USER@|$user|g" -e "s|@HOME@|$home|g" -e "s|@REPO@|$repo|g" -e "s|@LISTEN@|$listen|g" \
      -e "s|@ROOT_COPY@|$root_copy|g" -e "s|@BIN@|$command|g" "$repo/priv/systemd/$1.service" > "$target.new"
  chmod 644 "$target.new"
  root_owned "$target.new"
  mv -f "$target.new" "$target"
}

on() {
  check_user
  local home repo src listen name
  home=$(home_of)
  repo=$(cd "$here/.." && pwd)
  [[ "$repo" =~ ^/[A-Za-z0-9._/-]+$ ]] || die "refused: the path $repo holds a character that the unit cannot hold"
  src=$repo/priv/adapters/shell/session-user-root.sh
  [ -f "$src" ] || die "no helper at $src"

  install -d -m 755 "$root_copy" "$root_copy/flake" "$(dirname "$unit")" "$(dirname "$command")"
  install -m 755 "$self" "$root_copy/setup-session-helper.sh"
  install -m 755 "$src" "$root_copy/session-user-root.sh"
  install -m 755 "$repo/scripts/conductor" "$root_copy/conductor"
  install -m 644 "$repo"/priv/systemd/* "$root_copy/"
  install -m 644 "$repo/flake.nix" "$repo/flake.lock" "$root_copy/flake/"
  root_owned "$root_copy" "$root_copy"/* "$root_copy"/flake/*
  # Each `on` builds again, so a new flake.lock brings its tools.
  pin_tools "$root_copy"

  listen=$(metrics_listen)
  for name in conductor $METRICS_UNITS; do install_unit "$name"; done

  "$root_copy/setup-session-helper.sh" repair "$user"
  old_user_unit "$home"
  systemctl_run daemon-reload
  systemctl_run enable conductor
  # A restart, so a unit that runs already takes its new file and its new program.
  for name in $METRICS_UNITS; do
    systemctl_run enable "$name"
    systemctl_run restart "$name"
  done
  say "installed and started the units of the machine metrics: $METRICS_UNITS"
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

# The copy of Conductor in the folder `dir` that passed its smoke test last, blue or green; nothing when none passed. A
# Deploy writes smoke-<copy>: the commit, then `ok` or the error (Conductor.Runtime.Deploy.Tester). It only reads.
newest_copy() {
  local dir=$1 copy newest=
  for copy in blue green; do
    [ -f "$dir/smoke-$copy" ] && [ "$(sed -n 2p "$dir/smoke-$copy")" = ok ] || continue
    if [ -z "$newest" ] || [ "$dir/smoke-$copy" -nt "$dir/smoke-$newest" ]; then newest=$copy; fi
  done
  echo "$newest"
}

repair() {
  check_user
  # Only a root-owned file that no group and no other user can write runs as root.
  local owner=0 home copy run sha pinned tool name bin label gone=
  [ -z "$test_mode" ] || owner=${SETUP_HELPER_OWNER:-$(id -u)}
  # The flake too: root builds it.
  for f in "$self" "$here" "$here/flake" "$here/flake/flake.nix" "$here/flake/flake.lock"; do
    [ "$(stat -c %u "$f")" = "$owner" ] && [ -z "$(find "$f" -maxdepth 0 -perm /022)" ] ||
      die "refused: $f is not a root-owned file that only root can write. Run sudo scripts/setup-session-helper.sh on $user."
  done
  wrote=
  # A file test only, when each pinned tool exists: a garbage collection deletes a store path with no root.
  for tool in $TOOLS; do
    IFS=: read -r name bin label <<<"$tool"
    pinned=$(sed -n "s/^TOOL=$name://p" "$here/session-tools.conf" 2>/dev/null | head -n1)
    if [ -z "$pinned" ] || [ ! -x "$pinned" ]; then
      say "root step: the pinned $label ${pinned:-of session-tools.conf} is gone: building it again"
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
  copy=$(newest_copy "$home/conductor")
  [ -n "$copy" ] || return 0
  run=$home/conductor/$copy
  for pair in setup-session-helper.sh:scripts/setup-session-helper.sh \
              session-user-root.sh:priv/adapters/shell/session-user-root.sh \
              conductor:scripts/conductor conductor.service:priv/systemd/conductor.service \
              conductor-metrics.service:priv/systemd/conductor-metrics.service \
              conductor-metrics.yml:priv/systemd/conductor-metrics.yml \
              conductor-node-exporter.service:priv/systemd/conductor-node-exporter.service \
              flake/flake.nix:flake.nix flake/flake.lock:flake.lock; do
    if [ -f "$run/${pair#*:}" ] && ! cmp -s "$here/${pair%%:*}" "$run/${pair#*:}"; then
      say "warning: the root copy of ${pair#*:} differs from the copy ${copy^}, the newest copy. Run sudo scripts/setup-session-helper.sh on $user in the conductor repo."
    fi
  done
}

off() {
  local name
  systemctl_run disable conductor 2>/dev/null || true
  for name in $METRICS_UNITS; do
    systemctl_run disable --now "$name" 2>/dev/null || true
    rm -f "$unit_dir/$name.service"
  done
  rm -f "$unit" "$command" "$drop_in" "$helper" "$tools"
  rm -rf "$root_copy"
  systemctl_run daemon-reload 2>/dev/null || true
  say "removed the unit conductor, the units of the machine metrics, the command, the sudo rule, the helper and the root copy; the group dendral-cards stays and grants nothing, and the stored metrics stay in /var/lib/private/conductor-metrics"
}

case "$verb" in
  on) on ;;
  repair) repair ;;
  off) off ;;
  *) die "usage: $0 on <conductor user> | repair <conductor user> | off" ;;
esac
