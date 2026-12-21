#!/usr/bin/env bash
# Revertible: yes - adds or removes one throwaway OS user named card-<repo>-<n>, or saves image archives; nothing else changes.
# The only card helper code that runs as root (dendral/Dendral-Platform#376). workspace-sudo.sh installs this one file in
# /opt/dendral-session-helper, pinned by sha256 in its sudo rule. Every other card verb, and every file a card user gets,
# lives in session-user.sh, which runs as tech-lead from the repo: a change there merges with no make workspace.
# Why it is small: Franco's password is the only way to change root code, so the less root code, the fewer PRs need him.
# usage: session-user-root.sh create|delete card-<repo>-<n>
#        session-user-root.sh images
# create: the account only: user in dendral-cards with a private home (0700), a subuid and a subgid range (useradd adds
#   them here; a missing one gets the next free range of 65536) and linger, so the user has its own systemd manager and
#   /run/user/<uid> (rootless Podman, #307). session-user.sh create then writes every home file as the card user.
# delete: types /exit into the card's claude pane and waits up to 20 s (#348), then stops what is left (SIGTERM, then
#   SIGKILL), userdel -r, removes the linger and the subuid and subgid lines, prints what it removed.
# images: pulls the fixed image list below once, as root, and saves each as an archive in the shared folder (#307). A card
#   user cannot use a root-owned image store (in its user namespace the layers belong to nobody, so a build cannot write
#   over them), so the card-docker shim (flake.nix) loads the archives into the user's own store on first use. An
#   archive already there is skipped. Podman comes from the path that Conductor's root step pinned in session-tools.conf.
# Conductor's copy (conductor#107): dendral-platform scripts/session-user-root.sh at 8c267e5, with these comment lines
# added, a lock around the subuid and subgid lines (subid_lock), and new error lines that name Conductor's setup.
# Conductor's root step (scripts/setup-session-helper.sh repair, conductor#622) installs it at each start of Conductor,
# with its own sudo rule, pinned by its sha256; it shares no helper with another repo's script.
# **Bound:** one Linux user and one home for each Card whose Engineer runs or whose clone holds work that is not
#   pushed, a line of /etc/subuid and of /etc/subgid each, and the image archives of SHARED_IMAGES
#   (guides/architecture/capacity.md).
# **Remover:** delete, at the Stop of the Engineer (Conductor.Adapters.AISession.ClaudeCode.CardUser.delete/1); images
#   keeps one archive for each image of its fixed list.
# It sources nothing, takes no option and runs no passthrough command. Every other verb is refused.
# Files it reads (data only): session-tools.conf next to it (root-owned, not group/world writable; the PODMAN path only).
# Writes to production: none (local user, its home, /etc/subuid, /etc/subgid and the image folder only).
# SESSION_USER_TEST=1 needs no root: no useradd/userdel/runuser/loginctl, works under $SESSION_USER_HOMEBASE, subuid and
#   subgid in $SESSION_USER_SUBID_DIR, the image folder $SESSION_USER_IMAGE_STORE and the tools file
#   $SESSION_USER_TOOLS_CONF.
set -euo pipefail

say() { echo "session-user: $*"; }
die() { echo "session-user: $*" >&2; exit "${2:-2}"; }

VERB=${1:-}; NAME=${2:-}
case "$VERB" in
  images) [ $# -eq 1 ] || die "usage: $0 images" ;;
  create|delete) [ $# -eq 2 ] || die "usage: $0 create|delete card-<repo>-<n>" ;;
  *) die "refused: $VERB is not a root verb (create, delete or images); every other verb runs session-user.sh as tech-lead" ;;
esac
CARD_RE='^card-([a-z0-9]+(-[a-z0-9]+)*)-([0-9]+)$'

