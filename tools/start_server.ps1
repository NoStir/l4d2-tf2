# Start the L4D2 dedicated server so friends can join over the internet.
#
#   .\tools\start_server.ps1                       # survival on c5m2_park
#   .\tools\start_server.ps1 -Map c11m4_terminal
#
# Why -ip: without it srcds picks the first network adapter, which on this PC is
# Hyper-V's "vEthernet (Default Switch)" (172.18.x.x). Traffic your router forwards
# arrives on the real LAN adapter, so the server never sees it. This picks the adapter
# that has the internet route, so it still works if DHCP hands this PC a new address.
param(
    [string]$Map = "c5m2_park",
    [string]$Mode = "survival",
    [int]$Port = 27015
)

$srcds = "C:\Program Files (x86)\Steam\steamapps\common\Left 4 Dead 2 Dedicated Server\srcds.exe"
$route = Get-NetRoute -DestinationPrefix 0.0.0.0/0 | Sort-Object RouteMetric | Select-Object -First 1
$ip = (Get-NetIPAddress -AddressFamily IPv4 -InterfaceIndex $route.InterfaceIndex | Select-Object -First 1).IPAddress
if (-not $ip) { throw "Couldn't find this PC's LAN address." }

Write-Host "Server address on your network: ${ip}:$Port  (forward UDP+TCP $Port to $ip on the router)" -ForegroundColor Cyan
Write-Host "Join from THIS PC with:  connect ${ip}:$Port" -ForegroundColor Cyan
Write-Host "  (not 127.0.0.1: the server only listens on $ip, and your own L4D2 holds 127.0.0.1:$Port;" -ForegroundColor DarkGray
Write-Host "   not your public IP either: most routers can't loop back to it from inside)" -ForegroundColor DarkGray
Write-Host "Friends join with:       connect <your public IP>:$Port" -ForegroundColor Cyan
& $srcds -console -game left4dead2 -ip $ip -port $Port +sv_lan 0 +sv_allow_lobby_connect_only 0 +mp_gamemode $Mode +map $Map
