# SCOPE.md — terraform-google-cloud-vpn

> Finalized against the actual `.tf` files (verified 2026-07-12, `hashicorp/google` resolved to
> 7.39.0, providerDocID `12683404` / `12683529`). Supersedes the pre-authoring draft — see
> "Resolved during authoring" at the bottom for what changed and why.

## Design intent

Provisions a single HA VPN gateway (`google_compute_ha_vpn_gateway.this`) together with its
`for_each`-managed VPN tunnels (`google_compute_vpn_tunnel`, `for_each` over `var.tunnels`), for
hybrid on-prem (or GCP-to-GCP) connectivity. A gateway with zero tunnels is a degenerate deployment
(the gateway exists but establishes no connectivity), and every tunnel conceptually belongs to
exactly one gateway, so the two are managed as one coherent unit. The gateway's two interfaces
(interface `0` and interface `1`) are provisioned automatically by GCP the instant the gateway
resource is created — a fixed, built-in redundancy pair, never a caller-configured `for_each`
collection — and each tunnel in `var.tunnels` selects one of those two fixed interface ids rather
than this module creating interfaces itself.

## In scope

- `google_compute_ha_vpn_gateway.this` (single keystone resource).
- `google_compute_vpn_tunnel.tunnels` (`for_each` over `var.tunnels`, a `map(object(...))` keyed by
  tunnel name).

## Out of scope / consumed by id

- The VPC network the gateway attaches to — owned by `terraform-google-vpc-network`, consumed here as
  `var.network` (`self_link`).
- The Cloud Router used for BGP dynamic routing on a given tunnel — owned by
  `terraform-google-cloud-router`, consumed by reference (`router` id/self_link) as an optional per-tunnel
  field; this module never creates a Cloud Router itself.
