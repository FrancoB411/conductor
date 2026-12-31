defmodule Conductor.Inputs.Sensors.Capacity.Queries do
  @moduledoc """
  The one list of the capacity signals (conductor#669): each kind of signal with its PromQL query to the store of the
  machine metrics. Each query gives the value in the unit of its budget (`Conductor.Core.Capacity`), so each kind has a
  key in the budget list (kept by `test/conductor/core/capacity_test.exs`).

  - `memory`, `swap`: the used share of each machine, in percent. A machine with no swap has no swap signal.
  - `disk`: the used share of each file system, in percent. A file system in memory, an image and the driver share of
    WSL are no disk. The space that the file system keeps for root counts as used.
  - `cpu`: the busy share of the processors of each machine, in percent, as the average of 30 minutes, so one CI run
    gives no warning (conductor#801). The wait for a disk counts as busy. The average alone would go on for 30 minutes
    after a machine stops, and the Sensor would take the other signals of the machine as gone. So the query gives a
    value only while the machine sends samples.
  - `container`: the memory of each container with a memory limit that the kernel cannot free (RSS), in percent of its
    limit. It leaves out file cache, which the kernel frees when the container needs memory (conductor#772). It also
    leaves out shared memory, files in a `tmpfs` and swapped memory: a container that fills its limit with those gives
    no warning. No container with a limit is known to use much shared memory or `tmpfs`.
  """

  @no_disk ~s(fstype!~"tmpfs|devtmpfs|ramfs|rootfs|overlay|squashfs|iso9660",mountpoint!~"/usr/lib/wsl/.*")

  # The seconds that each processor did nothing.
  @idle ~s(node_cpu_seconds_total{mode="idle"})

  @queries [
    memory:
      "max by (host) (100 * (1 - node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes))",
    swap:
      "max by (host) (100 * (1 - node_memory_SwapFree_bytes / (node_memory_SwapTotal_bytes > 0)))",
    disk:
      "max by (host, device, mountpoint) (100 * (1 - node_filesystem_avail_bytes{#{@no_disk}} / " <>
        "(node_filesystem_size_bytes{#{@no_disk}} > 0)))",
    cpu: "100 * (1 - avg by (host) (rate(#{@idle}[30m]) and #{@idle}))",
    container:
      "max by (host, name) (100 * container_memory_rss / (container_spec_memory_limit_bytes > 0))"
  ]

  # The busy share of the processors of each machine as the chart shows it, in percent: the average of 5 minutes.
  @cpu "100 * (1 - avg by (host) (rate(#{@idle}[5m])))"

  @doc """
  The queries of the charts of the section Capacity (conductor#732): the CPU, and the memory and the disk of the
  capacity signals.
  """
  @spec charts() :: [{Conductor.Core.Capacity.kind(), String.t()}]
  def charts, do: [{:cpu, @cpu} | Keyword.take(@queries, [:memory, :disk])]

  @doc "Each kind of capacity signal with its query."
  @spec all() :: [{Conductor.Core.Capacity.kind(), String.t()}]
  def all, do: @queries
end
