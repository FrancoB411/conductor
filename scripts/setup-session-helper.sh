#!/usr/bin/env bash
# Revertible: yes - installs one root-owned file and one sudoers drop-in, and makes the group dendral-cards; `off`
# removes the file and the drop-in.
# setup-session-helper.sh - the one-time root setup of the Card users of Conductor (conductor#107,
# guides/architecture/security-and-policy.md, section 3). Each Engineer runs as the Linux user of its Card,
# card-<repo>-<n>; only this setup needs root, once, before Conductor starts its first Engineer.
#
#   sudo scripts/setup-session-helper.sh on <conductor user>    installs the helper and the sudo rule
#   sudo scripts/setup-session-helper.sh off                    removes them
#
# on:
#  1. It makes the group dendral-cards: each Card user joins it.
#  2. It installs priv/adapters/shell/session-user-root.sh as root, mode 755, in HELPER_DIR
#     (/opt/dendral-session-helper, the `user_helper` of config/config.exs).
#  3. It writes the drop-in /etc/sudoers.d/conductor-card-users, mode 440, after `visudo -c` passes. The drop-in lets
#     the Conductor user run that one file as root, pinned by its sha256, so sudo refuses a changed copy; and act as any
#     member of dendral-cards (sudo -u), so Conductor runs every other step as the Card's user.
# A workstation where dendral-platform's workspace-sudo.sh installed the same helper and rules needs no setup.
# Writes to production: none (the local sudoers drop-in, the helper folder and the group only).
# Test mode: SETUP_HELPER_TEST=1 needs no root: it writes under SETUP_HELPER_ROOT, makes no group and runs no visudo.
set -euo pipefail

die() { echo "setup-session-helper: $*" >&2; exit 1; }

verb=${1:-}
root=${SETUP_HELPER_ROOT:-}
test_mode=${SETUP_HELPER_TEST:-}
helper_dir=$root/opt/dendral-session-helper
helper=$helper_dir/session-user-root.sh
drop_in=$root/etc/sudoers.d/conductor-card-users
source=$(cd "$(dirname "$0")/.." && pwd)/priv/adapters/shell/session-user-root.sh

[ -n "$test_mode" ] || [ "$(id -u)" = 0 ] || die "run it with sudo: it installs a root file and a sudo rule"

case "$verb" in
  on)
    user=${2:-}
    [ -n "$user" ] || die "usage: $0 on <conductor user>"
    [[ "$user" =~ ^[a-z_][a-z0-9_-]*$ ]] || die "refused: $user is not a Linux user name"
    [ -n "$test_mode" ] || id "$user" >/dev/null 2>&1 || die "no Linux user $user"
    [ -f "$source" ] || die "no helper at $source"
    [ -n "$test_mode" ] || getent group dendral-cards >/dev/null || groupadd --system dendral-cards
    mkdir -p "$helper_dir" "$(dirname "$drop_in")"
    install -m 755 "$source" "$helper"
    [ -n "$test_mode" ] || chown root:root "$helper_dir" "$helper"
    sha=$(sha256sum "$helper" | cut -d' ' -f1)
    rule=$(mktemp)
    trap 'rm -f "$rule"' EXIT
    {
      echo "# Conductor's Card users (conductor#107): written by scripts/setup-session-helper.sh."
      echo "$user ALL=(root) NOPASSWD: sha256:$sha $helper *"
      echo "$user ALL=(%dendral-cards) NOPASSWD: ALL"
    } >"$rule"
    [ -n "$test_mode" ] || visudo -cf "$rule" >/dev/null || die "visudo refused the rule; nothing changed"
    install -m 440 "$rule" "$drop_in"
    echo "setup-session-helper: installed $helper (sha256 $sha) and the rule $drop_in for $user"
    ;;
  off)
    rm -f "$drop_in" "$helper"
    echo "setup-session-helper: removed $drop_in and $helper; the group dendral-cards stays and grants nothing"
    ;;
  *)
    die "usage: $0 on <conductor user> | off"
    ;;
esac
