# Plans at parity with bundle.yaml: design

Date: 2026-12-07. Status: approved by the user, for a demo.

**Intent.** A cluster deployed through `v8x app juju-slurm` (these plans) gets everything the
charm repo's `bundle.yaml` deploys. Without it, a cluster is not billed (no metering), has no
shared `/home`, and cannot run container jobs.

**vantage-slurm** gains pyxis (`enable-pyxis` on sackd and slurmd, variable `enable_pyxis`),
apptainer (`oci-runtime` to slurmctld, on sackd and slurmd), and four `vantage-nfs-server`
applications on one NFS VM, as the bundle co-locates them (`nfs-data` `/data` 1777, `nfs-srv` `/srv` 1777, `nfs-home` `/home` no_root_squash) with
`filesystem-client` mounts: `/data` and `/srv/shared` on sackd and slurmd, `/home` on slurmctld,
sackd and slurmd. Export options match the bundle.

**vantage-slurm-agents** gains `vantage-observability` (granted the `vantage-cluster` secret for
metering; `slurm-metrics` and `influxdb` to slurmctld; the tunnel's `proxy-endpoint` for Grafana),
`vantage-node-exporter` on every Slurm node and `vantage-slurm-job-exporter` on slurmd.

**Calls made:** modules copied from each charm's `charms/<charm>/terraform`; apptainer and
filesystem-client are plain `juju_application`s; NFS and monitoring constraints are variables with
the bundle's sizes. All four NFS applications share one `juju_machine` (`nfs_constraints`, 150 GB),
as the bundle places nfs-srv, nfs-home and nfs-vref on nfs-data/0, so every export is on that disk.

**Not now (the user's call):** a toggle to skip the NFS servers, and bring-your-own storage.
