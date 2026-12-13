# Copyright 2026 Vantage Compute Corporation
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# Attaches the Vantage charms to a Slurm cluster that is already deployed in the model.
# It does not install Slurm. The existing applications must be the vantage-* Slurm charms,
# because the tunnel and reconciler need the vantage-oidc, slurm-jwt and slurmrestd-fqdn
# interfaces that only those charms provide.

# The model is found by name unless the caller gives its UUID.
data "juju_model" "slurm" {
  count = var.model_uuid == null ? 1 : 0
  name  = var.model_name
  owner = var.model_owner
}

locals {
  model_uuid = var.model_uuid != null ? var.model_uuid : data.juju_model.slurm[0].uuid
}

# One Juju secret holds everything the Vantage charms need to talk to Vantage.
resource "juju_secret" "cluster" {
  model_uuid = local.model_uuid
  name       = "vantage-cluster"
  value = {
    "vantage-url"        = var.vantage_url
    "client-id"          = var.client_id
    "client-secret"      = var.client_secret
    "org-id"             = var.org_id
    "ldap-bind-password" = var.ldap_bind_password
  }
}

module "tunnel" {
  source     = "../modules/vantage-cluster-tunnel"
  model_uuid = local.model_uuid
  base       = var.base
  channel    = var.channel
  config = {
    "vantage-secret" = juju_secret.cluster.secret_id
  }
}

module "reconciler" {
  source     = "../modules/vantage-slurm-accounts-reconciler"
  model_uuid = local.model_uuid
  base       = var.base
  channel    = var.channel
  config = {
    "vantage-secret" = juju_secret.cluster.secret_id
  }
}

# Runs vref-agent, vref's on-cluster Slurm monitor, on the login node (leader-only).
module "vref_agent" {
  source     = "../modules/vantage-vref-agent"
  model_uuid = local.model_uuid
  base       = var.base
  channel    = var.channel
  config = {
    "vantage-secret" = juju_secret.cluster.secret_id
  }
}

module "sssd" {
  source     = "../modules/vantage-sssd"
  model_uuid = local.model_uuid
  base       = var.base
  channel    = var.channel
  config = {
    "vantage-secret"    = juju_secret.cluster.secret_id
    "ldap-uri"          = var.ldap_uri
    "domain-name"       = var.domain_name
    "ldap-access-group" = var.ldap_access_group
  }
}

# Enrolls the vantage-slurm-tls units for Slurm TLS. It runs on the login node.
module "slurm_tls_enroller" {
  source     = "../modules/vantage-slurm-tls-enroller"
  model_uuid = local.model_uuid
  base       = var.base
  channel    = var.channel
  config = {
    "vantage-secret" = juju_secret.cluster.secret_id
  }
}

module "presence_agent" {
  count      = var.deploy_presence_agent ? 1 : 0
  source     = "../modules/vantage-cluster-presence-agent"
  model_uuid = local.model_uuid
  base       = var.base
  channel    = var.channel
  config = {
    "vantage-secret" = juju_secret.cluster.secret_id
  }
}

# Each Vantage charm needs read access to the secret. One resource holds every
# grant, because the provider treats its list as the secret's whole access list.
# Referencing the application names makes Juju grant only after the
# applications exist. The juju-info relations below create the subordinate
# units, so they wait for this grant and every unit starts with credentials.
resource "juju_access_secret" "cluster" {
  model_uuid = local.model_uuid
  secret_id  = juju_secret.cluster.secret_id
  applications = concat(
    [
      module.tunnel.application.name,
      module.reconciler.application.name,
      module.vref_agent.application.name,
      module.sssd.application.name,
      module.slurm_tls_enroller.application.name,
      module.monitoring.application.name,
    ],
    module.presence_agent[*].application.name,
    module.grafana_reconciler[*].application.name,
  )
}

# Relations, as in bundle.yaml.

resource "juju_integration" "tunnel_sackd" {
  model_uuid = local.model_uuid
  application {
    name     = module.tunnel.application.name
    endpoint = "juju-info"
  }
  application {
    name     = var.sackd_app
    endpoint = "juju-info"
  }

  depends_on = [juju_access_secret.cluster]
}

resource "juju_integration" "tunnel_oidc" {
  model_uuid = local.model_uuid
  application {
    name     = module.tunnel.application.name
    endpoint = module.tunnel.provides.vantage_oidc
  }
  application {
    name     = var.slurmctld_app
    endpoint = "vantage-oidc"
  }
}

resource "juju_integration" "tunnel_slurmrestd" {
  model_uuid = local.model_uuid
  application {
    name     = module.tunnel.application.name
    endpoint = module.tunnel.requires.slurmrestd_fqdn
  }
  application {
    name     = var.slurmrestd_app
    endpoint = "slurmrestd-fqdn"
  }
}

