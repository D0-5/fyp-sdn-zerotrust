# SDN & Zero Trust Network Lab

Final Year Project/ BSc (Hons) Computer Networks & Systems Management, TUS Midwest

A fully implemented Software-Defined Networking (SDN) and Zero Trust lab hosted on Proxmox. The lab uses Faucet as the OpenFlow controller, Open vSwitch as the dataplane, OPNsense as the trunk router/firewall, LLDAP and Keycloak for identity and authentication, and Grafana/Prometheus/CrowdSec for monitoring and threat detection. A Kali Linux VM is included for adversarial testing.

---

## Architecture Overview

```
                        ┌─────────────────────────────────────────────┐
                        │              Proxmox Host                   │
                        │                                             │
                        │  ┌──────────┐    ┌─────────────────────┐    │
                        │  │ OPNsense │    │   Faucet Controller │    │
                        │  │  (trunk) │    │  + Gauge (metrics)  │    │
                        │  └────┬─────┘    └───────────┬─────────┘    │
                        │       │ tagged trunk         │ OpenFlow     │
                        │  ┌────▼──────────────────────▼──────────┐   │
                        │  │           OVS Bridge (ovsbr0)        │   │
                        │  └───┬──────┬──────┬──────┬──────┬──────┘   │
                        │      │      │      │      │      │          │
                        │   VLAN10 VLAN20 VLAN30 VLAN40 VLAN99        │
                        │   Admin  Empl.  Client  Unkn.  Mgmt         │
                        │                                             │
                        │  ┌──────────┐  ┌──────────┐  ┌─────────┐    │
                        │  │   Kali   │  │ LLDAP +  │  │  Test   │    │
                        │  │ Attacker │  │ Keycloak │  │ Machine │    │
                        │  └──────────┘  │ Grafana  │  └─────────┘    │
                        │                │Prometheus│                 │
                        │                └──────────┘                 │
                        └─────────────────────────────────────────────┘
```

---

## VLAN Design

| VLAN | ID  | Name       | Access Policy                                      |
|------|-----|------------|----------------------------------------------------|
| 10   | Admin     | Administrative | Captive portal auth → full network access  |
| 20   | Employees | Employee       | Captive portal auth → internet only (no RFC1918) |
| 30   | Clients   | Client         | Captive portal auth → internet only (no RFC1918) |
| 40   | Unknown   | Unknown        | Captive portal auth → internet only (no RFC1918) |
| 99   | Management| Management     | Full unrestricted access                   |

---

## Virtual Machines

| VM ID | Name                | Role                          | vCPU | RAM   | Disk |
|-------|---------------------|-------------------------------|------|-------|------|
| 4000  | OPNsense            | Trunk router / firewall       | 5    | 12GB  | 16GB |
| 4001  | sdn-test-machine    | Network test endpoint         | 3    | 4GB   | 16GB |
| 4002  | sdn-lldap-keycloak  | Auth + monitoring stack       | 3    | 8GB   | 32GB |
| 4003  | sdn-employee-client | Simulated employee client     | 3    | 4GB   | 16GB |
| 4004  | kali-attacker       | Adversarial testing (Kali)    | 4    | 8GB   | 32GB |
| 4005  | sdn-employee        | Simulated employee endpoint   | 3    | 4GB   | 16GB |

All VMs are tagged `fyp` in Proxmox and connect to `ovsbr0` (the OVS bridge managed by Faucet). OPNsense has an additional NIC on `vmbr0` for WAN.

---

## Stack

### SDN - Faucet + Open vSwitch

Faucet controls `ovsbr0` via OpenFlow (ports 6653/6654). The dataplane is Open vSwitch 3.5.0. VLAN policy is defined in `faucet/faucet.yaml`. Gauge collects per-port stats every 10 seconds and exposes them to Prometheus on port 9303.

### Firewall - OPNsense

OPNsense acts as the inter-VLAN router via a tagged trunk on port 1 of `ovsbr0`. Firewall rules are provisioned via the OPNsense REST API using `OPNsense/fw_setup.sh`. The rule logic enforces:

