# Case study: getting a PC online with a stale static IP, without touching the PC

> **Use this when:** a remote user's PC has a leftover static IP from old equipment, the user has no admin rights, and you need it online (or reachable) right now.
> **Platforms:** FortiGate, ArubaOS-CX 6100 (L2)  ·  **Effort:** 30–60 min  ·  **Risk:** Low (isolated, temporary)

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
1. Have someone read out `ipconfig /all`: **IP, mask, gateway, DNS, MAC**.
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