resource "juju_integration" "reconciler_sackd" {
  model_uuid = local.model_uuid
  application {
    name     = module.reconciler.application.name
    endpoint = "juju-info"
  }
  application {
    name     = var.sackd_app
    endpoint = "juju-info"
  }

  depends_on = [juju_access_secret.cluster]
}

resource "juju_integration" "reconciler_slurmrestd" {
  model_uuid = local.model_uuid
  application {
    name     = module.reconciler.application.name
    endpoint = module.reconciler.requires.slurmrestd_fqdn
  }
  application {
    name     = var.slurmrestd_app
    endpoint = "slurmrestd-fqdn"
  }
}

resource "juju_integration" "reconciler_jwt" {
  model_uuid = local.model_uuid
  application {
    name     = module.reconciler.application.name
    endpoint = module.reconciler.requires.slurm_jwt
  }
  application {
    name     = var.slurmctld_app
    endpoint = "slurm-jwt"
  }
}

resource "juju_integration" "vref_agent_sackd" {
  model_uuid = local.model_uuid
  application {
    name     = module.vref_agent.application.name
    endpoint = "juju-info"
  }
  application {
    name     = var.sackd_app
    endpoint = "juju-info"
  }

  depends_on = [juju_access_secret.cluster]
}

resource "juju_integration" "vref_agent_slurmrestd" {
  model_uuid = local.model_uuid
  application {
    name     = module.vref_agent.application.name
    endpoint = module.vref_agent.requires.slurmrestd_fqdn
  }
  application {
    name     = var.slurmrestd_app
    endpoint = "slurmrestd-fqdn"
  }
}

resource "juju_integration" "vref_agent_jwt" {
  model_uuid = local.model_uuid
  application {
    name     = module.vref_agent.application.name
    endpoint = module.vref_agent.requires.slurm_jwt
  }
  application {
    name     = var.slurmctld_app
    endpoint = "slurm-jwt"
  }
}

resource "juju_integration" "sssd_sackd" {
  model_uuid = local.model_uuid
  application {
    name     = module.sssd.application.name
    endpoint = "juju-info"
  }
  application {
    name     = var.sackd_app
    endpoint = "juju-info"
  }

  depends_on = [juju_access_secret.cluster]
}

resource "juju_integration" "sssd_slurmctld" {
  model_uuid = local.model_uuid
  application {
    name     = module.sssd.application.name
    endpoint = "juju-info"
  }
  application {
    name     = var.slurmctld_app
    endpoint = "juju-info"
  }

  depends_on = [juju_access_secret.cluster]
}

resource "juju_integration" "slurm_tls_enroller_sackd" {
  model_uuid = local.model_uuid
  application {
    name     = module.slurm_tls_enroller.application.name
    endpoint = "juju-info"
  }
  application {
    name     = var.sackd_app
    endpoint = "juju-info"
  }

  depends_on = [juju_access_secret.cluster]
}

# The vantage-slurm-tls application belongs to the vantage-slurm plan. This
# relation hands each of its units an enrollment from the enroller.
resource "juju_integration" "slurm_tls_enrollment" {
  model_uuid = local.model_uuid
  application {
    name     = module.slurm_tls_enroller.application.name
    endpoint = module.slurm_tls_enroller.provides.slurm_tls_enrollment
  }
  application {
    name     = var.slurm_tls_app
    endpoint = "slurm-tls-enrollment"
  }

  depends_on = [juju_access_secret.cluster]
}

# The agent is the cluster's heartbeat, and this relation creates its unit, so
# it comes after the other relations. This orders creation only: it does not
# wait for the other charms to finish setting up.
resource "juju_integration" "presence_agent_sackd" {
  count      = var.deploy_presence_agent ? 1 : 0
  model_uuid = local.model_uuid
  application {
    name     = module.presence_agent[0].application.name
    endpoint = "juju-info"
  }
  application {
    name     = var.sackd_app
    endpoint = "juju-info"
  }

  depends_on = [
    juju_access_secret.cluster,
    juju_integration.tunnel_sackd,
    juju_integration.tunnel_oidc,
    juju_integration.tunnel_slurmrestd,
    juju_integration.reconciler_sackd,
    juju_integration.reconciler_slurmrestd,
    juju_integration.reconciler_jwt,
    juju_integration.sssd_sackd,
    juju_integration.sssd_slurmctld,
    juju_integration.slurm_tls_enroller_sackd,
    juju_integration.slurm_tls_enrollment,
  ]
}

