# =============================================================================
# House-standard notes that apply across this whole file (verified against the
# live hashicorp/google ~> 7.0 schema, resolved to 7.39.0, via the live
# provider schema/providerDocID 12683404 (google_compute_ha_vpn_gateway),
# 12683529 (google_compute_vpn_tunnel)):
#
# 1. TWO FIXED INTERFACES, NOT A for_each COLLECTION. An HA VPN gateway
# always provisions exactly two interfaces (id 0, id 1) the instant it is
# created — confirmed GCP behavior, not a caller choice (SCOPE.md Design
# intent / Provider gotchas). `vpn_interfaces` is NOT modeled as a
# variable here: leaving it unset in the resource block lets the provider
# report the two automatically-provisioned interfaces back as a computed
# attribute, which main.tf reads into `local.gateway_interface_ips` for
# the two interface-IP outputs. The `vpn_interfaces` *argument* path
# (setting entries explicitly) is reserved for the distinct
# Encrypted-Interconnect-over-IPsec feature — out of scope for v1.0.0 per
# SCOPE.md's Design decisions.
#
# 2. shared_secret_wo IS THE ONLY MODELED SECRET PATH. Confirmed live schema
# text: "One of `shared_secret` or `shared_secret_wo` can only be set."
# This module implements ONLY `shared_secret_wo`/`shared_secret_wo_version`
# (Terraform >= 1.11 write-only arguments, available given this library's
# `required_version >= 1.12.0` floor) and never exposes the plaintext
# `shared_secret` argument, mirroring terraform-google-cloud-sql-instance's
# `root_password_wo`/`password_wo` precedent exactly.
#
# KNOWN LIMITATION carried over from that exact precedent: Terraform's
# `sensitive = true` can only be applied to a whole `variable` block,
# never to one nested object attribute inside a `map(object({...}))`
# type — so `shared_secret_wo` cannot be individually flagged sensitive
# the way terraform-google-cloud-sql-instance's standalone `root_password_wo`
# variable is. This module does not mark the entire `tunnels` variable
# `sensitive = true` either, since that would also redact non-secret
# fields (router, peer_ip, cipher_suite,...) from plan output — the
# identical trade-off terraform-google-cloud-sql-instance already accepted for
# `users[*].password_wo`. The write-only mechanism's own guarantee (never
# persisted to state, never read back from the API) is what protects the
# secret long-term; CLI-output redaction on the very first `apply` is the
# one gap this shares with its precedent.
#
# 3. `region` — ADDED, NOT IN THE ORIGINAL SCAFFOLD'S VARIABLE LIST. The
# live schema documents `region` as "(Optional) The region this gateway
# should sit in" — a genuine resource-level argument, not a
# provider-level override, exactly the exception this module suite's
# authentication-model convention carves out (mirrors
# terraform-google-cloud-router's own `region` variable and its stated
# rationale). SCOPE.md's own Provider gotchas section already asserts
# "`region`... force-new" for this gateway, which presupposes a
# `region` input exists. Every tunnel's own `region` argument is wired in
# main.tf directly to `google_compute_ha_vpn_gateway.this.region` (never
# a per-tunnel variable) so a tunnel can never end up in a different
# region than its gateway.
#
# 4. `deletion_policy` (DELETE/ABANDON/PREVENT, provider default "DELETE")
# is CONFIRMED PRESENT on both resources (mirroring
# terraform-google-cloud-sql-instance's own finding on google_sql_database_instance
# et al.) but is deliberately NOT modeled as a variable in v1.0.0 — left
# at the provider's own default on both the gateway and every tunnel.
# Adding caller control over it later is a non-breaking additive change.
#
# 5. `labels` and `timeouts` (universal tail, this module suite's variables.tf Rule 6):
# CONFIRMED supported on BOTH resources (unlike terraform-google-cloud-router,
# where neither google_compute_router nor google_compute_router_nat
# exposes labels at all). The gateway gets a module-level
# `labels`/`timeouts` pair; each tunnel entry gets its own
# `labels`/`timeouts` fields, mirroring terraform-google-cloud-sql-instance's
# independently-scoped per-child-timeouts pattern. Timeouts default to 20
# minutes for create/update/delete on both resources (confirmed).
#
# 6. `cipher_suite.phase1`/`phase2` algorithm lists (`encryption`,
# `integrity`, `prf`, `dh`, `pfs`) are NOT validated against a closed
# enum here — the fetched schema text describes each simply as "Cipher
# configuration... algorithms" without enumerating the legal value set
# on this page, and GCP's supported cipher list is documented separately
# and can change independently of this schema. Per this library's rule
# (validation {} only for closed value sets the type system can't
# express, confirmed via the live schema), fabricating an enum here would
# risk going stale silently. See https://cloud.google.com/network-connectivity/docs/vpn/concepts/supported-ike-ciphers
# for the current, authoritative list.
# =============================================================================