# Name checks come first, before anything is read or changed. images takes no name.
if [ "$VERB" != images ]; then
  for p in root franco dendral-session ubuntu; do [ "$NAME" != "$p" ] || die "refused: $NAME is a protected name"; done
  [ "${#NAME}" -le 32 ] || die "refused: name longer than 32 characters"
  [[ "$NAME" =~ $CARD_RE ]] || die "refused: name must match card-<repo>-<n> (lowercase letters, digits, dashes)"
fi

TEST=${SESSION_USER_TEST:-}
CARDS_GROUP=dendral-cards
# The shared images (#307). flake.nix card-docker reads the same folder. An image not in this list still works: the card
# user pulls it into its own store.
IMAGE_STORE=/var/lib/dendral-images
SHARED_IMAGES='docker.io/library/postgres:17-alpine docker.io/library/elixir:1.20.2-otp-29-slim docker.io/library/debian:trixie-slim mcr.microsoft.com/playwright:v1.55.0-noble'
if [ -n "$TEST" ]; then
  HOMEBASE=${SESSION_USER_HOMEBASE:?SESSION_USER_HOMEBASE is required in test mode}
  SUBID_DIR=${SESSION_USER_SUBID_DIR:-$HOMEBASE}
  IMAGE_STORE=${SESSION_USER_IMAGE_STORE:-$HOMEBASE/.images}
  TOOLS=${SESSION_USER_TOOLS_CONF:-}
else
  [ "$(id -u)" = 0 ] || die "run with sudo: it needs root." 1
  HOMEBASE=/home
  SUBID_DIR=/etc
  TOOLS=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/session-tools.conf
fi
HOME_DIR=$HOMEBASE/$NAME

exists() { if [ -n "$TEST" ]; then [ -d "$HOME_DIR" ]; else id "$NAME" >/dev/null 2>&1; fi; }

create() {
  # Exit 3: the account exists (harness#302). The create is the claim of a card's start, so a caller that gets 3 knows
  # another start made the account and removes nothing; every other refusal stays exit 2 (or 1).
  exists && die "refused: $NAME exists" 3
  # The group is what lets tech lead act as the card user (sudo -u), and nothing else (#355). workspace-sudo.sh makes it.
  # The make itself is atomic (mkdir, useradd), so of two creates at once the second also exits 3 (useradd exit 9: the
  # name is in use).
  if [ -n "$TEST" ]; then mkdir -m 700 -- "$HOME_DIR" 2>/dev/null || { [ -d "$HOME_DIR" ] && die "refused: $NAME exists" 3; die "the home $HOME_DIR was not made" 1; }
  else
    getent group "$CARDS_GROUP" >/dev/null || die "no group $CARDS_GROUP: run conductor start (its root step makes it)" 1
    local rc=0
    useradd -m -s /bin/bash -G "$CARDS_GROUP" -- "$NAME" || rc=$?
    [ "$rc" != 9 ] || die "refused: $NAME exists" 3
    [ "$rc" = 0 ] || die "useradd failed: exit $rc" 1
    chmod 700 "$HOME_DIR"
  fi
  say "created user $NAME in $CARDS_GROUP with home $HOME_DIR (0700)"
  add_subids
  [ -n "$TEST" ] || loginctl enable-linger -- "$NAME"
  say "turned on linger"
}

# Rootless Podman maps the container users onto a subuid and a subgid range of the card user (#307). useradd adds them
# on this machine (SUB_UID_COUNT in login.defs); a missing line gets the next free range above every listed one.
# Conductor may start two Engineers at once (conductor#107), so one create or delete at a time reads and writes the
# lines: a lock of its own, never /etc/subuid.lock, which useradd takes.
subid_lock() {
  local lock=/run/lock/session-user-root.subid.lock
  [ -z "$TEST" ] || lock=$HOMEBASE/.subid.lock
  exec 9>>"$lock"
  flock 9
}
add_subids() {
  local f start
  subid_lock
  for f in "$SUBID_DIR/subuid" "$SUBID_DIR/subgid"; do
    [ ! -L "$f" ] || die "refused: $f is a symlink" 1
    [ -f "$f" ] || install -m 644 /dev/null "$f"
    grep -q "^$NAME:" "$f" && continue
    start=$(awk -F: 'BEGIN { m = 100000 } NF == 3 && $2 + $3 > m { m = $2 + $3 } END { print m }' "$f")
    echo "$NAME:$start:65536" >>"$f"
  done
  say "subuid $(grep "^$NAME:" "$SUBID_DIR/subuid" | cut -d: -f2,3), subgid $(grep "^$NAME:" "$SUBID_DIR/subgid" | cut -d: -f2,3) (start:count)"
}