- DNS and DHCP allowed on all VLANs
- Captive portal redirect (ports 8000/9000) before authentication
- Post-auth internet access only for Employees/Clients/Unknown (RFC1918 blocked)
- Post-auth full access for Admin VLAN
- Management VLAN unrestricted

### Identity - LLDAP + Keycloak

LLDAP provides a lightweight LDAP directory (`dc=sdn,dc=local`) as the user store. Keycloak sits in front of it, handling OAuth2/OIDC flows. Grafana authenticates via Keycloak using the `sdn` realm — users in the `network-admins` group receive Admin role, all others get Viewer.

### Monitoring - Prometheus + Grafana + CrowdSec

Prometheus scrapes:
- Faucet controller metrics (`:9302`)
- Gauge port stats (`:9303`)
- OPNsense node exporter (`:9100`)
- OPNsense API exporter (`:8080`)
- CrowdSec metrics (`:6060`)

Grafana dashboards included:
- **SDN Network Overview** - OVS port stats, flow activity
- **OPNsense Exporter** - firewall interface metrics
- **OPNsense System** - full system dashboard
- **CrowdSec Metrics** - per-bouncer and per-scenario stats
- **CrowdSec Overview** - top attackers, decision timeline

---

## Repository Structure

```
├── docker-compose.yml          # LLDAP, Keycloak, Grafana, Prometheus, OPNsense exporter
├── faucet/
│   ├── faucet.yaml             # VLAN and port config for OVS
│   └── gauge.yaml              # Prometheus metrics collection
├── grafana-data/
│   └── Dashboards/             # Exported Grafana dashboard JSON files
├── keycloak/
│   └── realm-export.json       # Keycloak realm export (sdn realm)
├── OPNsense/
│   ├── config-OPNsense.internal-*.xml  # Full OPNsense config backup
│   └── fw_setup.sh             # Firewall rule provisioning script
├── ovs/
│   ├── vsctl-show.txt          # OVS bridge state
│   └── flows.txt               # OpenFlow flow table dump
├── prometheus-data/
│   └── prometheus.yml          # Scrape targets config
└── proxmox/
    └── vms/qemu-server/        # Proxmox VM config files (4000–4005)
```

---

## Deployment Notes

### Prerequisites

- Proxmox VE host with OVS installed (`apt install openvswitch-switch`)
- Faucet installed on the host (`pip install faucet`)
- Docker + Docker Compose on VM 4002

### Sensitive values

The `docker-compose.yml` references the following environment variables - set these in a `.env` file (not committed):

```env
PASS=<lldap and keycloak admin password>
OAUTH_SECRET=<grafana OAuth client secret from Keycloak>
apikey-opnsense=<OPNsense API key>
apisecret-opnsense=<OPNsense API secret>
```

The `fw_setup.sh` script also requires `KEY` and `SECRET` replaced with a valid OPNsense API key/secret pair before running.

### Starting the auth/monitoring stack

```bash
cd ~/auth
docker compose up -d
```

### Applying OPNsense firewall rules

```bash
# Edit fw_setup.sh and set KEY and SECRET first
chmod +x OPNsense/fw_setup.sh
./OPNsense/fw_setup.sh
```

### Importing Grafana dashboards

In Grafana: Dashboards → Import → Upload JSON file → select each file from `grafana-data/Dashboards/`.

---

## Key Learning Outcomes

- Designed and implemented a multi-VLAN SDN lab using OpenFlow and OVS
- Deployed Zero Trust access control via captive portal and identity-aware firewall rules
- Integrated LLDAP + Keycloak for centralised OIDC-based authentication
- Automated firewall provisioning via OPNsense REST API
- Built a full observability stack (Prometheus + Grafana + CrowdSec) with custom dashboards
- Conducted adversarial testing using Kali Linux to validate security policy enforcement

---

## Author

Dylan O'Shea - [github.com/D0-5](https://github.com/D0-5)