variable "gateway_name" {
 description = <<-EOT
 Name of the HA VPN gateway (`google_compute_ha_vpn_gateway.this.name`).
 Must be 1-63 characters, RFC1035-compliant: start with a lowercase
 letter, contain only lowercase letters, numbers, and hyphens, and not
 end with a hyphen.

 Force-new per this module suite's house note ("project, region, zone, and name
 are force-new on nearly every GCP resource") — changing this value
 destroys and recreates the gateway, and transitively every tunnel
 attached to it (see SCOPE.md Provider gotchas).
 EOT
 type = string

 validation {
 condition = can(regex("^[a-z]([-a-z0-9]*[a-z0-9])?$", var.gateway_name)) && length(var.gateway_name) <= 63
 error_message = "gateway_name must be 1-63 characters, start with a lowercase letter, contain only lowercase letters, numbers, and hyphens, and not end with a hyphen (RFC1035, matches GCP's ^[a-z]([-a-z0-9]*[a-z0-9])?$)."
 }
}

variable "network" {
 description = <<-EOT
 The VPC network this HA VPN gateway attaches to and accepts traffic
 for — either the network's `id` or `self_link` form. The live schema's
 own executable example sets this to `google_compute_network.network1.id`
 (the relative-resource-name form); per this library's "executable
 example wins over prose" rule, `.id` is the confirmed, recommended form,
 though `.self_link` is also a valid network reference on this argument.

 Source this from terraform-google-vpc-network's `id` (or `self_link`) output
 in the composing root module — never hardcode a network reference
 inside this module.

 Force-new: changing the network a gateway attaches to destroys and
 recreates the gateway, and transitively every tunnel attached to it.
 EOT
 type = string
}

variable "region" {
 description = <<-EOT
 Region this HA VPN gateway — and every tunnel attached to it — sits in.
 Optional per the live schema ("The region this gateway should sit in");
 when left `null`, the provider's own configured region is used,
 mirroring every other regional resource in this library.

 Not present in this module's original scaffold —
 added because SCOPE.md's own Provider gotchas section documents
 `region` as force-new on this gateway, which presupposes the variable
 exists, and because a resource-level `region` argument is the exact
 exception this module suite's authentication-model convention carves out (the same
 reasoning terraform-google-cloud-router applies to its own `region`
 variable). Every tunnel's `region` argument is wired in main.tf
 directly to this gateway's own `region` attribute — never a separate
 per-tunnel variable — so a tunnel can never land in a different region
 than its gateway.

 Force-new in practice per this module suite's blanket rule, even though this
 schema page carries no explicit ForceNew tag. Deliberately NOT
 validated against a hardcoded region allow-list (GCP adds regions over
 time) — an invalid or unavailable region is rejected by the API at
 `apply`, not caught by this library's plan-only `validate`/`fmt` gate.
 EOT
 type = string
 default = null
}

variable "description" {
 description = "Optional description of the HA VPN gateway (`google_compute_ha_vpn_gateway.this.description`)."
 type = string
 default = null
}

variable "stack_type" {
 description = <<-EOT
 The stack type for this VPN gateway, identifying which IP protocols are
 enabled on its interfaces. Confirmed live schema default: "IPV4_ONLY".
 EOT
 type = string
 default = "IPV4_ONLY"

 validation {
 condition = contains(["IPV4_ONLY", "IPV4_IPV6", "IPV6_ONLY"], var.stack_type)
 error_message = "stack_type must be one of \"IPV4_ONLY\", \"IPV4_IPV6\", or \"IPV6_ONLY\"."
 }
}

variable "gateway_ip_version" {
 description = <<-EOT
 The IP family of the gateway IPs for this HA VPN gateway's interfaces.
 Confirmed live schema default: "IPV4".
 EOT
 type = string
 default = "IPV4"

 validation {
 condition = contains(["IPV4", "IPV6"], var.gateway_ip_version)
 error_message = "gateway_ip_version must be one of \"IPV4\" or \"IPV6\"."
 }
}