# The subuid and subgid lines of the card user go with it (userdel removes them here; this is the check).
del_subids() {
  local f t
  subid_lock
  for f in "$SUBID_DIR/subuid" "$SUBID_DIR/subgid"; do
    [ -f "$f" ] && [ ! -L "$f" ] && grep -q "^$NAME:" "$f" || continue
    t=$(mktemp "$f.XXXXXX"); grep -v "^$NAME:" "$f" >"$t" || true
    chmod 644 "$t"; mv -f "$t" "$f"
  done
}

# /exit first (#348): the way a person ends the session, so claude tells claude.ai it ended and its Remote Control entry
# leaves the sidebar at once. A signal also ends it, but claude.ai marks it offline only up to about 35 minutes later.
# Keys go to the pane as the card user (the socket is private to it), then up to EXIT_WAIT seconds for claude to quit.
# Test mode: only the caller's processes that run $HOME_DIR/.local/bin/claude.
EXIT_WAIT=20
[ -z "$TEST" ] || EXIT_WAIT=${SESSION_USER_EXIT_WAIT:-20}
exit_session() {
  local sel=(-u "$NAME" -x claude) tm=(runuser -u "$NAME" -- env -i HOME="$HOME_DIR" PATH=/usr/bin:/bin tmux) i
  [ -z "$TEST" ] || { sel=(-u "$(id -u)" -f -- "^/bin/bash $HOME_DIR/.local/bin/claude"); tm=(env -u TMUX HOME="$HOME_DIR" tmux); }
  pgrep "${sel[@]}" >/dev/null && "${tm[@]}" has-session -t "=$NAME" 2>/dev/null || return 0
  # Enter in a key of its own: typed in the same burst, claude can take the text as a paste and Enter as a new line.
  "${tm[@]}" send-keys -t "=$NAME:" -l /exit && sleep 0.5 && "${tm[@]}" send-keys -t "=$NAME:" Enter || return 0
  for ((i = 0; i < EXIT_WAIT * 5; i++)); do
    pgrep "${sel[@]}" >/dev/null || { say "stopped session of $NAME (/exit)"; return 0; }
    sleep 0.2
  done
  say "claude of $NAME did not quit on /exit in ${EXIT_WAIT}s, so the signals stop it"
}

# The fallback when /exit did not end it: SIGTERM, so claude can still tell claude.ai it ended (#275). SIGKILL after
# GRACE seconds for any process left. Test mode: only the caller's processes with the test home in their command line.
GRACE=10
[ -z "$TEST" ] || GRACE=${SESSION_USER_GRACE:-10}
stop_procs() {
  local sel=(-u "$NAME") i
  [ -z "$TEST" ] || sel=(-u "$(id -u)" -f -- "$HOME_DIR")
  pgrep "${sel[@]}" >/dev/null || return 0
  pkill -TERM "${sel[@]}" || true
  for ((i = 0; i < GRACE * 5; i++)); do pgrep "${sel[@]}" >/dev/null || break; sleep 0.2; done
  if pgrep "${sel[@]}" >/dev/null; then
    pkill -KILL "${sel[@]}" || true
    for ((i = 0; i < 10; i++)); do pgrep "${sel[@]}" >/dev/null || break; sleep 0.2; done
    say "stopped processes of $NAME (SIGKILL after ${GRACE}s)"
  else
    say "stopped processes of $NAME (SIGTERM)"
  fi
}