- The peer-side device configuration (an on-prem VPN appliance, or another cloud's VPN gateway) —
  entirely outside Terraform/GCP. The caller must configure the peer device using this module's
  gateway interface IP outputs and the shared secret/IKE parameters supplied in `var.tunnels`; this
  module cannot verify or configure the peer side, and `terraform validate`/`plan` cannot confirm
  the tunnel actually establishes at the network layer.
- A second `google_compute_ha_vpn_gateway` for a GCP-to-GCP peering scenario
  (`peer_gcp_gateway`) — if the peer is itself a GCP HA VPN gateway, the caller runs this module
  twice (once per side) and cross-wires each instance's gateway id/self_link into the other's
  `peer_gcp_gateway` tunnel field. This module does not orchestrate that pairing.
- Static external IP address reservations (`google_compute_address`) and Cloud Interconnect
  attachments — the `vpn_interfaces`/`interconnect_attachment` path on
  `google_compute_ha_vpn_gateway` (used only for the distinct Encrypted-Interconnect-over-IPsec
  feature) is not modeled by this module in v1.0.0; see Design decisions.
- Static route creation (`google_compute_route` with `next_hop_vpn_tunnel`) for policy-based/
  static-routing tunnels — not in the current Casey's catalog; a future module would consume this
  module's `tunnel_self_links` output.

## Consumes

| Input | Type | Source module |
|---|---|---|
| `network` | `string` (`.id` confirmed form — the live schema's own executable example uses `google_compute_network.network1.id`; `.self_link` also accepted) | `terraform-google-vpc-network` |
| `tunnels[*].router` (optional, per-tunnel) | `string` (`id` or `self_link`) | `terraform-google-cloud-router` |

## 🔑 Required IAM Roles

- `roles/compute.networkAdmin` — create, update, and delete the HA VPN gateway and its VPN tunnels
  on the target project. This is the only role confirmed for this module.

## ☁️ GCP Prerequisites

- `compute.googleapis.com` API enabled on the target project (via `terraform-google-project-services`,
  applied before this module).
- The target VPC network (from `terraform-google-vpc-network`) must already exist — this module does not
  create it, only attaches to it via `var.network`.
- If any tunnel uses dynamic (BGP) routing, the referenced Cloud Router (from
  `terraform-google-cloud-router`) must already exist, in the same region and attached to the same
  network as this module's gateway.
- No standard org policy is known to specifically block HA VPN gateway creation. Confirm
  regional Cloud VPN quota (gateways per region, tunnels per gateway) is not already exhausted in
  the target project — an `apply`-time-only failure mode, invisible to `terraform validate`.

## Emits

| Output | Description | Consumed by |
|---|---|---|
| `id` | HA VPN gateway resource id | Any module/composition referencing the gateway by Terraform-internal id |
| `self_link` | HA VPN gateway self-link (URL form) | Future modules/compositions referencing this gateway by URL |
| `interface_0_ip_address` | External IP address of gateway interface `0` | Caller's peer-side (on-prem device) configuration — the address the peer device dials/expects traffic from |
| `interface_1_ip_address` | External IP address of gateway interface `1` | Caller's peer-side (on-prem device) configuration — the second, redundant interface's address |
| `tunnel_ids` | Map of tunnel key (name) → tunnel id | Diagnostic/reference use |
| `tunnel_self_links` | Map of tunnel key (name) → tunnel self_link | A future static-route module's `next_hop_vpn_tunnel` field, or diagnostics |

## Provider gotchas

- An HA VPN gateway always provisions **exactly two interfaces** (id `0` and id `1`) the moment it
  is created — fixed GCP behavior, not a caller choice. This module never models the interface pair
  as a `for_each` collection; each tunnel in `var.tunnels` selects which fixed interface it uses via
  `vpn_gateway_interface` (`0` or `1`).
- `shared_secret` is confirmed **sensitive in the live schema's own text** ("this property is
  sensitive and will not be displayed in the plan") — but the live v7.39.0 schema also exposes
  `shared_secret_wo`/`shared_secret_wo_version` (a write-only argument pair, Terraform >= 1.11,
  never persisted to state). The schema additionally confirms the two are mutually exclusive:
  "One of `shared_secret` or `shared_secret_wo` can only be set." Per this library's own precedent
  (`terraform-google-cloud-sql-instance`'s `root_password_wo`/`users[*].password_wo`), a plain
  `sensitive = true` variable only suppresses CLI/plan output — it does **not** stop Terraform from
  writing the plaintext value into the state file. This module implements the write-only pair
  exclusively and does not expose a plaintext `shared_secret` argument at all (see Design
  decisions). Note also: Terraform's `sensitive` flag can only be applied to a whole `variable`
  block, not to one nested attribute inside `var.tunnels` (a `map(object({...}))`), so
  `shared_secret_wo` itself carries no `sensitive` marking — the same limitation
  `terraform-google-cloud-sql-instance` already accepted for `users[*].password_wo`.
- `cipher_suite.phase1` and `cipher_suite.phase2` are NOT symmetric: `phase1` supports
  `encryption`/`integrity`/`prf`/`dh`, while `phase2` supports `encryption`/`integrity`/`pfs`
  (Perfect Forward Secrecy groups) instead of `dh`. Confirmed against the live schema — a caller
  copying a `phase1` shape into `phase2` (or vice versa) would fail at `apply`, not `plan`, since
  the field names are what Terraform validates, not their semantic role.
- `ike_version` and the peer-side device's IKE/BGP session parameters are the most common source of
  a tunnel that creates successfully in Terraform (`plan` and `apply` both succeed) but never
  actually establishes at the network layer — this is a plan-only library; `terraform validate`/
  `plan` cannot catch a misconfigured peer device or a BGP session that never comes up. Document
  this explicitly in the module's README Testing section.
- `gateway_name` (the gateway's `name` argument), `network`, and `region` are force-new per
  this module suite's blanket name/region/zone/project-are-force-new note — changing any of them destroys
  and recreates the gateway, and transitively every tunnel attached to it. `region` is confirmed
  Optional in the live schema (falls back to the provider's own configured region when unset).
- `labels` and `timeouts` are confirmed present on **both** resources (unlike
  `terraform-google-cloud-router`, where neither `google_compute_router` nor `google_compute_router_nat`
  exposes `labels` at all) — 20-minute create/update/delete timeout default on both.
- `deletion_policy` (`DELETE`/`ABANDON`/`PREVENT`, provider default `"DELETE"`) is confirmed present
  on both the gateway and the tunnel (mirroring `terraform-google-cloud-sql-instance`'s own finding on
  `google_sql_database_instance` et al.) but is not modeled as a variable in v1.0.0 — left at the
  provider's own default on both resources.
- `vpn_gateway` + `vpn_gateway_interface` (the HA VPN path this module uses) and
  `target_vpn_gateway` (the older, non-HA `google_compute_vpn_gateway` path) are mutually exclusive
  on `google_compute_vpn_tunnel`. This module's tunnels always populate `vpn_gateway` +
  `vpn_gateway_interface` + exactly one of `peer_external_gateway`/`peer_gcp_gateway`, and never
  `target_vpn_gateway`.
- Exactly one of `peer_external_gateway` (+ `peer_external_gateway_interface`) or
  `peer_gcp_gateway` should be set per tunnel, matching whether the peer is a non-GCP on-prem
  device or another GCP HA VPN gateway. Enforce this with a `validation {}` block on `var.tunnels`
  rather than relying on documentation alone.
- IAM propagation lag: a composition that grants `roles/compute.networkAdmin` immediately before
  this module's apply may see a transient permission-denied error for up to ~60 seconds after the
  grant (house-wide GCP IAM note).

## Design decisions

- The gateway's two interfaces are never exposed as a `for_each`-managed child collection — GCP
  provisions them as a fixed, atomic pair on gateway creation, so modeling them as anything other
  than two named outputs (`interface_0_ip_address`, `interface_1_ip_address`) would misrepresent the
  resource's actual shape.
- `vpn_interfaces` (the Encrypted-Interconnect-over-IPsec path) is out of scope for v1.0.0 — a
  materially different, niche connectivity pattern (Cloud Interconnect + IPsec, not standard
  Internet-facing HA VPN) that would need its own dedicated variable schema; adding it later is a
  non-breaking additive change (a new optional variable), not a redesign.
- **`shared_secret` is modeled write-only only** — `shared_secret_wo`/`shared_secret_wo_version`,
  never a plain `shared_secret` argument — mirroring `terraform-google-cloud-sql-instance`'s password
  precedent exactly. The tradeoff, stated plainly: write-only values are never read back from the
  API, so Terraform cannot detect a secret change on its own — the caller must increment the paired
  `shared_secret_wo_version` integer to trigger an update, and the caller's own secret-management
  tooling (not Terraform state) is the source of truth for the current shared secret.
- `router` is optional per-tunnel, not required at the module level, because a policy-based/
  static-routing tunnel (using `local_traffic_selector`/`remote_traffic_selector` instead of BGP) is
  a valid, supported configuration that needs no Cloud Router at all.
- `params.resource_manager_tags` (present on both the gateway and tunnel schemas) is omitted from
  v1.0.0 — Resource Manager Tag bindings are a distinct governance mechanism with no dedicated Casey's
  module yet in the current catalog; adding it later is additive, not a redesign.
- Every tunnel's `region` argument is wired in `main.tf` directly to
  `google_compute_ha_vpn_gateway.this.region` — never a separate per-tunnel variable — so a tunnel
  can never end up in a different region than its gateway by construction.
- `network`'s confirmed form is `.id`: the live schema's own executable example sets
  `network = google_compute_network.network1.id`, so `.id` is documented as the recommended form
  per this library's "executable example wins over prose" rule (`.self_link` is also accepted).
- Extension validations beyond the module's original authoring brief, added because they catch
  real, confirmed plan-time-catchable mistakes: `ike_version` restricted to `[1, 2]`; `peer_ip`
  restricted to an IPv4 dotted-quad shape (the schema states only IPv4 is supported here);
  `peer_external_gateway_interface` requires `peer_external_gateway` to also be set; per-tunnel
  `labels` validated against the same GCP label-format rule as the gateway's own `labels`.

## Resolved during authoring (deltas from the pre-authoring draft)

- **`region` variable added to the gateway — not in the original scaffold's variable list.** The
  live schema documents `region` as "(Optional) The region this gateway should sit in," a genuine
  resource-level argument rather than a provider-level override — the same exception
  `terraform-google-cloud-router` relies on for its own `region` variable. This module's own Provider
  gotchas text already asserted `region` is force-new on the gateway, which presupposes the
  variable exists; adding it closes that gap. Every tunnel's `region` is derived from the gateway's
  own attribute, never a separate per-tunnel input.
- **`deletion_policy` confirmed present on both resources, deliberately left unmodeled.** Not
  flagged in the pre-authoring draft; discovered during initial-authoring grounding (mirroring the same
  field `terraform-google-cloud-sql-instance` found on `google_sql_database_instance`). Left at the
  provider's default (`"DELETE"`) on both the gateway and every tunnel — a non-breaking future
  addition if caller control is ever needed.
- **`cipher_suite.phase2` uses `pfs`, not `dh` — confirmed asymmetric with `phase1`.** Not called
  out in the pre-authoring draft's brief; modeled field-for-field once confirmed via
  the live provider schema.
- **`network`'s `.id` form confirmed via the live schema's own executable example**, not merely
  assumed from the Consumes table's "self_link or id" framing.
- **Four extension validations added** (`ike_version`, `peer_ip` IPv4 shape,
  `peer_external_gateway_interface` requiring `peer_external_gateway`, per-tunnel `labels` format) —
  all confirmed-safe, closed-format checks the type system cannot express on its own, none
  contradicted by the fetched schema text.
