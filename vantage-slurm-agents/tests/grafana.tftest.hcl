mock_provider "juju" {}

variables {
  model_uuid         = "11111111-2222-4333-8444-555555555555"
  client_id          = "test"
  client_secret      = "test"
  ldap_bind_password = "test"
  org_id             = "org"
  ldap_uri           = "ldaps://ldap.example.test"
  vantage_url        = "https://app.example.test"
}

run "review" {
  command = plan
  assert {
    condition = (
      length(juju_integration.grafana_reconciler_monitoring) == 1 &&
      contains(juju_access_secret.cluster.applications, "vantage-grafana-reconciler") &&
      module.grafana_reconciler[0].application.config["apply"] == "false" &&
      module.grafana_reconciler[0].application.config["prune"] == "false"
    )
    error_message = "The subordinate needs the secret and a read-only default."
  }
}

run "cutover" {
  command = plan
  variables {
    grafana_reconciler_mode = "apply"
  }
  assert {
    condition = (
      module.grafana_reconciler[0].application.config["apply"] == "true" &&
      module.grafana_reconciler[0].application.config["ldap-uri"] == var.ldap_uri &&
      contains([for app in juju_integration.grafana_reconciler_monitoring[0].application : app.name], module.monitoring.application.name)
    )
    error_message = "Go must run on monitoring with the configured directory."
  }
}

run "disabled" {
  command = plan
  variables {
    grafana_reconciler_mode = "off"
  }
  assert {
    condition = (
      length(juju_integration.grafana_reconciler_monitoring) == 0 &&
      length(module.grafana_reconciler) == 0 &&
      !contains(juju_access_secret.cluster.applications, "vantage-grafana-reconciler")
    )
    error_message = "Disabled mode must omit the application, relation and grant."
  }
}
