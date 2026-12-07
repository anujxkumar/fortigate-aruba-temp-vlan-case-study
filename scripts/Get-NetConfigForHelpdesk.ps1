<#
.SYNOPSIS
  Prints this PC's network settings in a block the user can copy into a ticket or chat.
  No admin rights needed.
#>
$cfg = Get-NetIPConfiguration | Where-Object { $_.NetAdapter.Status -eq 'Up' -and $_.IPv4Address }
foreach ($c in $cfg) {
    $dhcp = (Get-NetIPInterface -InterfaceIndex $c.InterfaceIndex -AddressFamily IPv4).Dhcp
    "----- copy from here -----"
    "Computer : $env:COMPUTERNAME"
    "Adapter  : $($c.InterfaceAlias)"
    "MAC      : $($c.NetAdapter.MacAddress)"
    "DHCP     : $dhcp"
    "IP       : $($c.IPv4Address.IPAddress)/$($c.IPv4Address.PrefixLength)"
    "Gateway  : $($c.IPv4DefaultGateway.NextHop)"
    "DNS      : $(($c.DNSServer | Where-Object AddressFamily -eq 2).ServerAddresses -join ', ')"
    "----- to here -----"
}
