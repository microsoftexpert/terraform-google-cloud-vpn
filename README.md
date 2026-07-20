# ☁️ Google Cloud **Cloud VPN (HA VPN Gateway)** Terraform Module

> Provisions a single HA VPN gateway (`google_compute_ha_vpn_gateway`) together with its
> `for_each`-managed VPN tunnels (`google_compute_vpn_tunnel`), for hybrid on-prem or GCP-to-GCP
> connectivity. Targets `hashicorp/google ~> 7.0`, Terraform `>= 1.12.0`.

![Terraform](https://img.shields.io/badge/Terraform-%3E%3D1.12.0-7B42BC?logo=terraform&logoColor=white)
![Provider](https://img.shields.io/badge/google-~%3E7.0-4285F4?logo=googlecloud&logoColor=white)
![Module Version](https://img.shields.io/badge/module-v1.0.0-1F6FEB)
![Module Type](https://img.shields.io/badge/type-Composite-8957E5)
![Resources](https://img.shields.io/badge/resources-2_resources-2E7D32)
![Posture](https://img.shields.io/badge/posture-plan--only-174EA6)

---

## 🧩 Overview

- 🌉 Provisions one `google_compute_ha_vpn_gateway.this` — the GCP resource behind the "Cloud VPN"
 product's HA (High Availability) path, offering a 99.99% SLA when both interfaces are used.
- 🔀 Manages any number of `google_compute_vpn_tunnel.tunnels` via `for_each` over `var.tunnels`,
 each one selecting which of the gateway's two fixed interfaces (`0` or `1`) it uses.
- 🧷 The gateway's two interfaces are **fixed, automatically-provisioned by GCP the instant the
 gateway is created** — never a caller-configured `for_each` collection. This module reads them
 back as computed attributes, it does not model them as an input.
- 🔒 **No plaintext `shared_secret` argument exists anywhere in this module.** Only
 `shared_secret_wo`/`shared_secret_wo_version` (write-only, Terraform >= 1.11) are modeled,
 mirroring `terraform-google-cloud-sql-instance`'s `root_password_wo`/`password_wo` precedent exactly.
- 🧭 Supports both non-GCP on-prem peers (`peer_external_gateway`) and GCP-to-GCP peering
 (`peer_gcp_gateway`), and both BGP dynamic routing (via an optional Cloud Router) and
 policy-based/static routing (via traffic selectors).

> 💡 **Why it matters:** an HA VPN gateway and its tunnels are the control-plane and data-plane
> resources behind hybrid connectivity — get the interface/peer-gateway pairing wrong and the
> tunnel either fails to create or creates successfully but never actually passes traffic. This
> library is plan-only: `terraform validate`/`plan` can catch a malformed interface selection or a
> missing peer-gateway reference, but it **cannot** confirm a tunnel actually establishes at the
> network layer — see 🧪 Testing.

---

## ❤️ Support this project

If these Terraform modules have been helpful to you or your organization, I'd appreciate your support in any of the following ways:

- ⭐ **Star this repository** to help others discover this Terraform module.
- 🤝 **Connect with me on LinkedIn:** [linkedin.com/in/microsoftexpert](https://www.linkedin.com/in/microsoftexpert)
- ☕ **Buy me a coffee:** [buymeacoffee.com/microsoftexpert](https://buymeacoffee.com/microsoftexpert)

Whether it's a star, a professional connection, or a coffee, every gesture helps keep these modules actively maintained and continually improving. Thank you for being part of the community!

---

## 🗺️ Where this fits

```mermaid
graph LR
 PS["terraform-google-project-services"]:::external
 VPC["terraform-google-vpc-network"]:::keystoneSibling
 ROUTER["terraform-google-cloud-router"]:::optionalSibling
 THIS["terraform-google-cloud-vpn"]:::thisModule
 PEER["Peer-side network\n(on-prem VPN device, or a 2nd\ninstance of this module for GCP-to-GCP)"]:::external
 FUT["Future: static-route module\n(next_hop_vpn_tunnel)"]:::future

 PS -. "enables compute.googleapis.com (informal prerequisite)".-> THIS
 VPC -- "network id / self_link consumed as var.network" --> THIS
 ROUTER -. "router id/self_link (BGP tunnels only)".-> THIS
 THIS -. "gateway interface IPs + shared secret (out-of-band)".-> PEER
 THIS -. "tunnel self_link consumed by (future, not yet in catalog)".-> FUT

 classDef thisModule fill:#4285F4,color:#ffffff,stroke:#174EA6,stroke-width:1px;
 classDef keystoneSibling fill:#174EA6,color:#ffffff,stroke:#174EA6,stroke-width:1px;
 classDef optionalSibling fill:#E8EAED,color:#202124,stroke:#174EA6,stroke-width:1px;
 classDef external fill:#E8EAED,color:#202124,stroke:#9AA0A6,stroke-width:1px,stroke-dasharray: 3 3;
 classDef future fill:#E8EAED,color:#202124,stroke:#9AA0A6,stroke-width:1px,stroke-dasharray: 3 3;
```

`terraform-google-project-services` (external, dashed) must have already enabled `compute.googleapis.com`
before this module applies. `terraform-google-vpc-network`'s `id`/`self_link` output is this module's
only **required** cross-module input (`var.network`). `terraform-google-cloud-router` is drawn as an
optional sibling (solid-neutral, not dashed-external) because it is a real, in-catalog module, but
its output only feeds `var.tunnels[*].router` for BGP-routed tunnels — a policy-based/static-routing
tunnel needs no router at all. The peer-side network — an on-prem VPN appliance, or a second
instance of this same module for a GCP-to-GCP scenario — is drawn as an external node because it is
entirely outside Terraform/GCP: the caller configures it out-of-band using this module's gateway
interface IP outputs and the shared secret/IKE parameters supplied in `var.tunnels`. **No sibling
module currently consumes this module's tunnel outputs** — a future static-route module
(`google_compute_route` with `next_hop_vpn_tunnel`) is the only identified candidate, shown dashed
as a documented future consumer, not a shipped dependency.

---

## 🧬 What this builds

```mermaid
graph LR
 subgraph Inputs
 A["var.gateway_name"]
 B["var.network"]
 C["var.region"]
 D["var.stack_type"]
 E["var.gateway_ip_version"]
 F["var.labels"]
 G["var.timeouts"]
 H["var.tunnels (map)"]
 end

 GW["google_compute_ha_vpn_gateway.this\n(2 fixed interfaces: id 0, id 1 —\nauto-provisioned, never for_each)"]:::thisModule
 TUN["google_compute_vpn_tunnel.tunnels\n(for_each over var.tunnels,\nvpn_gateway_interface selects 0 or 1)"]:::childResource

 A --> GW
 B --> GW
 C --> GW
 D --> GW
 E --> GW
 F --> GW
 G --> GW

 GW -- "vpn_gateway = this.id, region = this.region" --> TUN
 H -- "tunnel config" --> TUN

 GW --> O1["output: id"]
 GW --> O2["output: self_link"]
 GW --> O3["output: interface_0_ip_address"]
 GW --> O4["output: interface_1_ip_address"]
 TUN --> O5["output: tunnel_ids"]
 TUN --> O6["output: tunnel_self_links"]

 classDef thisModule fill:#4285F4,color:#ffffff,stroke:#174EA6,stroke-width:1px;
 classDef childResource fill:#8957E5,color:#ffffff,stroke:#174EA6,stroke-width:1px;
```

**Resource inventory:**

| Resource | Cardinality | Notes |
|---|---|---|
| `google_compute_ha_vpn_gateway.this` | Exactly 1 | Keystone; always provisions exactly two fixed interfaces (id `0`, id `1`) |
| `google_compute_vpn_tunnel.tunnels` | 0..n (`for_each` over `var.tunnels`) | Each entry selects one of the gateway's two fixed interfaces via `vpn_gateway_interface` |

---

## ✅ Provider / Versions

| Requirement | Value |
|---|---|
| Terraform | `>= 1.12.0` |
| `hashicorp/google` provider | `~> 7.0` (resolved `7.39.0` at authoring time) |
| Provider block | None — the caller configures `google` (project, region/zone, auth) |

**Schema notes that bite** (verified against `hashicorp/google` v7.39.0 via `terraform-registry`,
providerDocID `12683404` / `12683529`):

- **An HA VPN gateway always provisions exactly two interfaces (id `0`, id `1`) the instant it is
 created.** This is fixed GCP behavior, not a caller choice — this module never models the
 interface pair as a `for_each` collection; each tunnel selects one via `vpn_gateway_interface`.
- **`shared_secret_wo` is the only modeled secret-handling path.** Confirmed live schema text: "One
 of `shared_secret` or `shared_secret_wo` can only be set." This module never exposes the
 plaintext `shared_secret` argument at all.
- **`peer_external_gateway` and `peer_gcp_gateway` are mutually exclusive per tunnel** — exactly one
 must be set, matching whether the peer is a non-GCP on-prem device or another GCP HA VPN gateway.
 Enforced by this module's `validation {}` block, not left to an API-time surprise.
- **`terraform validate`/`plan` cannot confirm a tunnel actually establishes at the network layer.**
 A misconfigured `ike_version`, cipher suite, or peer-side BGP session is invisible to this
 plan-only library — the tunnel resource creates successfully in Terraform while never actually
 passing traffic. See 🧪 Testing.
- **`vpn_gateway` + `vpn_gateway_interface` (the HA path this module uses) and `target_vpn_gateway`
 (the older, non-HA `google_compute_vpn_gateway` path) are mutually exclusive** on
 `google_compute_vpn_tunnel`. This module's tunnels always populate the HA path, never
 `target_vpn_gateway`.
- **`gateway_name`, `network`, and `region` are force-new** on the gateway — changing any of them
 destroys and recreates the gateway, and transitively every tunnel attached to it.
- **Both resources support `labels` and `timeouts`** (confirmed on both — unlike
 `terraform-google-cloud-router`, where neither `google_compute_router` nor `google_compute_router_nat`
 exposes `labels` at all). Timeouts default to 20 minutes for create/update/delete on both.

---

## 🔑 Required IAM Roles

- `roles/compute.networkAdmin` — create, update, and delete the HA VPN gateway and its VPN tunnels
 on the target project. This is the only role confirmed for this module.

---

## ☁️ GCP Prerequisites

- `compute.googleapis.com` API enabled on the target project (via `terraform-google-project-services`,
 applied before this module).
- The target VPC network (from `terraform-google-vpc-network`) must already exist — this module only
 attaches to it via `var.network`, it does not create it.
- If any tunnel uses dynamic (BGP) routing, the referenced Cloud Router (from
 `terraform-google-cloud-router`) must already exist, in the same region and attached to the same
 network as this module's gateway.
- No standard org policy is known to specifically block HA VPN gateway creation. Confirm
 regional Cloud VPN quota (gateways per region, tunnels per gateway) is not already exhausted in
 the target project — an `apply`-time-only failure mode, invisible to `terraform validate`.

---

## 📁 Module Structure

```
terraform-google-cloud-vpn/
├── providers.tf # required_providers (hashicorp/google ~> 7.0) + required_version — no provider {} block
├── variables.tf # gateway_name, network, region, description, stack_type, gateway_ip_version, labels, timeouts, tunnels
├── main.tf # google_compute_ha_vpn_gateway.this + google_compute_vpn_tunnel.tunnels (for_each)
├── outputs.tf # id, self_link, name, interface_0_ip_address, interface_1_ip_address, tunnel_ids, tunnel_self_links
├── README.md # this file
├── SCOPE.md # cross-module contract
└── examples/ # runnable example matching the Quick Start below
```

---

## ⚙️ Quick Start

```hcl
module "cloud_vpn" {
  source = "git::https://github.com/microsoftexpert/terraform-google-cloud-vpn.git?ref=v1.0.0"

  gateway_name = "prod-use1-vpn-gw"
  network      = module.vpc_network.id
  region       = "us-east1"
}
```

The caller's root module configures the `google` provider (project, region/zone, and authentication
via ADC, Workload Identity Federation, or a service account key supplied out-of-band) — this module
accepts none of those as variables. This minimal call creates a working, degenerate gateway with
zero tunnels — see Example 1 for why that is a valid starting point.

---

## 🔌 Cross-Module Contract

**Consumes**

| Input | Type | Source module |
|---|---|---|
| `network` | `string` (`id` or `self_link`) | `terraform-google-vpc-network` |
| `tunnels[*].router` (optional, per-tunnel) | `string` (`id` or `self_link`) | `terraform-google-cloud-router` |

**Emits**

| Output | Description | Consumed by |
|---|---|---|
| `id` | HA VPN gateway resource id | Any module/composition referencing the gateway by Terraform-internal id |
| `self_link` | HA VPN gateway self-link (URL form) | Future modules/compositions referencing this gateway by URL |
| `interface_0_ip_address` | External IP address of gateway interface `0` | Caller's peer-side (on-prem device) configuration |
| `interface_1_ip_address` | External IP address of gateway interface `1` | Caller's peer-side (on-prem device) configuration, redundant interface |
| `tunnel_ids` | Map of tunnel key (name) → tunnel id | Diagnostic/reference use |
| `tunnel_self_links` | Map of tunnel key (name) → tunnel self_link | A future static-route module's `next_hop_vpn_tunnel` field, or diagnostics |

---

## 📚 Example Library

<details><summary><strong>1 · Minimal gateway — zero tunnels</strong></summary>

```hcl
module "cloud_vpn" {
  source = "git::https://github.com/microsoftexpert/terraform-google-cloud-vpn.git?ref=v1.0.0"

  gateway_name = "prod-use1-vpn-gw"
  network      = module.vpc_network.id
  region       = "us-east1"
}
```

> 💡 A gateway with zero tunnels is a valid, degenerate deployment — the gateway exists and its two
> interface IPs are allocated, but no connectivity is established yet. Useful as a first `apply`
> that hands the interface IP outputs to a network engineer configuring the peer-side device, with
> tunnels added in a follow-up `apply` once the peer side is ready.
</details>

<details><summary><strong>2 · Single on-prem tunnel, BGP-routed via Cloud Router</strong></summary>

```hcl
module "cloud_vpn" {
  source = "git::https://github.com/microsoftexpert/terraform-google-cloud-vpn.git?ref=v1.0.0"

  gateway_name = "prod-use1-vpn-gw"
  network      = module.vpc_network.id
  region       = "us-east1"

  tunnels = {
    "to-onprem-primary" = {
      vpn_gateway_interface = 0
      peer_external_gateway = google_compute_external_vpn_gateway.onprem.id
      router                = module.cloud_router.id
      peer_ip               = "203.0.113.1"

      shared_secret_wo         = var.onprem_primary_shared_secret
      shared_secret_wo_version = 1
    }
  }
}
```

> ⚠️ `shared_secret_wo` must be supplied out-of-band by the caller's own secret-management tooling
> (e.g. resolved from Secret Manager into a root-module variable, as `var.onprem_primary_shared_secret`
> is here) — this module never generates, stores, or defaults a shared secret value.
>
> 🔒 This module never exposes a plaintext `shared_secret` argument at all — only the write-only
> `shared_secret_wo`/`shared_secret_wo_version` pair, mirroring
> `terraform-google-cloud-sql-instance`'s `root_password_wo`/`password_wo` precedent exactly. Marking a
> field `sensitive = true` only suppresses CLI output; it does not stop Terraform from writing the
> plaintext value into the state file. Write-only arguments are never persisted to state and never
> read back from the API — increment `shared_secret_wo_version` whenever the secret value changes.
</details>

<details><summary><strong>3 · Policy-based (static-routing) tunnel — no Cloud Router</strong></summary>

```hcl
module "cloud_vpn" {
  source = "git::https://github.com/microsoftexpert/terraform-google-cloud-vpn.git?ref=v1.0.0"

  gateway_name = "prod-use1-vpn-gw"
  network      = module.vpc_network.id
  region       = "us-east1"

  tunnels = {
    "to-onprem-static" = {
      vpn_gateway_interface = 0
      peer_external_gateway = google_compute_external_vpn_gateway.onprem.id
      peer_ip               = "203.0.113.5"

      local_traffic_selector  = ["10.0.0.0/16"]
      remote_traffic_selector = ["192.168.50.0/24"]

      shared_secret_wo         = var.onprem_static_shared_secret
      shared_secret_wo_version = 1
    }
  }
}
```

> ℹ️ `router` is left unset — a policy-based/static-routing tunnel using
> `local_traffic_selector`/`remote_traffic_selector` is a valid, supported configuration that needs
> no Cloud Router at all (see SCOPE.md's Design decisions).
</details>

<details><summary><strong>4 · IPv4/IPv6 dual-stack gateway with labels</strong></summary>

```hcl
module "cloud_vpn" {
  source = "git::https://github.com/microsoftexpert/terraform-google-cloud-vpn.git?ref=v1.0.0"

  gateway_name       = "prod-use1-vpn-gw-dualstack"
  network            = module.vpc_network.id
  region             = "us-east1"
  stack_type         = "IPV4_IPV6"
  gateway_ip_version = "IPV4"

  labels = {
    environment = "prod"
    team        = "network-eng"
  }
}
```

> ℹ️ `stack_type = "IPV4_IPV6"` enables dual-stack traffic on the gateway's interfaces;
> `gateway_ip_version` controls the IP family of the interface addresses themselves and is
> independent of `stack_type`.
</details>

<details><summary><strong>5 · Redundant pair — both fixed interfaces to the same on-prem peer</strong></summary>

```hcl
module "cloud_vpn" {
  source = "git::https://github.com/microsoftexpert/terraform-google-cloud-vpn.git?ref=v1.0.0"

  gateway_name = "prod-use1-vpn-gw"
  network      = module.vpc_network.id
  region       = "us-east1"

  tunnels = {
    "to-onprem-if0" = {
      vpn_gateway_interface           = 0
      peer_external_gateway           = google_compute_external_vpn_gateway.onprem.id
      peer_external_gateway_interface = 0
      router                          = module.cloud_router.id
      peer_ip                         = "203.0.113.1"

      shared_secret_wo         = var.onprem_shared_secret_if0
      shared_secret_wo_version = 1
    }
    "to-onprem-if1" = {
      vpn_gateway_interface           = 1
      peer_external_gateway           = google_compute_external_vpn_gateway.onprem.id
      peer_external_gateway_interface = 1
      router                          = module.cloud_router.id
      peer_ip                         = "203.0.113.2"

      shared_secret_wo         = var.onprem_shared_secret_if1
      shared_secret_wo_version = 1
    }
  }
}
```

> 💡 This is the standard HA VPN redundancy pattern: one tunnel per gateway interface, each paired
> with the matching interface on the on-prem `google_compute_external_vpn_gateway` resource, giving
> the 99.99% SLA GCP documents for HA VPN when both interfaces are actively used.
</details>

<details><summary><strong>6 · GCP-to-GCP peering via peer_gcp_gateway</strong></summary>

```hcl
module "cloud_vpn" {
  source = "git::https://github.com/microsoftexpert/terraform-google-cloud-vpn.git?ref=v1.0.0"

  gateway_name = "prod-use1-vpn-gw"
  network      = module.vpc_network.id
  region       = "us-east1"

  tunnels = {
    "to-shared-services-vpc" = {
      vpn_gateway_interface = 0
      peer_gcp_gateway      = module.cloud_vpn_shared_services.id
      router                = module.cloud_router.id

      shared_secret_wo         = var.shared_services_shared_secret
      shared_secret_wo_version = 1
    }
  }
}
```

> ℹ️ `peer_gcp_gateway` references a **second instance of this same module** applied on the peer
> side (e.g. `module.cloud_vpn_shared_services`, a separate `terraform-google-cloud-vpn` instance in
> another project). This module does not orchestrate that pairing — the caller must apply both
> instances and cross-wire each one's `id`/`self_link` into the other's `peer_gcp_gateway` field
> (see SCOPE.md's Out of scope section).
</details>

<details><summary><strong>7 · Custom cipher suite (phase1/phase2)</strong></summary>

```hcl
module "cloud_vpn" {
  source = "git::https://github.com/microsoftexpert/terraform-google-cloud-vpn.git?ref=v1.0.0"

  gateway_name = "prod-use1-vpn-gw"
  network      = module.vpc_network.id
  region       = "us-east1"

  tunnels = {
    "to-onprem-strict-cipher" = {
      vpn_gateway_interface = 0
      peer_external_gateway = google_compute_external_vpn_gateway.onprem.id
      router                = module.cloud_router.id
      peer_ip               = "203.0.113.10"

      cipher_suite = {
        phase1 = {
          encryption = ["AES-CBC-256"]
          integrity  = ["HMAC-SHA2-256-128"]
          prf        = ["PRF-HMAC-SHA2-256"]
          dh         = ["Group-14"]
        }
        phase2 = {
          encryption = ["AES-CBC-128"]
          integrity  = ["HMAC-SHA2-256-128"]
          pfs        = ["Group-14"]
        }
      }

      shared_secret_wo         = var.onprem_strict_shared_secret
      shared_secret_wo_version = 1
    }
  }
}
```

> ℹ️ `cipher_suite` mirrors the live schema's `phase1`/`phase2` nested blocks field-for-field — note
> `phase2` uses `pfs`, not `dh`. Leave `cipher_suite` unset (the default across every other example)
> to accept GCP's own default cipher/algorithm selection; the peer-side device must be configured
> with a compatible or matching cipher set for the tunnel to actually establish (invisible to
> `terraform validate`/`plan` — see 🧪 Testing).
</details>

<details><summary><strong>8 · IKEv1 tunnel for a legacy peer device</strong></summary>

```hcl
module "cloud_vpn" {
  source = "git::https://github.com/microsoftexpert/terraform-google-cloud-vpn.git?ref=v1.0.0"

  gateway_name = "prod-use1-vpn-gw"
  network      = module.vpc_network.id
  region       = "us-east1"

  tunnels = {
    "to-legacy-onprem" = {
      vpn_gateway_interface = 0
      peer_external_gateway = google_compute_external_vpn_gateway.legacy_onprem.id
      peer_ip               = "203.0.113.20"
      ike_version           = 1

      local_traffic_selector  = ["10.0.0.0/16"]
      remote_traffic_selector = ["192.168.60.0/24"]

      shared_secret_wo         = var.legacy_onprem_shared_secret
      shared_secret_wo_version = 1
    }
  }
}
```

> ⚠️ `ike_version = 1` is only needed for a peer device that does not support IKEv2 — prefer the
> default (`2`) for any new deployment. GCP's own Cloud VPN documentation recommends IKEv2 for new
> tunnels.
</details>

<details><summary><strong>9 · Multiple tunnels to different peers on the same gateway</strong></summary>

```hcl
module "cloud_vpn" {
  source = "git::https://github.com/microsoftexpert/terraform-google-cloud-vpn.git?ref=v1.0.0"

  gateway_name = "prod-use1-vpn-gw"
  network      = module.vpc_network.id
  region       = "us-east1"

  tunnels = {
    "to-hq-datacenter" = {
      vpn_gateway_interface = 0
      peer_external_gateway = google_compute_external_vpn_gateway.hq_dc.id
      router                = module.cloud_router.id
      peer_ip               = "203.0.113.30"

      shared_secret_wo         = var.hq_dc_shared_secret
      shared_secret_wo_version = 1
    }
    "to-branch-office" = {
      vpn_gateway_interface = 1
      peer_external_gateway = google_compute_external_vpn_gateway.branch_office.id
      router                = module.cloud_router.id
      peer_ip               = "203.0.113.40"

      shared_secret_wo         = var.branch_office_shared_secret
      shared_secret_wo_version = 1
    }
  }
}
```

> ℹ️ Both tunnels share the same gateway but each uses a different fixed interface and connects to a
> different, unrelated peer — a common pattern when one HA VPN gateway serves multiple sites without
> needing per-site gateway redundancy.
</details>

<details><summary><strong>10 · IPv6-only gateway</strong></summary>

```hcl
module "cloud_vpn" {
  source = "git::https://github.com/microsoftexpert/terraform-google-cloud-vpn.git?ref=v1.0.0"

  gateway_name       = "prod-use1-vpn-gw-v6"
  network            = module.vpc_network.id
  region             = "us-east1"
  stack_type         = "IPV6_ONLY"
  gateway_ip_version = "IPV6"
}
```

> ℹ️ `gateway_ip_version = "IPV6"` is required for an IPv6-only gateway's interface addresses to be
> allocated as IPv6. `peer_ip` on any attached tunnel only accepts IPv4 per the live schema — an
> IPv6-only gateway's tunnels still resolve peer connectivity over the gateway's own IP family
> rules, not through this module's `peer_ip` field.
</details>

<details><summary><strong>11 · Per-tunnel labels and custom timeouts</strong></summary>

```hcl
module "cloud_vpn" {
  source = "git::https://github.com/microsoftexpert/terraform-google-cloud-vpn.git?ref=v1.0.0"

  gateway_name = "prod-use1-vpn-gw"
  network      = module.vpc_network.id
  region       = "us-east1"

  tunnels = {
    "to-onprem-primary" = {
      vpn_gateway_interface = 0
      peer_external_gateway = google_compute_external_vpn_gateway.onprem.id
      router                = module.cloud_router.id
      peer_ip               = "203.0.113.1"

      shared_secret_wo         = var.onprem_shared_secret
      shared_secret_wo_version = 1

      labels = {
        site = "hq-datacenter"
      }

      timeouts = {
        create = "30m"
        delete = "30m"
      }
    }
  }
}
```

> ℹ️ Per-tunnel `labels`/`timeouts` are independent of the gateway's own module-level
> `labels`/`timeouts` variables — each resource carries its own schema-supported fields.
</details>

<details><summary><strong>12 · Gateway-level custom timeouts</strong></summary>

```hcl
module "cloud_vpn" {
  source = "git::https://github.com/microsoftexpert/terraform-google-cloud-vpn.git?ref=v1.0.0"

  gateway_name = "prod-use1-vpn-gw"
  network      = module.vpc_network.id
  region       = "us-east1"

  timeouts = {
    create = "30m"
    update = "30m"
    delete = "30m"
  }
}
```

> ℹ️ Raise the gateway's `create` timeout above the 20-minute provider default in projects where
> Cloud VPN gateway provisioning has historically taken longer (e.g. during regional capacity
> constraints) — this is an operational tuning knob, not a correctness concern.
</details>

<details><summary><strong>13 · Rotating an existing tunnel's shared secret</strong></summary>

```hcl
module "cloud_vpn" {
  source = "git::https://github.com/microsoftexpert/terraform-google-cloud-vpn.git?ref=v1.0.0"

  gateway_name = "prod-use1-vpn-gw"
  network      = module.vpc_network.id
  region       = "us-east1"

  tunnels = {
    "to-onprem-primary" = {
      vpn_gateway_interface = 0
      peer_external_gateway = google_compute_external_vpn_gateway.onprem.id
      router                = module.cloud_router.id
      peer_ip               = "203.0.113.1"

      shared_secret_wo         = var.onprem_shared_secret_rotated
      shared_secret_wo_version = 2 # bumped from 1 — triggers the update
    }
  }
}
```

> ⚠️ Changing `shared_secret_wo`'s value alone does **not** trigger an update — Terraform cannot
> detect a write-only value's change on its own. `shared_secret_wo_version` must be incremented
> (here, `1` → `2`) to signal that the secret changed. Coordinate this apply with the peer-side
> device's own secret rotation — a mismatched secret on either side breaks the tunnel until both
> sides agree again.
</details>

<details><summary><strong>14 · Explicit description and region override</strong></summary>

```hcl
module "cloud_vpn" {
  source = "git::https://github.com/microsoftexpert/terraform-google-cloud-vpn.git?ref=v1.0.0"

  gateway_name = "dr-usw1-vpn-gw"
  network      = module.vpc_network.id
  region       = "us-west1"
  description  = "DR-site HA VPN gateway — see runbook RB-114 for failover procedure"
}
```

> ℹ️ `region` is optional — when unset, the provider's own configured region is used. Set it
> explicitly whenever a composition manages gateways across multiple regions from a single
> provider configuration (as here, a DR-site gateway in `us-west1` alongside a primary in
> `us-east1`).
</details>

<details><summary><strong>15 · 🏗️ End-to-end composition</strong></summary>

```hcl
module "project_services" {
  source = "git::https://github.com/microsoftexpert/terraform-google-project-services.git?ref=v1.0.0"

  # Enables compute.googleapis.com (and any other APIs the composition needs)
  # — applied before every other module in this composition.
}

module "vpc_network" {
  source = "git::https://github.com/microsoftexpert/terraform-google-vpc-network.git?ref=v1.0.0"

  network_name = "prod-use1-network"

  subnetworks = {
    "app-subnet-use1" = {
      ip_cidr_range = "10.0.1.0/24"
      region        = "us-east1"
    }
  }

  depends_on = [module.project_services]
}

module "cloud_router" {
  source = "git::https://github.com/microsoftexpert/terraform-google-cloud-router.git?ref=v1.0.0"

  router_name = "prod-use1-router"
  network     = module.vpc_network.self_link
  region      = "us-east1"

  bgp = {
    asn = 64514
  }
}

module "cloud_vpn" {
  source = "git::https://github.com/microsoftexpert/terraform-google-cloud-vpn.git?ref=v1.0.0"

  gateway_name = "prod-use1-vpn-gw"
  network      = module.vpc_network.id
  region       = "us-east1"

  tunnels = {
    "to-onprem-if0" = {
      vpn_gateway_interface           = 0
      peer_external_gateway           = google_compute_external_vpn_gateway.onprem.id
      peer_external_gateway_interface = 0
      router                          = module.cloud_router.id
      peer_ip                         = "203.0.113.1"

      shared_secret_wo         = var.onprem_shared_secret_if0
      shared_secret_wo_version = 1
    }
    "to-onprem-if1" = {
      vpn_gateway_interface           = 1
      peer_external_gateway           = google_compute_external_vpn_gateway.onprem.id
      peer_external_gateway_interface = 1
      router                          = module.cloud_router.id
      peer_ip                         = "203.0.113.2"

      shared_secret_wo         = var.onprem_shared_secret_if1
      shared_secret_wo_version = 1
    }
  }
}
```

> 💡 This wires `terraform-google-project-services` → `terraform-google-vpc-network` → `terraform-google-cloud-router`
> → `terraform-google-cloud-vpn` in dependency order: APIs enabled first, then the network, then a
> BGP-capable Cloud Router in the same region/network, then this module's gateway with both fixed
> interfaces tunneled to the same on-prem peer for full HA VPN redundancy.
>
> ⚠️ `region = "us-east1"` on both `cloud_router` and `cloud_vpn` must match — a tunnel's Cloud
> Router must be in the same region and attached to the same network as the gateway it serves.
>
> 🔒 Both `shared_secret_wo` values must come from the caller's own secret-management tooling
> (Secret Manager, resolved into `var.onprem_shared_secret_if0`/`if1` here) — never hardcoded, and
> never read back by Terraform once applied.
</details>

---

## 📥 Inputs

| Variable | Type | Required | Default | Notes |
|---|---|---|---|---|
| `gateway_name` | `string` | Yes | — | Force-new; RFC1035, 1-63 chars |
| `network` | `string` | Yes | — | `id` or `self_link` from `terraform-google-vpc-network`; force-new |
| `region` | `string` | No | `null` | Force-new in practice; every tunnel inherits this region |
| `description` | `string` | No | `null` | Gateway description |
| `stack_type` | `string` | No | `"IPV4_ONLY"` | `IPV4_ONLY` \| `IPV4_IPV6` \| `IPV6_ONLY` |
| `gateway_ip_version` | `string` | No | `"IPV4"` | `IPV4` \| `IPV6` |
| `labels` | `map(string)` | No | `{}` | Applied to the gateway only; GCP label-format validated |
| `timeouts` | `object({...})` | No | `null` | Gateway's own create/update/delete timeouts |
| `tunnels` | `map(object({...}))` | No | `{}` | See full schema below; write-only shared secret only |

<details><summary><strong>Full variable schemas</strong></summary>

```hcl
variable "gateway_name" {
  type = string
  # RFC1035, 1-63 chars, enforced via validation {}
}

variable "network" {
  type = string
}

variable "region" {
  type    = string
  default = null
}

variable "description" {
  type    = string
  default = null
}

variable "stack_type" {
  type    = string
  default = "IPV4_ONLY" # IPV4_ONLY | IPV4_IPV6 | IPV6_ONLY
}

variable "gateway_ip_version" {
  type    = string
  default = "IPV4" # IPV4 | IPV6
}

variable "labels" {
  type    = map(string)
  default = {}
}

variable "timeouts" {
  type = object({
    create = optional(string)
    update = optional(string)
    delete = optional(string)
  })
  default = null
}

variable "tunnels" {
  type = map(object({
    vpn_gateway_interface           = number # required — 0 or 1
    peer_external_gateway           = optional(string)
    peer_external_gateway_interface = optional(number)
    peer_gcp_gateway                = optional(string)
    router                          = optional(string)
    peer_ip                         = optional(string)
    ike_version                     = optional(number, 2) # 1 or 2
    local_traffic_selector          = optional(list(string), [])
    remote_traffic_selector         = optional(list(string), [])
    description                     = optional(string)

    shared_secret_wo         = optional(string) # write-only — never read back
    shared_secret_wo_version = optional(number)

    cipher_suite = optional(object({
      phase1 = optional(object({
        encryption = optional(list(string), [])
        integrity  = optional(list(string), [])
        prf        = optional(list(string), [])
        dh         = optional(list(string), [])
      }))
      phase2 = optional(object({
        encryption = optional(list(string), [])
        integrity  = optional(list(string), [])
        pfs        = optional(list(string), [])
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
}
```

No `shared_secret` (plaintext) field exists anywhere in this schema — see 🔒 callouts in the
Example Library and Architecture Notes below.
</details>

---

## 🧾 Outputs

| Output | Description | Sensitive / Conditional |
|---|---|---|
| `id` | HA VPN gateway resource id (`projects/{{project}}/regions/{{region}}/vpnGateways/{{name}}`) | — |
| `self_link` | HA VPN gateway self-link (URL form) | — |
| `name` | HA VPN gateway name | — |
| `interface_0_ip_address` | External IP of fixed interface `0` | — |
| `interface_1_ip_address` | External IP of fixed interface `1` | — |
| `tunnel_ids` | Map of tunnel key (name) → tunnel id | Empty map when `var.tunnels = {}` |
| `tunnel_self_links` | Map of tunnel key (name) → tunnel self_link | Empty map when `var.tunnels = {}` |

None of these outputs are secret-bearing; `shared_secret_wo` is write-only and never read back from
the API in the first place, so there is nothing to accidentally emit.

---

## 🧠 Architecture Notes

- **Two fixed interfaces, never a `for_each` collection.** `vpn_interfaces` is never set as an
 argument in `main.tf` — leaving it unset lets the provider report the two
 automatically-provisioned interfaces back as a computed attribute, which `main.tf` reads into
 `local.gateway_interface_ips` (keyed by interface id) for the two interface-IP outputs. This
 avoids indexing assumptions about attribute ordering.
- **Every tunnel's `region` is wired to the gateway's own `region` attribute** in `main.tf`
 (`region = google_compute_ha_vpn_gateway.this.region`), never a separate per-tunnel variable — a
 tunnel can never end up in a different region than its gateway by construction.
- **`region` was added beyond the original authoring brief.** SCOPE.md's own Provider gotchas
 section documents `region` as force-new on this gateway, which presupposes the variable exists;
 it is modeled the same way `terraform-google-cloud-router` models its own `region` variable — a
 resource-level argument, not a provider-level override, per this module suite's authentication-model
 exception.
- **`deletion_policy` (DELETE/ABANDON/PREVENT) exists on both resources but is not modeled.** Left
 at the provider's own default (`"DELETE"`) on both the gateway and every tunnel in v1.0.0; adding
 caller control over it later is a non-breaking additive change (mirroring
 `terraform-google-cloud-sql-instance`'s own treatment of the same field).
- **Write-only secret, known limitation.** Terraform's `sensitive = true` can only be applied to a
 whole `variable` block, not to one nested object attribute inside `map(object({...}))` — so
 `shared_secret_wo` cannot be individually flagged sensitive. This module does not mark the entire
 `tunnels` variable sensitive either, since that would also redact non-secret fields (`router`,
 `peer_ip`, `cipher_suite`,...) from plan output — the identical trade-off
 `terraform-google-cloud-sql-instance` already accepted for `users[*].password_wo`.
- **No `depends_on` between the gateway and its tunnels.** The relationship is entirely implicit via
 `vpn_gateway = google_compute_ha_vpn_gateway.this.id`, per house convention.
- **IAM propagation lag.** A composition that grants `roles/compute.networkAdmin` immediately before
 this module's `apply` may see a transient permission-denied error for up to ~60 seconds after the
 grant (house-wide GCP IAM note).

---

## 🧱 Design Principles

| Concern | Secure default | Opt-out (explicit) |
|---|---|---|
| Shared secret handling | Only `shared_secret_wo`/`shared_secret_wo_version` (write-only) modeled — no plaintext `shared_secret` argument exists in this module at all | N/A — this is an intentional, permanent design decision, not a toggle |
| Interface selection | `vpn_gateway_interface` validated to `0`/`1` at plan time | N/A — the gateway only ever has two interfaces |
| Peer gateway type | Exactly one of `peer_external_gateway`/`peer_gcp_gateway` enforced via `validation {}` | N/A — this is itself the required, explicit choice |
| Routing path (never Classic VPN) | Always `vpn_gateway` + `vpn_gateway_interface` (HA path) — `target_vpn_gateway` is never populated | N/A — Classic VPN is out of scope for this module by design |
| Deletion guard | Not applicable — neither resource exposes a `deletion_protection` boolean in the live schema; `deletion_policy` left at the provider default (`"DELETE"`) | N/A |

---

## 🚀 Runbook

```powershell
cd terraform-google-cloud-vpn
terraform init -backend=false
terraform validate
terraform fmt -check
```

Pin the module source to `?ref=v1.0.0` — never a branch. This library is plan-only from an
authoring session; a human applies from CI with valid Workload Identity Federation or ADC
credentials.

---

## 🧪 Testing

`terraform validate` confirms internal type and reference consistency (e.g. `gateway_name`'s and
`tunnels[*].vpn_gateway_interface`'s `validation {}` blocks, the peer-gateway mutual-exclusivity
check, correct resource/output wiring). `terraform fmt -check` confirms canonical formatting.

**Neither can catch a misconfigured peer-side tunnel.** This is a plan-only library: a
`google_compute_vpn_tunnel` can `plan` and `apply` cleanly — Terraform successfully creates the
resource — while the tunnel never actually establishes at the network layer, because the peer-side
device's IKE version, cipher suite, shared secret, or BGP session configuration does not match what
this module's caller supplied. GCP surfaces this only via the tunnel's own `detailed_status`
attribute (not modeled as an output in v1.0.0) or via `gcloud compute vpn-tunnels describe`, both of
which require a real `apply` against a live project — this authoring session cannot exercise either.
Quota and org-policy constraints (regional Cloud VPN gateway/tunnel limits) likewise fail only at
`apply`, never at `plan`.

---

## 💬 Example Output

```
$ terraform output

id = "projects/casey-prod-networking/regions/us-east1/vpnGateways/prod-use1-vpn-gw"
name = "prod-use1-vpn-gw"
self_link = "https://www.googleapis.com/compute/v1/projects/casey-prod-networking/regions/us-east1/vpnGateways/prod-use1-vpn-gw"
interface_0_ip_address = "34.120.10.20"
interface_1_ip_address = "34.120.10.21"
tunnel_ids = {
 "to-onprem-if0" = "projects/casey-prod-networking/regions/us-east1/vpnTunnels/to-onprem-if0"
 "to-onprem-if1" = "projects/casey-prod-networking/regions/us-east1/vpnTunnels/to-onprem-if1"
}
tunnel_self_links = {
 "to-onprem-if0" = "https://www.googleapis.com/compute/v1/projects/casey-prod-networking/regions/us-east1/vpnTunnels/to-onprem-if0"
 "to-onprem-if1" = "https://www.googleapis.com/compute/v1/projects/casey-prod-networking/regions/us-east1/vpnTunnels/to-onprem-if1"
}
```

---

## 🔍 Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `plan` fails: "must set exactly one of peer_external_gateway or peer_gcp_gateway" | Both or neither field set on a `tunnels` entry | Set exactly one, matching whether the peer is on-prem/third-party or a second GCP HA VPN gateway |
| `plan` fails on `vpn_gateway_interface` validation | Value other than `0` or `1` | An HA VPN gateway only ever has two interfaces — set `0` or `1` |
| Tunnel `apply`s successfully but never passes traffic | Peer-side IKE version, cipher suite, shared secret, or BGP session mismatch — invisible to `plan` | Verify the peer device's configuration matches this module's `tunnels` entry out-of-band; check `detailed_status` via `gcloud compute vpn-tunnels describe` |
| Changed `shared_secret_wo` but the tunnel's secret didn't rotate at `apply` | Forgot to increment `shared_secret_wo_version` | Bump the version integer — Terraform only detects a write-only value's change via its paired version counter |
| BGP session never comes up even though the tunnel resource shows created | Cloud Router not in the same region/network as this module's gateway | Confirm `terraform-google-cloud-router`'s `region`/`network` match this module's `region`/`network` exactly |
| `apply` fails with a regional Cloud VPN quota error | Gateway or tunnel count quota exhausted in the target project/region | Request a quota increase, or consolidate tunnels onto fewer gateways — not detectable at `plan` time |
| `apply` briefly fails with permission-denied right after granting `roles/compute.networkAdmin` | IAM propagation lag (up to ~60 seconds) | Retry the `apply` after a short wait |
| Destroying/recreating the gateway also destroys every tunnel | `gateway_name`, `network`, or `region` changed — all three are force-new | Avoid changing these in place; plan a maintenance window if a rename/move is required |

---

## 🔗 Related Docs

- [`google_compute_ha_vpn_gateway` provider resource reference](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/compute_ha_vpn_gateway)
- [`google_compute_vpn_tunnel` provider resource reference](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/compute_vpn_tunnel)
- `terraform-google-vpc-network` (upstream — supplies `var.network`)
- `terraform-google-cloud-router` (upstream, optional — supplies `var.tunnels[*].router` for BGP tunnels)
- `terraform-google-cloud-sql-instance` (precedent for the write-only secret pattern used here)
- `terraform-google-project-services` (must enable `compute.googleapis.com` before this module applies)
- This module's [`SCOPE.md`](./SCOPE.md)
