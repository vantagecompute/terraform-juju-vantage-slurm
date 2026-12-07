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

# Slurm only: controller, accounting database, login node, compute nodes and REST API.
# Nothing here connects the cluster to Vantage. The vantage-agents module does that.

resource "juju_model" "slurm" {
  count = var.model_uuid == null ? 1 : 0
  name  = var.model_name
}

locals {
  model_uuid = var.model_uuid != null ? var.model_uuid : juju_model.slurm[0].uuid
}

module "slurmctld" {
  source      = "../modules/vantage-slurmctld"
  model_uuid  = local.model_uuid
  base        = var.base
  channel     = var.channel
  constraints = var.slurm_constraints

  # The partition is named after the slurmd application. Making it the default
  # lets users run "srun hostname" without naming a partition.
  #
  # use-client-ids makes compute nodes resolve job users with nss_slurm, so they
  # need no SSSD. The vantage-agents module puts SSSD on the login node and
  # controller only, as bundle.yaml does.
  config = {
    "default-partition" = module.slurmd.application.name
    "use-client-ids"    = tostring(var.use_client_ids)
    "tls"               = tostring(var.slurm_tls)
  }
}

module "slurmdbd" {
  source      = "../modules/vantage-slurmdbd"
  model_uuid  = local.model_uuid
  base        = var.base
  channel     = var.channel
  constraints = var.slurm_constraints
}

module "slurmrestd" {
  source      = "../modules/vantage-slurmrestd"
  model_uuid  = local.model_uuid
  base        = var.base
  channel     = var.channel
  constraints = var.slurm_constraints
}

module "sackd" {
  source      = "../modules/vantage-sackd"
  model_uuid  = local.model_uuid
  base        = var.base
  channel     = var.channel
  constraints = var.slurm_constraints
  # pyxis lets users run containers with srun --container-image (enroot).
  config = {
    "enable-pyxis" = tostring(var.enable_pyxis)
  }
}

module "slurmd" {
  source      = "../modules/vantage-slurmd"
  model_uuid  = local.model_uuid
  base        = var.base
  channel     = var.channel
  constraints = var.slurm_constraints
  # pyxis lets users run containers with srun --container-image (enroot).
  config = {
    "enable-pyxis" = tostring(var.enable_pyxis)
  }
  units = var.compute_units
}

# Slurm TLS enrollment. vantage-slurm-tls runs on every Slurm node and gets its
# certificate through the slurm-tls-enrollment relation to the enroller, which
# the vantage-slurm-agents plan deploys. With slurm_tls (the default) the
# cluster switches to tls/s2n by itself as the certificates are enrolled.
module "slurm_tls" {
  source     = "../modules/vantage-slurm-tls"
  model_uuid = local.model_uuid
  base       = var.base
  channel    = var.channel
}

resource "juju_application" "mysql" {
  name       = "mysql"
  model_uuid = local.model_uuid

  charm {
    name    = "mysql"
    base    = var.mysql_base
    channel = var.mysql_channel
  }

  constraints = var.mysql_constraints
  units       = 1
}

resource "juju_integration" "slurmctld_slurmd" {
  model_uuid = local.model_uuid
  application {
    name     = module.slurmctld.application.name
    endpoint = module.slurmctld.requires.slurmd
  }
  application {
    name     = module.slurmd.application.name
    endpoint = module.slurmd.provides.slurmctld
  }
}

resource "juju_integration" "slurmctld_slurmdbd" {
  model_uuid = local.model_uuid
  application {
    name     = module.slurmctld.application.name
    endpoint = module.slurmctld.requires.slurmdbd
  }
  application {
    name     = module.slurmdbd.application.name
    endpoint = module.slurmdbd.provides.slurmctld
  }
}

resource "juju_integration" "slurmctld_sackd" {
  model_uuid = local.model_uuid
  application {
    name     = module.slurmctld.application.name
    endpoint = module.slurmctld.requires.sackd
  }
  application {
    name     = module.sackd.application.name
    endpoint = module.sackd.provides.slurmctld
  }
}

resource "juju_integration" "slurmctld_slurmrestd" {
  model_uuid = local.model_uuid
  application {
    name     = module.slurmctld.application.name
    endpoint = module.slurmctld.requires.slurmrestd
  }
  application {
    name     = module.slurmrestd.application.name
    endpoint = module.slurmrestd.provides.slurmctld
  }
}

resource "juju_integration" "slurmdbd_mysql" {
  model_uuid = local.model_uuid
  application {
    name     = module.slurmdbd.application.name
    endpoint = module.slurmdbd.requires.database
  }
  application {
    name     = juju_application.mysql.name
    endpoint = "database"
  }
}

resource "juju_integration" "slurm_tls_slurmctld" {
  model_uuid = local.model_uuid
  application {
    name     = module.slurm_tls.application.name
    endpoint = module.slurm_tls.requires.juju_info
  }
  application {
    name     = module.slurmctld.application.name
    endpoint = "juju-info"
  }
}

resource "juju_integration" "slurm_tls_slurmdbd" {
  model_uuid = local.model_uuid
  application {
    name     = module.slurm_tls.application.name
    endpoint = module.slurm_tls.requires.juju_info
  }
  application {
    name     = module.slurmdbd.application.name
    endpoint = "juju-info"
  }
}

resource "juju_integration" "slurm_tls_slurmrestd" {
  model_uuid = local.model_uuid
  application {
    name     = module.slurm_tls.application.name
    endpoint = module.slurm_tls.requires.juju_info
  }
  application {
    name     = module.slurmrestd.application.name
    endpoint = "juju-info"
  }
}

