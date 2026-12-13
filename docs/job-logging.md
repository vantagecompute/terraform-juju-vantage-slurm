# Slurm 26.11 job logging

The agents plan can collect Slurm job output on the monitoring machine
already running Grafana and Prometheus. It adds two subordinate applications
and five integrations without allocating a new machine.

## Before enabling collection

- Use the Slurm 26.11 charms with `relay_io/uds_json` and JSON serialization.
  On existing models, refresh the controller and monitoring applications
  to revisions providing `relay-io`, `logging` and `log-metrics`. Adding the
  relation can restart the controller. Plan the rollout accordingly.
- Allow compute hosts to reach monitoring over TCP 9880 for authenticated
  HTTPS. Allow monitoring to scrape TCP 9598 on compute hosts. Keep the Loki
  API, identity gate and receiver metrics on loopback. Restrict shell access
  to monitoring since local callers can query Loki directly.
- Review how much job output may be retained. Logs can contain secrets.
  Configure `monitoring_constraints` with enough disk for logs, metrics and
  profiling. The default retention is 14 days. Local disk is not replicated.
- Resolve the dashboard owner with `grafana_owner_team` when the cluster
  belongs to multiple teams. Keep the monitoring team's sync enabled.
  The log dashboards work with both Python and the standalone Grafana writer.

## Enable

Set these inputs on `vantage-slurm-agents`. The plan defaults to collection
off, while the [example overrides](../examples/vantage-slurm-agents-variable-overrides.yaml)
opt in.

```hcl
collect_job_logs       = true
job_log_retention_days = 14
```

Apply the agents plan using the existing cluster credentials. The equivalent
v8x override keys are `collect_job_logs: true` and `job_log_retention_days: 14`.
Juju grants the collector an ingestion secret created by Loki. No additional
password belongs in the Terraform inputs.

| Integration | Result |
|---|---|
| `monitoring:logging` ↔ `vantage-loki:logging` | Place Loki, Vector receiver and the identity gate beside Grafana. Provision its data source and local scrape targets. |
| `slurmd:juju-info` ↔ `vantage-slurm-log-collector:juju-info` | Run Vector on each compute unit, including new units. |
| `log-receiver` | Distribute the ingestion address, pinned public certificate and Juju secret reference. |
| `log-metrics` | Publish each collector address to monitoring. |
| `relay-io` | Report collector socket readiness to the controller and enable Slurm output forwarding. |

The controller writes `RelayIOPlugin=relay_io/uds_json`,
`RelayIODefaultEnabled=yes` and
`RelayIOParameters=socket=/run/vantage-relay-io/relay-io.sock`. Configless
compute nodes receive the settings from the controller. Leave these keys
out of manual overrides. Collection covers new relayed jobs, without
backfilling existing output files.

## Verify

```bash
juju status --relations
juju exec --unit slurmctld/0 -- /usr/local/bin/scontrol show config | grep -i relayio
juju exec --unit slurmd/0 -- stat /run/vantage-relay-io/relay-io.sock
juju exec --unit monitoring/0 -- curl -fsS http://127.0.0.1:3100/ready
juju exec --unit monitoring/0 -- curl -fsS http://127.0.0.1:9090/api/v1/targets |
  jq -r '.data.activeTargets[] | [.labels.job,.scrapeUrl,.health] | @tsv'
```

Prometheus should discover `loki` on port 3100, `log-receiver` on 9599 and
`slurm-log-collector` on 9598. The node exporter runs on monitoring and
the Slurm hosts. Existing Slurm OpenMetrics, allocation and per-job scrapes
continue through their relations. No static target IPs are required.

On the login node submit `sbatch --wrap='echo slurm-log-check'` as a
normal user. Find the job in **Job Logs** and **Cluster Logging** under the
owner team's Slurm folder. Grafana sends signed identities to the gate.
A regular user sees their Slurm username's logs, while Grafana organization
admins can read every tenant. For missing data, check
`journalctl -u vantage-relay-io` on compute and
`journalctl -u vantage-log-receiver -u vantage-loki -u vantage-loki-gate`
on monitoring.

## Disable

Set `collect_job_logs = false` and apply. Terraform disconnects the controller
before removing the receiver path. Verify that Slurm no longer advertises
the managed RelayIO settings and Prometheus drops the three logging jobs.
Host and job metrics remain enabled. Removing the charms leaves local log
data on the surviving machine. Back it up before destroying monitoring.
