param([string]$ReceiverRoot=(Join-Path $PSScriptRoot '../../intelligence-parking-lot'))
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$ReceiverRoot=(Resolve-Path $ReceiverRoot).Path
$runtime=Join-Path $root '.runtime'
New-Item -ItemType Directory -Force $runtime | Out-Null
$sensorPython=Join-Path $root '.venv/Scripts/python.exe'
$cameraPython=Join-Path $ReceiverRoot '.venv/Scripts/python.exe'
foreach($python in @($sensorPython,$cameraPython)) {
    & $python -c 'import sys; assert sys.version_info[:2] == (3,12)'
    if($LASTEXITCODE){throw "Python execution failed: $python. Run from an authorized owner PowerShell; do not recreate the venv."}
}
& $cameraPython -c 'import fastapi,httpx,uvicorn,PIL,dotenv'
if($LASTEXITCODE){throw 'Receiver environment imports failed'}
$values=@{}
Get-Content (Join-Path $root '.env') | ForEach-Object {if($_ -match '^([^#=]+)=(.*)$'){$values[$Matches[1]]=$Matches[2].Trim().Trim('"',"'")}}
$header=Get-Content (Join-Path $root 'firmware/esp32_gate_sim/secrets.h') -Raw
$expected=$env:DEMO_WIFI_SSID
if(-not $expected -and $header -match 'WIFI_SSID\[\]\s*=\s*"([^"\\]*)"'){$expected=$Matches[1]}
if(-not $expected){throw 'Set DEMO_WIFI_SSID to the intended hotspot (saved locally for subsequent launches).'}
$profilePath=Join-Path $runtime 'demo-network.json'
if(Test-Path $profilePath){$saved=Get-Content $profilePath -Raw | ConvertFrom-Json; if(-not $env:DEMO_WIFI_SSID){$expected=$saved.ssid}}
$wifi=@(Get-NetAdapter -Physical | Where-Object {$_.Status -eq 'Up' -and $_.NdisPhysicalMedium -eq 9})
if($wifi.Count -ne 1){throw 'Exactly one active physical Wi-Fi interface is required'}
$wlan=netsh wlan show interfaces
$ssid=@($wlan | ForEach-Object {if($_ -match '^\s*SSID\s*:\s*(.+)$'){$Matches[1].Trim()}})
if($ssid.Count -ne 1 -or $ssid[0] -cne $expected){throw "Wrong network: connect to intended hotspot '$expected'"}
$ip=@(Get-NetIPAddress -InterfaceIndex $wifi[0].ifIndex -AddressFamily IPv4 | Where-Object {$_.AddressState -eq 'Preferred' -and $_.IPAddress -notlike '169.254.*'})
if($ip.Count -ne 1){throw 'Intended Wi-Fi must have one preferred IPv4 address'}
$address=$ip[0].IPAddress; $prefix=$ip[0].PrefixLength
& $cameraPython (Join-Path $PSScriptRoot 'demo_network.py') network --address $address --prefix $prefix --expected-ssid $expected --actual-ssid $ssid[0]
if($LASTEXITCODE){throw 'Network validation failed'}
@{ssid=$expected;address=$address;prefix=$prefix} | ConvertTo-Json | Set-Content $profilePath
$env:NO_PROXY='127.0.0.1,localhost'
$env:DEMO_MQTT_HOST=$address
$env:PARKING_V1_PHYSICAL_INFERRED='yes'
$env:PARKING_API_URL='http://127.0.0.1:8001'
$env:PARKING_SIMULATOR_COMMIT='no'
$env:GATE_TEST_CLOUD='no'
Write-Host "PASS Python; hotspot $expected $address/$prefix"
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
$principal=New-Object Security.Principal.WindowsPrincipal($identity)
if(-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
    throw 'Run start-demo.ps1 in an Administrator PowerShell: scoped MQTT/discovery firewall rules require elevation.'
}
# Refuse to coexist with known command publishers, including a separately started worker.
$publishers=Get-CimInstance Win32_Process | Where-Object {$_.Name -match '^python(w)?\.exe$' -and $_.CommandLine -match 'run_passage_worker|run-passage-worker|run-parking-http|parking.*mock'}
if($publishers){throw 'A command-producing worker/bridge may be running. Stop it explicitly before demo startup.'}
# Only restart exact processes previously owned by this launcher. Never stop an unknown listener.
$ledgerPath=Join-Path $runtime 'demo-processes.json'
$ledger=@{}
if(Test-Path $ledgerPath){
    $old=Get-Content $ledgerPath -Raw | ConvertFrom-Json
    foreach($entry in $old.PSObject.Properties){
        $p=Get-Process -Id $entry.Value.id -ErrorAction SilentlyContinue
        if($p -and $p.Path -eq $entry.Value.path -and $p.StartTime.ToUniversalTime().ToString('o') -eq $entry.Value.started){
            if($entry.Name -eq 'sensor'){
                $stop=Join-Path $runtime 'gate-demo.stop'
                if(Test-Path $stop){throw 'Existing gate-demo.stop: inspect the safety stop before relaunch'}
                'Demo launcher requested graceful network reconfiguration' | Set-Content $stop
                for($n=0;$n -lt 30 -and -not $p.HasExited;$n++){Start-Sleep -Milliseconds 500;$p.Refresh()}
                if(-not $p.HasExited){throw 'Sender did not stop; preserving stop file and refusing restart'}
                Remove-Item -LiteralPath $stop
            }else{
                # A Windows venv launcher owns a child interpreter; stop the verified tree.
                & taskkill.exe /PID $p.Id /T /F | Out-Null
                if($LASTEXITCODE){throw "Could not stop owned $($entry.Name) process tree"}
            }
        }
    }
    $old.PSObject.Properties | ForEach-Object {$ledger[$_.Name]=$_.Value}
}
function Start-DemoProcess($name,$exe,$arguments,$directory,$port=0){
    if($ledger.ContainsKey($name)){
        $entry=$ledger[$name];$p=Get-Process -Id $entry.id -ErrorAction SilentlyContinue
        if($p -and $p.Path -eq $entry.path -and $p.StartTime.ToUniversalTime().ToString('o') -eq $entry.started){return}
    }
    if($port -and (Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue)){throw "Port $port occupied by an unowned service"}
    $p=Start-Process $exe -ArgumentList $arguments -WorkingDirectory $directory -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $runtime "demo-$name.stdout.log") -RedirectStandardError (Join-Path $runtime "demo-$name.stderr.log")
    $ledger[$name]=@{id=$p.Id;path=[IO.Path]::GetFullPath($exe);started=$p.StartTime.ToUniversalTime().ToString('o')}
    $ledger | ConvertTo-Json -Depth 5 | Set-Content $ledgerPath
}
function Wait-Demo($url){
    $user=if($values.DASHBOARD_USERNAME){$values.DASHBOARD_USERNAME}else{$values.GRAFANA_USERNAME}
    $password=if($values.DASHBOARD_PASSWORD){$values.DASHBOARD_PASSWORD}else{$values.GRAFANA_PASSWORD}
    $auth='Basic '+[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($user+':'+$password))
    for($attempt=0;$attempt -lt 30;$attempt++){
        try{return Invoke-RestMethod $url -Headers @{Authorization=$auth} -TimeoutSec 2}catch{Start-Sleep -Milliseconds 500}
    }
    throw "Service not ready: $url; inspect .runtime/demo-*.stderr.log"
}
# Firewall changes require Administrator; exact executable, interface, address and subnet scope.
$exe=Join-Path $root '.tools/native/mosquitto/mosquitto.exe'
$basePython=(& $cameraPython -c 'import sys; print(sys._base_executable)').Trim()
foreach($rule in @(@{name='Parking demo MQTT';port=1883;protocol='TCP';program=$exe},@{name='Parking demo discovery';port=1884;protocol='UDP';program=$basePython})){
    $existing=Get-NetFirewallRule -DisplayName $rule.name -ErrorAction SilentlyContinue
    if($existing){
        $program=($existing | Get-NetFirewallApplicationFilter).Program
        if($program -ne $rule.program){throw 'Refusing firewall rule owned by another executable'}
        $existing | Remove-NetFirewallRule
    }
    New-NetFirewallRule -DisplayName $rule.name -Direction Inbound -Action Allow -Protocol $rule.protocol -LocalPort $rule.port -LocalAddress $address -RemoteAddress LocalSubnet -InterfaceAlias $wifi[0].Name -Program $rule.program -Profile Any -ErrorAction Stop | Out-Null
}
# Existing native launcher retains auth, ACL, storage and process ownership checks.
& (Join-Path $PSScriptRoot 'start-native.ps1') -SkipBackend -BindAddress $address
if($LASTEXITCODE){throw 'Native services failed'}
$cameraFile=Join-Path $runtime 'demo-cameras.json'
& $cameraPython (Join-Path $PSScriptRoot 'demo_network.py') cameras --address $address --prefix $prefix --output $cameraFile
if($LASTEXITCODE){throw 'Camera discovery failed; no sensor backend or worker started'}
$cameras=Get-Content $cameraFile -Raw | ConvertFrom-Json
$env:ESP32_ENTRANCE_CAPTURE_URL=$cameras.entrance.url
$env:ESP32_EXIT_CAPTURE_URL=$cameras.exit.url
$env:ESP32_CAPTURE_URL=$cameras.entrance.url
$testRoot=Join-Path $runtime 'demo-physical-inferred'
New-Item -ItemType Directory -Force $testRoot | Out-Null
$keyPath=Join-Path $testRoot 'key.txt'
if(-not (Test-Path $keyPath)){[guid]::NewGuid().ToString('N') | Set-Content $keyPath -NoNewline}
$env:PARKING_PASSAGE_KEY=(Get-Content $keyPath -Raw).Trim()
$env:PARKING_PASSAGE_MODE='true';$env:PARKING_PASSAGE_GATE_MODE='physical_inferred_test'
$env:PARKING_BACKEND='local'
$env:PARKING_DATABASE_PATH=Join-Path $testRoot 'parking.sqlite3'
$env:PARKING_STORAGE_PATH=Join-Path $testRoot 'photos'
Start-DemoProcess 'discovery' $cameraPython @((Join-Path $PSScriptRoot 'demo_network.py'),'serve','--address',$address,'--prefix',"$prefix") $root
Start-Sleep -Milliseconds 300
$discovery=Get-Process -Id $ledger['discovery'].id -ErrorAction SilentlyContinue
if(-not $discovery){throw 'Broker discovery responder failed to start; inspect its stderr log'}
Start-DemoProcess 'sensor' $sensorPython @((Join-Path $PSScriptRoot 'run-gate-demo.py')) $root 5001
Wait-Demo 'http://127.0.0.1:5001/health' | Out-Null
Start-DemoProcess 'receiver' $cameraPython @('-m','uvicorn','app.main:app','--host','127.0.0.1','--port','8001') $ReceiverRoot 8001
$status=Wait-Demo 'http://127.0.0.1:8001/parking/status'
if($status.storage -ne 'local' -or $status.gate_mode -ne 'physical_inferred_test' -or $status.workflow -ne 'passage'){throw 'Receiver isolation/mode mismatch'}
& $cameraPython (Join-Path $ReceiverRoot 'scripts/run_passage_worker.py') --sensor-repo $root --gate-mode physical_inferred_test --check
if($LASTEXITCODE){throw 'Worker check failed'}
Start-DemoProcess 'dashboard' $cameraPython @((Join-Path $PSScriptRoot 'run-unified-dashboard.py'),'--port','8081') $root 8081
$ready=Wait-Demo 'http://127.0.0.1:8081/api/integration/readiness'
Write-Host "PASS isolated physical API; worker CHECK ONLY; worker STOPPED"
Write-Host "Telemetry fresh=$($ready.gate_telemetry_fresh); firmware matches physical=$($ready.firmware_mode_matches_api); environment fresh=$($ready.environment_fresh)"
Write-Host 'Dashboard: http://127.0.0.1:8081/#/dashboard'
Write-Host 'Hardware acceptance pending. No uploads or actuation performed.'