resource "juju_integration" "slurm_tls_sackd" {
  model_uuid = local.model_uuid
  application {
    name     = module.slurm_tls.application.name
    endpoint = module.slurm_tls.requires.juju_info
  }
  application {
    name     = module.sackd.application.name
    endpoint = "juju-info"
  }
}

resource "juju_integration" "slurm_tls_slurmd" {
  model_uuid = local.model_uuid
  application {
    name     = module.slurm_tls.application.name
    endpoint = module.slurm_tls.requires.juju_info
  }
  application {
    name     = module.slurmd.application.name
    endpoint = "juju-info"
  }
}

# ---- Containers: apptainer is the OCI runtime slurmctld hands jobs to, on the
# login and compute nodes (pyxis is set on sackd and slurmd above).
resource "juju_application" "apptainer" {
  name       = "apptainer"
  model_uuid = local.model_uuid

  charm {
    name    = "apptainer"
    base    = var.base
    channel = var.apptainer_channel
  }
}

resource "juju_integration" "apptainer_slurmctld" {
  model_uuid = local.model_uuid
  application {
    name     = juju_application.apptainer.name
    endpoint = "oci-runtime"
  }
  application {
    name     = module.slurmctld.application.name
    endpoint = "oci-runtime"
  }
}

resource "juju_integration" "apptainer_sackd" {
  model_uuid = local.model_uuid
  application {
    name     = juju_application.apptainer.name
    endpoint = "juju-info"
  }
  application {
    name     = module.sackd.application.name
    endpoint = "juju-info"
  }
}

resource "juju_integration" "apptainer_slurmd" {
  model_uuid = local.model_uuid
  application {
    name     = juju_application.apptainer.name
    endpoint = "juju-info"
  }
  application {
    name     = module.slurmd.application.name
    endpoint = "juju-info"
  }
}

# ---- Shared filesystems: one NFS server per export, each mounted by a
# filesystem-client on the nodes that need it, as bundle.yaml does. Only
# nfs_clients may mount. /data and /srv squash root (the server makes them
# 1777, so nothing needs root writes there); /home keeps no_root_squash so
# pam_mkhomedir (root) can create home directories.
locals {
  nfs_exports = {
    data = { path = "/data", mountpoint = "/data", options = "${var.nfs_clients}(rw,sync,no_subtree_check,root_squash)", mode = "1777" }
    srv  = { path = "/srv", mountpoint = "/srv/shared", options = "${var.nfs_clients}(rw,sync,no_subtree_check,root_squash)", mode = "1777" }
    home = { path = "/home", mountpoint = "/home", options = "${var.nfs_clients}(rw,sync,no_subtree_check,no_root_squash)", mode = "" }
    # vref's work root: every vref submission runs in /vref-work/<cluster>/<submission>/.
    vref = { path = "/vref-work", mountpoint = "/vref-work", options = "${var.nfs_clients}(rw,sync,no_subtree_check,root_squash)", mode = "1777" }
  }
  # Which Slurm applications mount each export.
  nfs_mounts = merge(
    { for k in ["data", "srv", "home", "vref"] : "${k}-sackd" => { export = k, app = module.sackd.application.name } },
    { for k in ["data", "srv", "home", "vref"] : "${k}-slurmd" => { export = k, app = module.slurmd.application.name } },
    { "home-slurmctld" = { export = "home", app = module.slurmctld.application.name } },
  )
}

# One VM serves every export, as bundle.yaml does (nfs-srv, nfs-home and
# nfs-vref placed on nfs-data/0): vantage-nfs-server writes one drop-in per
# application under /etc/exports.d, so one kernel NFS server exports them all,
# and every export lives on this machine's disk. Kernel nfsd needs a VM.
resource "juju_machine" "nfs" {
  model_uuid  = local.model_uuid
  name        = "nfs"
  base        = var.base
  constraints = var.nfs_constraints
}

module "nfs" {
  source     = "../modules/vantage-nfs-server"
  for_each   = local.nfs_exports
  app_name   = "nfs-${each.key}"
  model_uuid = local.model_uuid
  base       = var.base
  channel    = var.channel
  machines   = [juju_machine.nfs.machine_id]
  config = merge(
    { "path" = each.value.path, "export-options" = each.value.options },
    each.value.mode == "" ? {} : { "export-mode" = each.value.mode },
  )
}

resource "juju_application" "fs" {
  for_each   = local.nfs_exports
  name       = "fs-${each.key}"
  model_uuid = local.model_uuid

  charm {
    name    = "filesystem-client"
    base    = var.base
    channel = var.filesystem_client_channel
  }

  config = {
    "mountpoint" = each.value.mountpoint
  }
}

resource "juju_integration" "fs_nfs" {
  for_each   = local.nfs_exports
  model_uuid = local.model_uuid
  application {
    name     = juju_application.fs[each.key].name
    endpoint = "filesystem"
  }
  application {
    name     = module.nfs[each.key].application.name
    endpoint = module.nfs[each.key].provides.filesystem
  }
}

resource "juju_integration" "fs_mount" {
  for_each   = local.nfs_mounts
  model_uuid = local.model_uuid
  application {
    name     = juju_application.fs[each.value.export].name
    endpoint = "juju-info"
  }
  application {
    name     = each.value.app
    endpoint = "juju-info"
  }
}
