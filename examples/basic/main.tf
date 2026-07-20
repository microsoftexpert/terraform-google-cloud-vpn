# examples/basic — matches the README Quick Start.
#
# The caller's root module is responsible for configuring the google provider
# (project, region/zone, and authentication) — this example intentionally
# omits a provider {} block for the same reason the module itself does.
#
# `network_id` stands in for a real terraform-google-vpc-network module's `id`
# output (see the README's mandatory end-to-end composition example for how
# this module wires into that sibling module in a full composition) — kept
# as a plain variable here so this example validates standalone without also
# resolving and validating a second module's own source.

variable "network_id" {
 description = "id (or self_link) of the VPC network this gateway attaches to — e.g. module.vpc_network.id in a full composition."
 type = string
}

module "cloud_vpn" {
 source = "git::https://github.com/microsoftexpert/terraform-google-cloud-vpn.git?ref=v1.0.0"

 gateway_name = "prod-use1-vpn-gw"
 network = var.network_id
 region = "us-east1"
}

output "gateway_id" {
 value = module.cloud_vpn.id
}

output "gateway_self_link" {
 value = module.cloud_vpn.self_link
}
