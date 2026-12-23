mock_provider "juju" {}
mock_provider "random" {}

variables {
  model_uuid         = "12345678-1234-4321-8111-123456789012"
  client_id          = "test"
  client_secret      = "test"
  vantage_url        = "https://example.invalid"
  org_id             = "test"
  ldap_bind_password = "test"
  ldap_uri           = "ldaps://example.invalid"
}

run "disabled" {
  command = plan
  assert {
    condition     = length(juju_user.slurm_config) == 0 && length(juju_access_model.slurm_config) == 0 && length(juju_secret.slurm_config) == 0 && length(juju_access_secret.slurm_config) == 0 && length(local.writer_tunnel_config) == 0
    error_message = "The default deployment must not enroll a writer."
  }
}

run "stage" {
  command = plan
  variables {
    slurm_config_writer = {
      controller_uuid = "11111111-1111-4111-8111-111111111111"
      ca_cert         = "-----BEGIN CERTIFICATE-----"
      endpoints       = ["controller.example.invalid:17070"]
      generations     = ["g1"]
    }
  }
  assert {
    condition     = juju_user.slurm_config["g1"].name == "vc-slurm-1234567812344321-g1" && juju_access_model.slurm_config["g1"].access == "write" && juju_access_model.slurm_config["g1"].model_uuid == var.model_uuid && length(local.writer_tunnel_config) == 0
    error_message = "Stage a single model writer before changing the tunnel."
  }
}

run "rotate" {
  command = plan
  variables {
    slurm_config_writer = {
      controller_uuid = "11111111-1111-4111-8111-111111111111"
      ca_cert         = "-----BEGIN CERTIFICATE-----"
      endpoints       = ["controller.example.invalid:17070"]
      generations     = ["g1", "g2"]
      active          = "g2"
    }
  }
  assert {
    condition     = length(juju_user.slurm_config) == 2 && length(juju_access_secret.slurm_config["g2"].applications) == 1 && contains(juju_access_secret.slurm_config["g2"].applications, module.tunnel.application.name) && local.writer_tunnel_config["slurm-config-generation"] == "g2" && local.writer_tunnel_config["slurm-config-write-enabled"] == "false" && local.writer_tunnel_config["slurmctld-app"] == var.slurmctld_app
    error_message = "Only the tunnel receives the selected login. Writes default off."
  }
}

run "reject_unbound_writes" {
  command = plan
  variables {
    slurm_config_writer = {
      controller_uuid = "11111111-1111-4111-8111-111111111111"
      ca_cert         = "-----BEGIN CERTIFICATE-----"
      endpoints       = ["controller.example.invalid:17070"]
      generations     = ["g1"]
      writes          = true
    }
  }
  expect_failures = [var.slurm_config_writer]
}
