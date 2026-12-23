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

# Standalone Juju only. See the enrollment instructions in README.md.
# The managed password and juju_user retain credentials in state. Protect state
# AND backups before creating the first generation. No credentials are output.

variable "slurm_config_writer" {
  description = "Optional auth-proxy Juju binding. Stage a generation before selecting it. Null removes managed identities."
  type = object({
    controller_uuid = string
    endpoints       = list(string)
    ca_cert         = string
    generations     = set(string)
    active          = optional(string, "")
    writes          = optional(bool, false)
  })
  default = null

  validation {
    condition = var.slurm_config_writer == null ? true : try(
      length(var.slurm_config_writer.generations) >= 1 &&
      length(var.slurm_config_writer.generations) <= 2 &&
      alltrue([for g in var.slurm_config_writer.generations : can(regex("^g[0-9]{1,8}$", g))]) &&
      (var.slurm_config_writer.active == "" || contains(var.slurm_config_writer.generations, var.slurm_config_writer.active)) &&
      (!var.slurm_config_writer.writes || var.slurm_config_writer.active != "") &&
      can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.slurm_config_writer.controller_uuid)) &&
      length(var.slurm_config_writer.endpoints) > 0 &&
      alltrue([for ep in var.slurm_config_writer.endpoints : length(trimspace(ep)) > 0]) &&
      strcontains(var.slurm_config_writer.ca_cert, "-----BEGIN CERTIFICATE-----") &&
      !strcontains(var.slurm_config_writer.ca_cert, "PRIVATE KEY"),
      false
    )
    error_message = "Supply trusted controller metadata, one or two g<number> generations and a valid active generation before enabling writes."
  }
}

locals {
  writer_generations = var.slurm_config_writer == null ? toset([]) : var.slurm_config_writer.generations
  writer_active      = var.slurm_config_writer == null ? "" : var.slurm_config_writer.active
  writer_model_id    = replace(local.model_uuid, "-", "")
  writer_prefix      = "vc-slurm-${substr(local.writer_model_id, 0, 16)}"

  # These are optional tunnel charm options. Only a selected generation
  # adds them. The shared vantage-secret option remains unchanged.
  writer_tunnel_config = local.writer_active == "" ? tomap({}) : tomap({
    "juju-credentials"           = juju_secret.slurm_config[local.writer_active].secret_uri
    "juju-controller-uuid"       = var.slurm_config_writer.controller_uuid
    "juju-controller-endpoints"  = jsonencode(var.slurm_config_writer.endpoints)
    "juju-controller-ca"         = var.slurm_config_writer.ca_cert
    "juju-model-uuid"            = local.model_uuid
    "slurmctld-app"              = var.slurmctld_app
    "slurm-config-generation"    = local.writer_active
    "slurm-config-write-enabled" = tostring(var.slurm_config_writer.writes)
  })
}

resource "random_password" "slurm_config" {
  for_each = local.writer_generations

  length      = 48
  special     = false
  min_lower   = 1
  min_upper   = 1
  min_numeric = 1
}

resource "juju_user" "slurm_config" {
  for_each = local.writer_generations

  name         = "${local.writer_prefix}-${each.key}"
  display_name = "Vantage Slurm config ${local.model_uuid} ${each.key}"
  password     = random_password.slurm_config[each.key].result
}

resource "juju_secret" "slurm_config" {
  for_each = local.writer_generations

  model_uuid = local.model_uuid
  name       = "vantage-slurm-config-${each.key}"
  value_wo = {
    username = juju_user.slurm_config[each.key].name
    password = random_password.slurm_config[each.key].result
  }
  # Rotate by creating a NEW generation. Never reset the same password
  # independently of this resource. The runner must reject forced replacements.
  value_wo_version = 1
}

resource "juju_access_secret" "slurm_config" {
  for_each = local.writer_generations

  model_uuid   = local.model_uuid
  secret_id    = juju_secret.slurm_config[each.key].secret_id
  applications = [module.tunnel.application.name]
}

resource "juju_access_model" "slurm_config" {
  for_each = local.writer_generations

  model_uuid = local.model_uuid
  users      = [juju_user.slurm_config[each.key].name]
  access     = "write"

  # Avoid granting model write before the dedicated secret grant succeeds.
  depends_on = [juju_access_secret.slurm_config]
}
