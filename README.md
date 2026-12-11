# Case study: getting a PC online with a stale static IP, without touching the PC

> **Use this when:** a remote user's PC has a leftover static IP from old equipment, the user has no admin rights, and you need it online (or reachable) right now.
> **Platforms:** FortiGate, ArubaOS-CX 6100 (L2)  ·  **Effort:** 30–60 min  ·  **Risk:** Low (isolated, temporary)

> [!NOTE]
> **In plain words:** A remote user's PC was stuck with an old, fixed network address, so it couldn't get online, and the user had no admin rights to change it. Instead of sending someone to the desk, the fix was to bring the network to the PC: a temporary network that matched its old settings, there just long enough to reach the PC and fix it properly.
>
> **Who it helps:** Support engineers who like a clever, low-risk fix.  
> **What you end up with:** The PC back online and corrected, and the temporary network removed.  
> **Real-world size:** 30–60 minutes.

**At a glance**

```mermaid
flowchart LR
  PC["User PC<br/>leftover static IP"] --> SW["Aruba switch port"]
  SW -- "temporary VLAN<br/>matching old subnet" --> FG["FortiGate<br/>temp interface"]
  FG --> NET["Internet + remote<br/>support session"]
  NET --> FIX["Set PC to DHCP"]
  FIX --> BACK["Port back to<br/>normal VLAN"]
```

