# ===========================================================================
#  getlocation.ps1  -  one position fix from the free Windows Location service
#  Uses Windows.Devices.Geolocation.Geolocator (Wi-Fi/GPS). No API key.
#  Runs as the 'SystemLocationFix' task in YOUR session, because Windows ties
#  location permission to a signed-in user. It holds no secrets and sends
#  nothing: it only writes a small JSON file that track.ps1 (SYSTEM) reads.
#    -OutFile <path>   write the fix there (otherwise it goes to stdout)
#  Exit codes: 0 = fix obtained, 1 = failed, denied or timed out.
#  Must run in Windows PowerShell 5.1 (PowerShell 7 has no WinRT projection).
# ===========================================================================
param([string]$OutFile = '', [int]$TimeoutSec = 20)

$ErrorActionPreference = 'Stop'
try {
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    [void][Windows.Devices.Geolocation.Geolocator, Windows.Devices.Geolocation, ContentType = WindowsRuntime]

    $asTask = @([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
        $_.Name -eq 'AsTask' -and $_.IsGenericMethod -and $_.GetParameters().Count -eq 1 -and
        $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
    function Await($op, [type]$type, [int]$sec) {
        $t = $asTask.MakeGenericMethod($type).Invoke($null, @($op))
        if (-not $t.Wait($sec * 1000)) { throw 'timed out' }
        $t.Result
    }

    $access = Await ([Windows.Devices.Geolocation.Geolocator]::RequestAccessAsync()) `
                    ([Windows.Devices.Geolocation.GeolocationAccessStatus]) 10
    if ("$access" -ne 'Allowed') { throw "location access: $access" }

    $geo = New-Object Windows.Devices.Geolocation.Geolocator
    $geo.DesiredAccuracy = 'High'
    $pos = Await ($geo.GetGeopositionAsync([timespan]::FromSeconds(60), [timespan]::FromSeconds($TimeoutSec))) `
                 ([Windows.Devices.Geolocation.Geoposition]) ($TimeoutSec + 5)
    $c = $pos.Coordinate

    $json = [ordered]@{
        lat      = $c.Point.Position.Latitude
        lon      = $c.Point.Position.Longitude
        accuracy = [math]::Round($c.Accuracy)
        source   = "$($c.PositionSource)"
        time     = $c.Timestamp.ToUnixTimeSeconds()
    } | ConvertTo-Json -Compress

    if ($OutFile) {
        # Write then rename, so the tracker never reads a half-written file.
        $tmp = "$OutFile.tmp"
        Set-Content -LiteralPath $tmp -Value $json -Encoding ASCII
        Move-Item -LiteralPath $tmp -Destination $OutFile -Force
    } else { $json }
    exit 0
} catch {
    [Console]::Error.WriteLine("getlocation: $($_.Exception.Message)")
    exit 1
}
