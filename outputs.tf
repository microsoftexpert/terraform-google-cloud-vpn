# outputs.tf — terraform-google-cloud-vpn
#
# Lead with id, then self_link, then name, per house convention. The two
# fixed-interface IP outputs are the addresses the caller's peer-side device
# configuration needs; tunnel_ids/tunnel_self_links are keyed by tunnel name.
# Nothing secret is output — shared_secret_wo is never read back from the API
# in the first place (write-only), so there is nothing to accidentally emit.

output "id" {
 description = "The HA VPN gateway's Terraform-internal resource id (`projects/{{project}}/regions/{{region}}/vpnGateways/{{name}}` format)."
 value = google_compute_ha_vpn_gateway.this.id
}

output "self_link" {
 description = "The HA VPN gateway's self_link (full GCP API URL form)."
 value = google_compute_ha_vpn_gateway.this.self_link
}

output "name" {
 description = "The HA VPN gateway's name, as supplied via var.gateway_name."
 value = google_compute_ha_vpn_gateway.this.name
}

output "interface_0_ip_address" {
 description = <<-EOT
 External IP address of the gateway's fixed interface `0` — one of the
 two interfaces GCP automatically provisions the instant the gateway is
 created (never a caller-configured for_each collection — see SCOPE.md
 Design intent). Give this address to the peer-side (on-prem device, or
 other cloud) VPN configuration.
 EOT
 value = local.gateway_interface_ips[0]
}

output "interface_1_ip_address" {
 description = <<-EOT
 External IP address of the gateway's fixed interface `1` — the second,
 redundant interface of the automatically-provisioned pair. Give this
 address to the peer-side device's own VPN configuration for its
 redundant tunnel.
 EOT
 value = local.gateway_interface_ips[1]
}

output "tunnel_ids" {
 description = "Map of tunnel key (name) => tunnel Terraform-internal resource id."
 value = { for k, v in google_compute_vpn_tunnel.tunnels: k => v.id }
}

output "tunnel_self_links" {
 description = <<-EOT
 Map of tunnel key (name) => tunnel self_link (full GCP API URL form).
 No sibling module currently consumes this output — a future
 static-route module's `next_hop_vpn_tunnel` field is the only
 identified candidate (see SCOPE.md Out of scope section).
 EOT
 value = { for k, v in google_compute_vpn_tunnel.tunnels: k => v.self_link }
}