delete() {
  exists || die "refused: $NAME does not exist"
  if [ -z "$TEST" ]; then
    local home uid
    home=$(getent passwd "$NAME" | cut -d: -f6); uid=$(id -u "$NAME")
    [ "$home" = "$HOME_DIR" ] && [ "$uid" -ge 1000 ] || die "refused: $NAME is not a card user (home $home, uid $uid)" 1
    exit_session
    loginctl disable-linger -- "$NAME" || true   # before the signals: else systemd keeps the user manager it would restart
    stop_procs
    userdel -r -- "$NAME" || true
    id "$NAME" >/dev/null 2>&1 && die "userdel did not remove $NAME" 1
    [ ! -e "$HOME_DIR" ] || rm -rf --one-file-system -- "$HOME_DIR"
  else
    exit_session
    stop_procs
    rm -rf -- "$HOME_DIR"
  fi
  del_subids
  say "removed user $NAME and home $HOME_DIR"
}

# The pinned Podman path (a TOOL=podman:<path> line, #303), read as data from a root-owned file. Empty when not pinned.
podman_path() {
  local re='\/nix\/store\/[A-Za-z0-9._+\/-]*'
  [ -z "$TEST" ] || re='\/[A-Za-z0-9._+\/-]*'
  [ -n "$TOOLS" ] && [ -f "$TOOLS" ] && [ ! -L "$TOOLS" ] || return 0
  [ -n "$TEST" ] || { [ "$(stat -c %u "$TOOLS")" = 0 ] && [ -z "$(find "$TOOLS" -perm /022)" ]; } || return 0
  sed -n "s/^TOOL=podman:\($re\)\$/\1/p" "$TOOLS" | head -n1
}

# The shared image archives (#307): root pulls each image of the fixed list once, into its own private store, and saves it
# as <name>.tar (0644) in the shared folder (/ and : of the image name become _). A card user never writes here.
images() {
  local podman img home a
  podman=$(podman_path)
  [ -n "$podman" ] && [ -x "$podman" ] || die "tool podman missing: not pinned in ${TOOLS:-session-tools.conf}. Run sudo scripts/setup-session-helper.sh on <conductor user>: it builds the Podman of Conductor's flake." 1
  [ ! -L "$IMAGE_STORE" ] || die "refused: $IMAGE_STORE is a symlink" 1
  install -d -m 755 "$IMAGE_STORE"
  # The folder holds archives only: anything else (an image store an earlier version kept here) goes.
  find "$IMAGE_STORE" -mindepth 1 -maxdepth 1 ! -name '*.tar' -exec rm -rf --one-file-system {} +
  # Every Podman call needs policy.json (pull and save alike), and this machine has no /etc/containers: Podman finds
  # it under $HOME/.config/containers, so each call runs with a private HOME that holds only that file.
  home=$(mktemp -d); trap 'rm -rf "$home"' RETURN
  install -d -m 700 "$home/.config/containers"
  printf '{"default": [{"type": "insecureAcceptAnything"}]}\n' >"$home/.config/containers/policy.json"
  local pod=(env -u XDG_CONFIG_HOME HOME="$home" "$podman" --root "$IMAGE_STORE.root" --runroot "$IMAGE_STORE.run" --storage-driver overlay)
  for img in $SHARED_IMAGES; do
    a=$IMAGE_STORE/$(tr '/:' '__' <<<"$img").tar
    if [ -f "$a" ]; then say "image $img: archive there"; continue; fi
    "${pod[@]}" pull -q "$img" >/dev/null || die "could not pull $img" 1
    "${pod[@]}" save -q -o "$a.part" "$img" >/dev/null || { rm -f "$a.part"; die "could not save $img" 1; }
    chmod 644 "$a.part"; mv -f "$a.part" "$a"
    "${pod[@]}" rmi -f "$img" >/dev/null 2>&1 || true   # the archive is the copy that is kept
    say "image $img: saved to $a"
  done
}

"$VERB"
