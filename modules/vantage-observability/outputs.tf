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

output "application" {
  description = "The deployed vantage-observability application resource."
  value       = juju_application.vantage_observability
}

output "provides" {
  description = "Map of the endpoints this charm provides."
  value = {
    logging        = "logging"
    proxy_endpoint = "proxy-endpoint"
    influxdb       = "influxdb"
  }
}

output "requires" {
  description = "Map of the endpoints this charm requires."
  value = {
    slurm_metrics = "slurm-metrics"
    node_metrics  = "node-metrics"
    log_metrics   = "log-metrics"
    job_metrics   = "job-metrics"
  }
}
