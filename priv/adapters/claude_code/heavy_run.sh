#!/bin/sh
# The share of the workstation that each Engineer takes (conductor#456, guides/architecture/capacity.md, "The Engineers
# share the cores"). Each start of an Engineer writes the shims `mix` and `make` into `~/.local/bin` of its Card's Linux
# user, first on its PATH, and each shim runs this script (Conductor.Adapters.AISession.ClaudeCode.HeavyRun):
#
#   heavy_run.sh <program> <shim> <slot folder> <token file> <seconds per address> <API address>... -- <args>...
#
# 1. It reads the two Settings of the share from GET <address>/api/queries/workstation_share with the Engineer's token,
#    and tries each address in turn. With no answer, it takes the start values of the Settings: 4 schedulers and 3
#    heavy runs (Conductor.Core.EngineerLimit).
# 2. It adds `+S n:n +SDcpu n:n` to ERL_FLAGS, so each BEAM of the run, and each BEAM that the run starts, runs n
#    schedulers instead of one for each thread of the machine.
# 3. A heavy run (`mix precommit`, `mix test.partitions`, `mix test.e2e`, `mix test --only e2e`, `make precommit`,
#    `make baselines`) takes one of the slot files slot-1 to slot-<heavy runs> of the slot folder, which all Engineers
#    share, with `flock`. When no slot is free, it prints "waiting for a heavy-run slot" once and looks again each
#    second. The run holds the lock on its open file until it ends; the kernel frees it when the run ends or dies, so
#    no count can go stale and no Engineer waits forever. A heavy run inside a heavy run (`make precommit` runs
#    `mix precommit`) keeps the slot of the outer run.
# 4. It runs the real program: the first one of that name on the PATH that is not the shim.
#
# A shell script, not Elixir: a BEAM start takes seconds, and each `mix` call of an Engineer passes here.
#
# **Bound:** the slot folder holds one empty file for each slot, slot-1 to slot-20 at most (the largest Setting).
#
# **Remover:** none needed: each heavy run opens the same files again, and a boot empties /tmp.

program=$1
shim=$2
slots_dir=$3
token_file=$4
seconds=$5
shift 5

addresses=""
while [ "$#" -gt 0 ] && [ "$1" != "--" ]; do
  addresses="$addresses $1"
  shift
done
[ "$#" -gt 0 ] && shift

# The real program: the first one of its name on the PATH that is not the shim.
real=""
old_ifs=$IFS
IFS=:
for dir in $PATH; do
  [ -n "$dir" ] || continue
  if [ -x "$dir/$program" ] && ! [ "$dir/$program" -ef "$shim" ]; then
    real="$dir/$program"
    break
  fi
done
IFS=$old_ifs
if [ -z "$real" ]; then
  echo "heavy_run.sh: no $program on the PATH" >&2
  exit 127
fi

# The share: the saved Settings, or their start values when the API does not answer.
schedulers=4
heavy_runs=3
token=$(cat "$token_file" 2>/dev/null)
for address in $addresses; do
  # The header goes on stdin, so `ps` never shows the token.
  reply=$(printf 'Authorization: Bearer %s\n' "$token" | curl --silent --fail --max-time "$seconds" \
    --header @- "$address/api/queries/workstation_share" 2>/dev/null) || continue
  value=$(printf '%s' "$reply" | sed -n 's/.*"schedulers_per_engineer":\([0-9][0-9]*\).*/\1/p')
  [ -n "$value" ] && schedulers=$value
  value=$(printf '%s' "$reply" | sed -n 's/.*"heavy_runs_at_once":\([0-9][0-9]*\).*/\1/p')
  [ -n "$value" ] && heavy_runs=$value
  break
done

ERL_FLAGS="${ERL_FLAGS:+$ERL_FLAGS }+S $schedulers:$schedulers +SDcpu $schedulers:$schedulers"
export ERL_FLAGS

heavy=false
case "$program" in
  mix)
    case "$1" in
      precommit | test.partitions | test.e2e) heavy=true ;;
      test) case " $* " in *" --only e2e "*) heavy=true ;; esac ;;
    esac
    ;;
  make)
    for arg in "$@"; do
      case "$arg" in precommit | baselines) heavy=true ;; esac
    done
    ;;
esac

if [ "$heavy" = false ] || [ -n "$CONDUCTOR_HEAVY_SLOT" ]; then
  exec "$real" "$@"
fi

# The slot folder is open to each Card's user (mode 1777), and each slot file to each one (mode 666): a lock needs only
# a file that the run can open.
if [ ! -d "$slots_dir" ]; then
  mkdir -p "$slots_dir" 2>/dev/null && chmod 1777 "$slots_dir" 2>/dev/null
fi

told=false
while :; do
  slot=1
  while [ "$slot" -le "$heavy_runs" ]; do
    file="$slots_dir/slot-$slot"
    [ -e "$file" ] || (umask 0 && : >>"$file") 2>/dev/null
    if [ -r "$file" ]; then
      exec 9<"$file"
      if flock -n 9; then
        CONDUCTOR_HEAVY_SLOT=$slot
        export CONDUCTOR_HEAVY_SLOT
        exec "$real" "$@"
      fi
      exec 9<&-
    fi
    slot=$((slot + 1))
  done
  if [ "$told" = false ]; then
    echo "waiting for a heavy-run slot" >&2
    told=true
  fi
  sleep 1
done