## Contents
- [Repository contents](#repository-contents)
- [1. Overview & scope](#1-overview--scope)
- [2. Review / discovery](#2-review--discovery)
- [3. Planning](#3-planning)
- [4. Deployment / configuration](#4-deployment--configuration)
- [5. Validation & testing](#5-validation--testing)
- [6. Rollback / teardown (do this the same day)](#6-rollback--teardown-do-this-the-same-day)
- [7. Findings & exceptions](#7-findings--exceptions)
- [8. Lessons learned](#8-lessons-learned)
- [References](#references)

## Repository contents
| Path | What it is |
|---|---|
| [`configs/fortigate-temp-vlan.conf`](configs/fortigate-temp-vlan.conf) | FortiGate: temp VLAN interface, DNS relay, internet-only and optional RDP policies |
| [`configs/aruba-cx-temp-vlan.txt`](configs/aruba-cx-temp-vlan.txt) | ArubaOS-CX: VLAN, access port, trunk (with the full allowed list), save |
| [`configs/teardown.txt`](configs/teardown.txt) | Reverse order removal for both devices |
| [`scripts/Get-NetConfigForHelpdesk.ps1`](scripts/Get-NetConfigForHelpdesk.ps1) | Runs without admin rights; prints IP/mask/gateway/DNS/MAC in a copy-paste block for the engineer |
| [`docs/arubaos-cx-cheatsheet.md`](docs/arubaos-cx-cheatsheet.md) | The ArubaOS-CX commands used here (and the 6100 L2-only gotchas) |

---

## 1. Overview & scope
**Bring the network to the PC.** Create a temporary VLAN whose gateway matches the PC's old static gateway, put the PC's switch port in that VLAN, and give it internet (and optionally RDP from your VPN). Then fix the PC properly and tear everything down.

---

## 2. Review / discovery
1. Have the user run [`Get-NetConfigForHelpdesk.ps1`](scripts/Get-NetConfigForHelpdesk.ps1) (no admin rights needed). It prints IP, mask, gateway, DNS and MAC in one block they can paste into the ticket or chat:
```powershell
powershell -ExecutionPolicy Bypass -File .\Get-NetConfigForHelpdesk.ps1
```
Or have them read out `ipconfig /all`.
2. Find the switch port without walking the floor:
   ```
   show mac-address-table address <xxxx.xxxx.xxxx>     # ArubaOS-CX, dotted MAC format
   ```
3. Confirm the old device (here, a consumer router) is **gone**. If it were still inline doing NAT, a VLAN wouldn't help.

---

## 3. Planning
| Item | Value (example) |
|---|---|
| PC static IP / gateway / DNS | 192.168.1.178 / 192.168.1.1 / 192.168.1.1 |
| Temp VLAN ID | 100 |
| FortiGate VLAN interface | 192.168.1.1/24 on `internal` (matches the PC's gateway) |
| Access | Internet only (NAT), isolated from the LAN |
| Optional | RDP from SSL VPN users to fix the PC remotely |

---

## 4. Deployment / configuration

### FortiGate
Full file: [`configs/fortigate-temp-vlan.conf`](configs/fortigate-temp-vlan.conf). Paste it in the CLI after replacing the VLAN ID, gateway IP and interface names.
```
config system interface
    edit "TEMP_VLAN100"
        set vdom "root"
        set interface "internal"
        set vlanid 100
        set ip 192.168.1.1 255.255.255.0
        set allowaccess ping
    next
end

config firewall address
    edit "TEMP_NET"
        set subnet 192.168.1.0 255.255.255.0
    next
end

config system dns-server                    # PC's DNS points at the old gateway IP
    edit "TEMP_VLAN100"
        set mode recursive
    next
end

config firewall policy
    edit 0
        set name "TEMP-to-Internet"
        set srcintf "TEMP_VLAN100"
        set dstintf "wan1"
        set srcaddr "TEMP_NET"
        set dstaddr "all"
        set action accept
        set schedule "always"
        set service "ALL"
        set nat enable
    next
    edit 0                                  # optional: fix the PC over RDP
        set name "SSLVPN-to-TEMP-RDP"
        set srcintf "ssl.root"
        set dstintf "TEMP_VLAN100"
        set srcaddr "SSLVPN_POOL"
        set dstaddr "TEMP_NET"
        set groups "GRP-SSLVPN-Users"
        set action accept
        set schedule "always"
        set service "RDP"
        set nat disable
    next
end
```

### ArubaOS-CX 6100 (L2 only)
Full file: [`configs/aruba-cx-temp-vlan.txt`](configs/aruba-cx-temp-vlan.txt). Check the current allowed list first with `show running-config interface 1/1/<uplink>`; more commands and the 6100 L2-only gotchas are in [`docs/arubaos-cx-cheatsheet.md`](docs/arubaos-cx-cheatsheet.md).
```
configure terminal
vlan 100
  name TEMP-LEGACY
exit
interface 1/1/<port>
  vlan access 100
exit
interface 1/1/<uplink-to-fortigate>
  vlan trunk allowed <existing>,100      # 'allowed' REPLACES the list: include existing VLANs
exit
write memory
```

---

## 5. Validation & testing
| Check | Command |
|---|---|
| PC ARPs the gateway | `diagnose ip arp list` on the FortiGate (192.168.1.178 shows up) |
| Traffic flows | `diagnose debug flow filter addr 192.168.1.178` + trace |
| DNS resolves | PC can browse; `diagnose test application dnsproxy 3` |
| Isolation | No policy exists from TEMP to the LAN; confirm with a ping to a LAN host (fails) |

---

## 6. Rollback / teardown (do this the same day)
The exact commands for both devices, in reverse order, are in [`configs/teardown.txt`](configs/teardown.txt).

1. Fix the PC: DHCP, or a proper static in the real LAN.
2. Move the switch port back to the production VLAN; remove VLAN 100 from the trunk; `write memory`.
3. Delete the FortiGate policies, DNS server entry, VLAN interface and address object, in that order (dependencies first).

---

## 7. Findings & exceptions
| # | Symptom | Root cause | Fix |
|---|---|---|---|
| F1 | `routing` / `no routing` commands rejected on the switch | Aruba **6100 is L2-only**; those subcommands exist on the 6300/6400 | Keep L3 on the FortiGate; L2 port config only on the switch |
| F2 | The PC's DNS still pointed at the old gateway IP | Nothing would answer DNS there, so pages would fail to load | DNS server (recursive) on the temp VLAN interface |
| F3 | Gotcha: `vlan trunk allowed 100` on the uplink | `allowed` replaces the list rather than appending, which would drop the other VLANs | Always specify the full list |
| F4 | Gotcha: switch changes aren't saved automatically | ArubaOS-CX needs `write memory`; FortiGate commits instantly | `write memory` is in the procedure |

**Exception:** a deliberately non-standard subnet (overlapping a common consumer default) was used **temporarily** to avoid touching the endpoint. It is acceptable only because it was isolated and torn down afterwards.

---

## 8. Lessons learned
1. When you can't change the endpoint, **match the network to the endpoint**.
2. MAC-table lookups beat walking the floor.
3. Build every temporary fix with its teardown steps written down first.

---

## Symptoms and error messages this guide helps with

If you searched for one of these, you're in the right place:

- **PC doesn't get an IP address on a new VLAN (FortiGate + Aruba switch)**: VLAN tagging on the switch port and DHCP on the FortiGate interface.
- **Tagged vs untagged ports on Aruba switches**: Port configuration for a temporary VLAN.
- **Create a temporary isolated VLAN for one device on FortiGate**: Step-by-step case study.

## References
**Fortinet**
- [Interface settings (VLAN interfaces)](https://docs.fortinet.com/document/fortigate/7.0.0/administration-guide/574723)
- [FortiGate DNS server](https://docs.fortinet.com/document/fortigate/7.4.6/administration-guide/960561)
- [Basic DNS server configuration example (recursive mode)](https://docs.fortinet.com/document/fortigate/7.2.8/administration-guide/612974)

**HPE Aruba Networking (AOS-CX)**
- [AOS-CX CLI Bank, 6000/6100 switch series](https://arubanetworking.hpe.com/techdocs/AOS-CX/AOSCX-CLI-Bank/cli_6000-6100/Content/home.htm)
- [AOS-CX 10.07 Layer 2 Bridging Guide for 6100 and 6200](https://arubanetworking.hpe.com/techdocs/AOS-CX/10.07/HTML/5200-7865/Content/home.htm)
- [vlan trunk native / allowed (CLI reference)](https://arubanetworking.hpe.com/techdocs/AOS-CX/AOSCX-CLI-Bank/cli_6300-6400/Content/Chp_VLANs/VLAN_cmds/vla-tru-nat.htm)
