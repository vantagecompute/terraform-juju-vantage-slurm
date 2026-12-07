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

variable "model_name" {
  description = "Name of the Juju model to create. Ignored when model_uuid is set."
  type        = string
  default     = "slurm"
}

variable "model_uuid" {
  description = "UUID of an existing Juju model to deploy into. Leave null to create a model named model_name."
  type        = string
  nullable    = true
  default     = null
}

variable "channel" {
  description = "Charmhub channel for every Vantage Slurm charm."
  type        = string
  default     = "latest/edge"
}

variable "base" {
  description = "Base for every Vantage Slurm charm."
  type        = string
  default     = "ubuntu@26.04"
}

variable "slurm_constraints" {
  description = "Juju constraints for each Slurm node. The default is one LXD virtual machine per node."
  type        = string
  default     = "cores=2 mem=4096M root-disk=20G virt-type=virtual-machine"
}

variable "use_client_ids" {
  description = "Set slurmctld use-client-ids, so compute nodes resolve job users with nss_slurm instead of SSSD. Keep it on when attaching vantage-agents, which installs SSSD only on the login node and controller."
  type        = bool
  default     = true
}

variable "compute_units" {
  description = "Number of slurmd compute nodes."
  type        = number
  default     = 2
}

variable "mysql_channel" {
  description = "Charmhub channel for the MySQL charm that backs slurmdbd."
  type        = string
  default     = "8.0/stable"
}

variable "mysql_base" {
  description = "Base for the MySQL charm."
  type        = string
  default     = "ubuntu@22.04"
}

variable "mysql_constraints" {
  description = "Juju constraints for the MySQL unit."
  type        = string
  default     = "mem=2048M"
}

variable "slurm_tls" {
  description = "Run the cluster with Slurm TLS (tls/s2n). Deploy both plans and wait until every vantage-slurm-tls unit shows enrolled before you set this to true. The cluster must be registered with a team."
  type        = bool
  default     = false
}

variable "enable_pyxis" {
  description = "Set enable-pyxis on sackd and slurmd, so users can run containers with srun --container-image."
  type        = bool
  default     = true
}

variable "apptainer_channel" {
  description = "Charmhub channel of the apptainer charm. The 1 track publishes ubuntu@26.04."
  type        = string
  default     = "1/stable"
}

variable "filesystem_client_channel" {
  description = "Charmhub channel of the filesystem-client charm that mounts each NFS export."
  type        = string
  default     = "latest/edge"
}

variable "nfs_data_constraints" {
  description = "Juju constraints for the nfs-data server, which holds /data."
  type        = string
  default     = "cores=2 mem=2048M root-disk=150G virt-type=virtual-machine"
}

variable "nfs_constraints" {
  description = "Juju constraints for the nfs-srv, nfs-home and nfs-vref servers."
  type        = string
  default     = "virt-type=virtual-machine"
}

variable "nfs_clients" {
  description = "The hosts that may mount the NFS exports, as an exports(5) client: a subnet such as 10.0.0.0/24, a host, or * for any. Set it to the cluster's subnet: root on any host that can mount /home is root on every home directory (it is exported no_root_squash)."
  type        = string
  default     = "*"

  validation {
    condition     = can(regex("^[A-Za-z0-9.:/*_-]+$", var.nfs_clients))
    error_message = "nfs_clients must be one exports(5) client: a subnet, a host name or address, or *."
  }
}
