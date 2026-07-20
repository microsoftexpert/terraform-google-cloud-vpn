# main.tf — terraform-google-cloud-vpn
#
# Keystone: google_compute_ha_vpn_gateway.this (single). Child collection:
# google_compute_vpn_tunnel.tunnels (for_each over var.tunnels, never count).
# The gateway's own `region` attribute is read back into every tunnel's
# `region` argument (rather than a separate per-tunnel variable) so a tunnel
# can never land in a different region than its gateway. No explicit
# depends_on anywhere — every parent/child relationship is an implicit
# reference (vpn_gateway = google_compute_ha_vpn_gateway.this.id).

locals {
 # Map of fixed interface id (0 or 1) -> its automatically-provisioned
 # external IP address. An HA VPN gateway always provisions exactly two
 # interfaces the instant it is created (confirmed GCP behavior — see
 # SCOPE.md Provider gotchas); vpn_interfaces is never set as an argument
 # in the resource block below, so the provider reports the two
 # auto-provisioned interfaces back as this computed attribute.
 gateway_interface_ips = {
 for vi in google_compute_ha_vpn_gateway.this.vpn_interfaces: vi.id => vi.ip_address
 }
}

resource "google_compute_ha_vpn_gateway" "this" {
 name = var.gateway_name
 network = var.network
 region = var.region
 description = var.description

 stack_type = var.stack_type
 gateway_ip_version = var.gateway_ip_version

 labels = var.labels

 dynamic "timeouts" {
 for_each = var.timeouts != null ? [var.timeouts]: []
 content {
 create = try(timeouts.value.create, null)
 update = try(timeouts.value.update, null)
 delete = try(timeouts.value.delete, null)
 }
 }
}

resource "google_compute_vpn_tunnel" "tunnels" {
 for_each = var.tunnels

 name = each.key
 description = try(each.value.description, null)
 region = google_compute_ha_vpn_gateway.this.region

 # Always the HA VPN path — vpn_gateway + vpn_gateway_interface — never
 # target_vpn_gateway (the older, non-HA Classic VPN path). See SCOPE.md
 # Provider gotchas.
 vpn_gateway = google_compute_ha_vpn_gateway.this.id
 vpn_gateway_interface = each.value.vpn_gateway_interface

 peer_external_gateway = try(each.value.peer_external_gateway, null)
 peer_external_gateway_interface = try(each.value.peer_external_gateway_interface, null)
 peer_gcp_gateway = try(each.value.peer_gcp_gateway, null)

 router = try(each.value.router, null)
 peer_ip = try(each.value.peer_ip, null)

 ike_version = try(each.value.ike_version, 2)
 local_traffic_selector = try(each.value.local_traffic_selector, [])
 remote_traffic_selector = try(each.value.remote_traffic_selector, [])

 # Write-only pair only — no plaintext shared_secret argument exists
 # anywhere in this module. See variables.tf's `tunnels` description for
 # the full rationale.
 shared_secret_wo = try(each.value.shared_secret_wo, null)
 shared_secret_wo_version = try(each.value.shared_secret_wo_version, null)

 labels = try(each.value.labels, {})

 dynamic "cipher_suite" {
 for_each = each.value.cipher_suite != null ? [each.value.cipher_suite]: []
 content {
 dynamic "phase1" {
 for_each = cipher_suite.value.phase1 != null ? [cipher_suite.value.phase1]: []
 content {
 encryption = try(phase1.value.encryption, [])
 integrity = try(phase1.value.integrity, [])
 prf = try(phase1.value.prf, [])
 dh = try(phase1.value.dh, [])
 }
 }

 dynamic "phase2" {
 for_each = cipher_suite.value.phase2 != null ? [cipher_suite.value.phase2]: []
 content {
 encryption = try(phase2.value.encryption, [])
 integrity = try(phase2.value.integrity, [])
 pfs = try(phase2.value.pfs, [])
 }
 }
 }
 }

 dynamic "timeouts" {
 for_each = each.value.timeouts != null ? [each.value.timeouts]: []
 content {
 create = try(timeouts.value.create, null)
 update = try(timeouts.value.update, null)
 delete = try(timeouts.value.delete, null)
 }
 }
}
