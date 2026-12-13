# Both applications are subordinates. The monitoring relation places Loki
# alongside Grafana, so neither the read API nor the gate needs a public port.
module "loki" {
  count      = var.collect_job_logs ? 1 : 0
  source     = "../modules/vantage-loki"
  model_uuid = local.model_uuid
  base       = var.base
  channel    = var.channel
  config = {
    "retention-days" = tostring(var.job_log_retention_days)
  }
}

module "log_collector" {
  count      = var.collect_job_logs ? 1 : 0
  source     = "../modules/vantage-slurm-log-collector"
  model_uuid = local.model_uuid
  base       = var.base
  channel    = var.channel
}

resource "juju_integration" "monitoring_loki" {
  count      = var.collect_job_logs ? 1 : 0
  model_uuid = local.model_uuid
  application {
    name     = module.monitoring.application.name
    endpoint = module.monitoring.provides.logging
  }
  application {
    name     = module.loki[0].application.name
    endpoint = module.loki[0].requires.logging
  }
}

resource "juju_integration" "collector_slurmd" {
  count      = var.collect_job_logs ? 1 : 0
  model_uuid = local.model_uuid
  application {
    name     = var.slurmd_app
    endpoint = "juju-info"
  }
  application {
    name     = module.log_collector[0].application.name
    endpoint = module.log_collector[0].requires.juju_info
  }
}

resource "juju_integration" "collector_receiver" {
  count      = var.collect_job_logs ? 1 : 0
  model_uuid = local.model_uuid
  application {
    name     = module.log_collector[0].application.name
    endpoint = module.log_collector[0].requires.log_receiver
  }
  application {
    name     = module.loki[0].application.name
    endpoint = module.loki[0].provides.log_receiver
  }
  depends_on = [juju_integration.monitoring_loki, juju_integration.collector_slurmd]
}

resource "juju_integration" "collector_metrics" {
  count      = var.collect_job_logs ? 1 : 0
  model_uuid = local.model_uuid
  application {
    name     = module.log_collector[0].application.name
    endpoint = module.log_collector[0].provides.log_metrics
  }
  application {
    name     = module.monitoring.application.name
    endpoint = module.monitoring.requires.log_metrics
  }
}

# Remove this relation first on teardown. The controller waits for the
# collectors to report ready before enabling the socket in slurm.conf.
resource "juju_integration" "controller_relay" {
  count      = var.collect_job_logs ? 1 : 0
  model_uuid = local.model_uuid
  application {
    name     = var.slurmctld_app
    endpoint = "relay-io"
  }
  application {
    name     = module.log_collector[0].application.name
    endpoint = module.log_collector[0].provides.relay_io
  }
  depends_on = [juju_integration.collector_receiver, juju_integration.collector_metrics]
}