variable "labels" {
 description = <<-EOT
 Labels applied to `google_compute_ha_vpn_gateway.this` (confirmed
 supported in the live schema: "Labels for this resource... Each label
 key/value pair must comply with RFC1035"). Keys must start with a
 lowercase letter and contain only lowercase letters, numbers,
 underscores, or hyphens (max 63 chars); values must match the same
 character set (max 63 chars) — standard GCP label format. Per-tunnel
 labels are configured independently via each `tunnels` entry's own
 `labels` field (also confirmed supported on `google_compute_vpn_tunnel`,
 see the `tunnels` variable below).
 EOT
 type = map(string)
 default = {}

 validation {
 condition = alltrue([
 for k, v in var.labels: can(regex("^[a-z][a-z0-9_-]{0,62}$", k)) && can(regex("^[a-z0-9_-]{0,63}$", v))
 ])
 error_message = "labels: keys must start with a lowercase letter and contain only lowercase letters, numbers, underscores, or hyphens (max 63 chars); values must match the same character set (max 63 chars)."
 }
}

variable "timeouts" {
 description = <<-EOT
 Optional create/update/delete timeouts for
 `google_compute_ha_vpn_gateway.this` only (confirmed live schema: all
 three supported, 20 minutes default each). Each tunnel's own timeouts
 are configured independently via its `tunnels` entry's `timeouts` field
 (`google_compute_vpn_tunnel` also confirms all three, 20 minutes
 default each) — never one shared block, mirroring
 terraform-google-cloud-sql-instance's independently-scoped timeouts pattern.
 EOT
 type = object({
 create = optional(string)
 update = optional(string)
 delete = optional(string)
 })
 default = null
}

# -----------------------------------------------------------------------------
# tunnels — google_compute_vpn_tunnel.tunnels, for_each over this map. Map key
# becomes the tunnel's `name` argument.
# -----------------------------------------------------------------------------
variable "tunnels" {
 description = <<-EOT
 Map of tunnel name => configuration. Each entry creates one
 `google_compute_vpn_tunnel` attached to this module's gateway
 (`vpn_gateway = google_compute_ha_vpn_gateway.this.id`,
 `region = google_compute_ha_vpn_gateway.this.region`). The map key
 becomes the tunnel's `name` argument. This module always populates
 `vpn_gateway` + `vpn_gateway_interface` and exactly one of
 `peer_external_gateway`/`peer_gcp_gateway` — never `target_vpn_gateway`
 (the older, non-HA Classic VPN path).

 {
 "to-onprem-primary" = {
 vpn_gateway_interface = 0 # required — 0 or 1
 peer_external_gateway = "<google_compute_external_vpn_gateway id/self_link>"
 peer_external_gateway_interface = 0
 peer_gcp_gateway = null # exactly one of these two required
 router = "<terraform-google-cloud-router id/self_link>" # BGP tunnels only
 peer_ip = "203.0.113.1"
 ike_version = 2 # default
 local_traffic_selector = [] # BGP-routed tunnels leave these empty
 remote_traffic_selector = []
 description = null
 shared_secret_wo = null # supplied out-of-band — see below
 shared_secret_wo_version = null
 cipher_suite = null
 labels = {}
 timeouts = null
 }
 }

 **`vpn_gateway_interface`** (required) selects which of this gateway's
 two fixed, automatically-provisioned interfaces (id `0` or `1`) this
 tunnel uses — see SCOPE.md's Design intent for why the interface pair
 itself is never a caller-configured collection.

 **Exactly one of `peer_external_gateway` or `peer_gcp_gateway` must be
 set per entry** (never both, never neither) — enforced by validation
 below. Use `peer_external_gateway` (+ optionally
 `peer_external_gateway_interface`) for a non-GCP on-prem/third-party VPN
 device; use `peer_gcp_gateway` for a GCP-to-GCP HA VPN pairing (the
 peer's own `google_compute_ha_vpn_gateway` id/self_link — see SCOPE.md's
 Out of scope section on this exact pairing pattern, which this module
 does not orchestrate).

 **`router`** (optional) is the Cloud Router id/self_link from
 terraform-google-cloud-router — required only for BGP dynamic-routing tunnels;
 leave `null` for a policy-based/static-routing tunnel using
 `local_traffic_selector`/`remote_traffic_selector` instead. This module
 does not validate router-vs-traffic-selector mutual use, since that
 interaction is not confirmed as an API-level constraint in the fetched
 schema text — only the peer-gateway exclusivity is enforced.

 **`ike_version`** (optional, default `2`) — `1` or `2`.

 ---
 ### 🔒 Secret handling — write-only ONLY, no plaintext `shared_secret`

 `shared_secret_wo`/`shared_secret_wo_version` are the ONLY modeled
 secret-handling path — this module never exposes the plaintext
 `shared_secret` argument at all (confirmed live schema: "One of
 `shared_secret` or `shared_secret_wo` can only be set"), mirroring
 terraform-google-cloud-sql-instance's `root_password_wo`/`password_wo`
 precedent exactly. Write-only arguments are never persisted to state
 and are not read back from the API — increment
 `shared_secret_wo_version` (an integer) whenever the secret value
 changes, since that counter, not the (untracked) secret itself, is what
 triggers an update. The caller's own secret-management tooling (e.g. a
 value resolved from Secret Manager outside Terraform, never Terraform
 state) is the source of truth for the current shared secret value.

 Known limitation carried over from the same precedent (see file header
 comment #2): Terraform cannot mark one nested object attribute inside a
 `map(object({...}))` as `sensitive` independently of the rest of the
 map, so `shared_secret_wo` itself carries no `sensitive` flag here —
 the entire `tunnels` variable is deliberately not marked sensitive
 either, to avoid redacting non-secret fields (router, peer_ip,
 cipher_suite,...) from plan output.

 ---
 ### `cipher_suite` (optional object, default `null` — GCP's own default
 cipher/algorithm selection applies when omitted)

 {
 phase1 = { encryption = ["AES-CBC-256"], integrity = ["HMAC-SHA2-256-128"], prf = ["PRF-HMAC-SHA2-256"], dh = ["Group-14"] }
 phase2 = { encryption = ["AES-CBC-128"], integrity = ["HMAC-SHA2-256-128"], pfs = ["Group-14"] }
 }

 Mirrors the live schema's `cipher_suite.phase1`/`phase2` nested blocks
 field-for-field (`phase1`: encryption/integrity/prf/dh; `phase2`:
 encryption/integrity/pfs — note `pfs`, not `dh`, on phase2). Leave
 `null` to accept GCP's own default cipher/algorithm selection. The
 legal per-field algorithm name lists are not validated here — see file
 header comment #6.

 **`labels`** (optional per-tunnel, default `{}`) — confirmed supported
 on `google_compute_vpn_tunnel` ("Labels to apply to this VpnTunnel"),
 independent of the gateway's own `labels` variable above; same GCP
 label-format validation applies.

 **`timeouts`** (optional per-tunnel, default `null`) — per-tunnel
 create/update/delete timeouts (20 minutes default each, confirmed),
 independent of the gateway's own module-level `timeouts` variable.
 EOT
 type = map(object({
 vpn_gateway_interface = number
 peer_external_gateway = optional(string)
 peer_external_gateway_interface = optional(number)
 peer_gcp_gateway = optional(string)
 router = optional(string)
 peer_ip = optional(string)
 ike_version = optional(number, 2)
 local_traffic_selector = optional(list(string), [])
 remote_traffic_selector = optional(list(string), [])
 description = optional(string)

 shared_secret_wo = optional(string)
 shared_secret_wo_version = optional(number)

 cipher_suite = optional(object({
 phase1 = optional(object({
 encryption = optional(list(string), [])
 integrity = optional(list(string), [])
 prf = optional(list(string), [])
 dh = optional(list(string), [])
 }))
 phase2 = optional(object({
 encryption = optional(list(string), [])
 integrity = optional(list(string), [])
 pfs = optional(list(string), [])
 }))
 }))

 labels = optional(map(string), {})
 timeouts = optional(object({
 create = optional(string)
 update = optional(string)
 delete = optional(string)
 }))
 }))
 default = {}

 validation {
 condition = alltrue([
 for k, v in var.tunnels: contains([0, 1], v.vpn_gateway_interface)
 ])
 error_message = "tunnels: each entry's vpn_gateway_interface must be 0 or 1 — an HA VPN gateway always provisions exactly two fixed interfaces."
 }

 validation {
 condition = alltrue([
 for k, v in var.tunnels: contains([1, 2], v.ike_version)
 ])
 error_message = "tunnels: each entry's ike_version must be 1 or 2."
 }

 validation {
 condition = alltrue([
 for k, v in var.tunnels: (v.peer_external_gateway != null) != (v.peer_gcp_gateway != null)
 ])
 error_message = "tunnels: each entry must set exactly one of peer_external_gateway or peer_gcp_gateway — never both, never neither."
 }

 validation {
 condition = alltrue([
 for k, v in var.tunnels: v.peer_external_gateway_interface == null || v.peer_external_gateway != null
 ])
 error_message = "tunnels: peer_external_gateway_interface requires peer_external_gateway to also be set."
 }

 validation {
 condition = alltrue([
 for k, v in var.tunnels: v.peer_ip == null || can(regex("^[0-9]{1,3}[.][0-9]{1,3}[.][0-9]{1,3}[.][0-9]{1,3}$", v.peer_ip))
 ])
 error_message = "tunnels: each entry's peer_ip, when set, must be an IPv4 dotted-quad address (e.g. \"203.0.113.1\") — only IPv4 is supported for this argument."
 }

 validation {
 condition = alltrue([
 for k, v in var.tunnels: alltrue([
 for lk, lv in v.labels: can(regex("^[a-z][a-z0-9_-]{0,62}$", lk)) && can(regex("^[a-z0-9_-]{0,63}$", lv))
 ])
 ])
 error_message = "tunnels: each entry's labels keys must start with a lowercase letter and contain only lowercase letters, numbers, underscores, or hyphens (max 63 chars); values must match the same character set (max 63 chars)."
 }
}
