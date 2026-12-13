# terraform-juju-vantage-slurm

Terraform plans that deploy a Slurm cluster with Juju and connect it to Vantage Compute.
The plans use the [Terraform Provider for Juju](https://documentation.ubuntu.com/terraform-provider-juju/latest/).
Every charm comes from Charmhub. This repository holds no charm source.

## Plans

| Plan | What it deploys |
|---|---|
| `vantage-slurm` | Slurm: slurmctld, slurmd, slurmdbd, slurmrestd, sackd and MySQL, with their relations, `vantage-slurm-tls` on every Slurm node, containers (pyxis on sackd and slurmd, apptainer as the OCI runtime) and shared filesystems (four `vantage-nfs-server` applications on one NFS VM, for `/data`, `/srv`, `/home` and vref's `/vref-work`, mounted by `filesystem-client` on the nodes that use them). |
| `vantage-slurm-agents` | The Vantage charms: tunnel, accounts reconciler, vref-agent, SSSD, the Slurm TLS enroller and presence agent, plus `vantage-observability` (Prometheus, Grafana, InfluxDB, and metering remote-write) with node and job exporters and optional [Slurm job logging](docs/job-logging.md). It also creates the `vantage-cluster` secret and the relations. It attaches to a Slurm cluster that is already in the model. |

The folder `modules` holds one module for each charm. The two plans use these modules.
The charms come from the `latest/edge` channel on `ubuntu@26.04`.

## Use with v8x

1. Put variable overrides in a YAML file. See the `examples` folder.
2. Deploy Slurm:

   ```bash
   uvx v8x app juju deploy vantage-slurm --config vantage-slurm-variable-overrides.yaml
   ```

3. Make a cluster record in Vantage:

   ```bash
   v8x cluster create on-prem-slurm --cloud-account on-prem-cloud --cluster-type slurm
   ```

4. Connect the cluster to Vantage:

   ```bash
   uvx v8x app juju deploy vantage-slurm-agents --cluster on-prem-slurm --config vantage-slurm-agents-variable-overrides.yaml
   ```

v8x gets the Vantage URL, the client ID and the client secret from the cluster record.

## Monitoring and Slurm job logs

The agents plan discovers controller, allocation, per-job and host metrics
through Juju relations. Host metrics include the monitoring machine.
To collect Slurm 26.11 job output, set `collect_job_logs = true` on
`vantage-slurm-agents`. The default is false. The example YAML opts in.

`vantage-slurm-log-collector` runs on every compute unit and sends RelayIO
records over HTTPS to `vantage-loki` on monitoring. Prometheus discovers
the collectors, receiver and Loki. Grafana adds the per-user log dashboards.
The default `job_log_retention_days` is 14. See the
[logging guide](docs/job-logging.md) for prerequisites, access rules,
verification and rollback.

## Slurm TLS

Slurm TLS (`tls/s2n`, post-quantum) is on by default (`slurm_tls = true` in `vantage-slurm`), and a
deploy converges on it by itself; there is no second step. The cluster must belong to a team, so
register it with one (`v8x app juju-slurm deploy --register --team <team> ...`).

The charms sequence it over their relations:

- slurmctld switches `slurm.conf` to TLS only once its own certificate is enrolled. Until then it
  tells the daemons `slurm_tls=waiting` and they run without TLS.
- Then it publishes `slurm_tls=on`; each daemon switches when its own certificate is on disk, and
  shows Waiting until then. slurmrestd starts publishing `https://`.
- vantage-cluster-tunnel, vantage-vref-agent and vantage-slurm-accounts-reconciler follow the
  https address and trust the cluster's Slurm CA. vref-agent and the reconciler are Blocked
  `slurmrestd is plain http` until then.

Set `slurm_tls = false` to run without TLS. vref-agent and the reconciler then stay Blocked: they
refuse to send their signed Slurm tokens over plain http.

## Use with Terraform or OpenTofu

1. Clone this repository.
2. Open the plan folder, for example `vantage-slurm`.
3. Run `terraform init`, then `terraform apply`.
4. Pass variables with `-var` or a `.tfvars` file.

The plan `vantage-slurm-agents` needs `vantage_url`, `client_id` and `client_secret`.
Terraform stores these values in its state file. Keep the state file private.

Requirements: Terraform 1.6 or later (or OpenTofu), a Juju controller that you are logged in to,
and an LXD cloud that can run virtual machines.

## Releases

Each release has a tag, for example `v0.1.0`. v8x downloads a tagged release.

## Licence

Apache License 2.0. See `LICENSE`.

### Grafana reconciliation

The agents plan places `vantage-grafana-reconciler` on the monitoring machine
and grants it the cluster secret. Use Ubuntu 26.04 amd64 and a channel with
the subordinate and inventory-capable monitoring charm (latest/edge revisions
1 and 41 respectively). Refresh older monitoring units first. Set
`grafana_reconciler_mode = "off"` on unsupported channels or architectures.

The default `plan` keeps Python writing. Run
`juju run vantage-grafana-reconciler/0 plan` and check all proposed deletions,
including managed dashboards outside this cluster's catalog. Set
`grafana_reconciler_mode = "apply"` for the coordinated handoff, or return to
`plan` to roll back. Keep `grafana_reconciler_prune` false until the LDAP
binder can read all relevant children, teams and members. The artifact pin
`grafana_reconciler_version` defaults to 0.1.1.