# ---- Observability and metering. vantage-observability runs Prometheus,
# Grafana and InfluxDB on its own machine, and remote-writes the billed Slurm
# node series to Vantage metering as the cluster's client (the vantage-cluster
# secret), so a cluster without it is not billed. The tunnel's auth-proxy fronts
# Grafana at /grafana over proxy-endpoint.
module "monitoring" {
  source      = "../modules/vantage-observability"
  model_uuid  = local.model_uuid
  base        = var.base
  channel     = var.channel
  constraints = var.monitoring_constraints
  config = {
    "vantage-secret"     = juju_secret.cluster.secret_id
    "grafana-owner-team" = var.grafana_owner_team
  }
}

# prometheus-node-exporter on every Slurm node, and per-job cgroup metrics on
# the compute nodes.
module "node_exporter" {
  source     = "../modules/vantage-node-exporter"
  model_uuid = local.model_uuid
  base       = var.base
  channel    = var.channel
}

module "job_exporter" {
  source     = "../modules/vantage-slurm-job-exporter"
  model_uuid = local.model_uuid
  base       = var.base
  channel    = var.channel
}

locals {
  slurm_nodes = {
    slurmctld  = var.slurmctld_app
    slurmdbd   = var.slurmdbd_app
    slurmrestd = var.slurmrestd_app
    sackd      = var.sackd_app
    slurmd     = var.slurmd_app
  }
}

resource "juju_integration" "node_exporter_host" {
  for_each   = merge(local.slurm_nodes, { monitoring = module.monitoring.application.name })
  model_uuid = local.model_uuid
  application {
    name     = module.node_exporter.application.name
    endpoint = module.node_exporter.requires.juju_info
  }
  application {
    name     = each.value
    endpoint = "juju-info"
  }
}

resource "juju_integration" "job_exporter_slurmd" {
  model_uuid = local.model_uuid
  application {
    name     = module.job_exporter.application.name
    endpoint = module.job_exporter.requires.juju_info
  }
  application {
    name     = var.slurmd_app
    endpoint = "juju-info"
  }
}

resource "juju_integration" "monitoring_slurm_metrics" {
  model_uuid = local.model_uuid
  application {
    name     = module.monitoring.application.name
    endpoint = module.monitoring.requires.slurm_metrics
  }
  application {
    name     = var.slurmctld_app
    endpoint = "slurm-metrics"
  }
}

resource "juju_integration" "monitoring_node_metrics" {
  model_uuid = local.model_uuid
  application {
    name     = module.monitoring.application.name
    endpoint = module.monitoring.requires.node_metrics
  }
  application {
    name     = module.node_exporter.application.name
    endpoint = module.node_exporter.provides.node_metrics
  }
}

resource "juju_integration" "monitoring_job_metrics" {
  model_uuid = local.model_uuid
  application {
    name     = module.monitoring.application.name
    endpoint = module.monitoring.requires.job_metrics
  }
  application {
    name     = module.job_exporter.application.name
    endpoint = module.job_exporter.provides.job_metrics
  }
}

resource "juju_integration" "monitoring_influxdb" {
  model_uuid = local.model_uuid
  application {
    name     = module.monitoring.application.name
    endpoint = module.monitoring.provides.influxdb
  }
  application {
    name     = var.slurmctld_app
    endpoint = "influxdb"
  }
}

resource "juju_integration" "tunnel_grafana" {
  model_uuid = local.model_uuid
  application {
    name     = module.tunnel.application.name
    endpoint = "proxy-endpoint"
  }
  application {
    name     = module.monitoring.application.name
    endpoint = module.monitoring.provides.proxy_endpoint
  }
}

module "grafana_reconciler" {
  count      = var.grafana_reconciler_mode == "off" ? 0 : 1
  source     = "../modules/vantage-grafana-reconciler"
  model_uuid = local.model_uuid
  base       = var.base
  channel    = var.channel
  config = {
    "vantage-secret"     = juju_secret.cluster.secret_id
    "ldap-uri"           = var.ldap_uri
    "reconciler-version" = var.grafana_reconciler_version
    "apply"              = tostring(var.grafana_reconciler_mode == "apply")
    "prune"              = tostring(var.grafana_reconciler_prune)
  }
}

resource "juju_integration" "grafana_reconciler_monitoring" {
  count      = length(module.grafana_reconciler)
  model_uuid = local.model_uuid
  application {
    name     = module.grafana_reconciler[0].application.name
    endpoint = module.grafana_reconciler[0].requires.juju_info
  }
  application {
    name     = module.monitoring.application.name
    endpoint = "juju-info"
  }
  depends_on = [juju_access_secret.cluster]
}
