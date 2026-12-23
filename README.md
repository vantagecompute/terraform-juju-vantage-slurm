# terraform-juju-vantage-slurm

Terraform plans that deploy a Slurm cluster with Juju and connect it to Vantage Compute.
The plans use the [Terraform Provider for Juju](https://documentation.ubuntu.com/terraform-provider-juju/latest/).
Every charm comes from Charmhub. This repository holds no charm source.

## Plans

| Plan | What it deploys |
|---|---|
| `vantage-slurm` | Slurm: slurmctld, slurmd, slurmdbd, slurmrestd, sackd and MySQL, with their relations, `vantage-slurm-tls` on every Slurm node, containers (pyxis on sackd and slurmd, apptainer as the OCI runtime) and shared filesystems (four `vantage-nfs-server` applications on one NFS VM, for `/data`, `/srv`, `/home` and vref's `/vref-work`, mounted by `filesystem-client` on the nodes that use them). |
| `vantage-slurm-agents` | The Vantage charms: tunnel, accounts reconciler, vref-agent, SSSD, the Slurm TLS enroller and presence agent, plus `vantage-observability` (Prometheus, Grafana, InfluxDB, and metering remote-write) with node and job exporters. It also creates the `vantage-cluster` secret and the relations. It attaches to a Slurm cluster that is already in the model. |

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

## Optional configuration writer for standalone Slurm

The agents plan defaults to no writer. Enabling one requires Terraform 1.11+
or compatible OpenTofu with write-only attributes, a controller administrator
for enrollment, a dedicated Juju model, the tunnel charm with the credential
options, a matching auth proxy, and the controller charm with the
`inspect-slurm-config` action. The tunnel is subordinate to sackd. Use only
where all of its units can be trusted with model-wide write access.

**Protect state first.** The generated password and Juju user are in the
state and its backups, even with a write-only secret value. Use encrypted
state, restrict access and disable debug tracing. Never publish plan files.
The dedicated secret is granted only to the tunnel application. The shared
Vantage cluster secret and its consumers do not receive the Juju login.

Use trusted controller metadata from the same controller as the provider.
First apply the agents plan with the following input, substituting your values.

```hcl
slurm_config_writer = {
  controller_uuid = "<controller UUID>"
  endpoints       = ["controller.example.org:17070"]
  ca_cert         = file("controller-ca.pem")
  generations     = ["g1"]
  active          = ""
  writes          = false
}
```

Set this expression in a module call or use the PEM contents in a tfvars file.
Apply again with `active = "g1"` after the grants exist. Check the authenticated
cluster config GET reports `in_sync` before enabling `writes` on a separate
apply. A generation has a local user, model write grant, Juju secret and
application grant. Model write applies to every application in that model.

For rotation, stage g2 alongside g1, turn off writes, select g2 and verify
the new login before retiring g1. For removal turn off writes, clear active,
verify the proxy no longer serves the route, then set the input to null.
Use a fresh generation for every new login. Never replace a password in
isolation. Confirm the old account is denied and review retained state backups.

Run `terraform -chdir=vantage-slurm-agents test` after init for mocked
enrollment, rotation and invalid-input coverage.
