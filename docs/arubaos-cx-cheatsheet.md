# ArubaOS-CX quick reference (6100/6200/6300)

| Task | Command |
|---|---|
| Find a MAC | `show mac-address-table address aaaa.bbbb.cccc` (dotted format) |
| Port status | `show interface brief`, `show interface 1/1/12` |
| VLAN membership | `show vlan`, `show vlan port 1/1/12` |
| Access port | `interface 1/1/12` → `vlan access 20` |
| Trunk | `vlan trunk native 1`, `vlan trunk allowed 1,10,20` (**replaces** the list) |
| Add to an existing trunk list | Re-enter the complete list; check it first with `show vlan port` |
| PoE | `show power-over-ethernet brief` |
| LLDP neighbours | `show lldp neighbor-info` |
| Save | `write memory` (not automatic) |
| Show running config of one port | `show running-config interface 1/1/12` |

**6100 gotchas:** Layer 2 only. `routing` / `no routing` and SVIs for routing don't exist (those are 6300/6400 features), so keep L3 on the firewall.
