# Stop only start-demo.ps1-owned processes; preserve storage and existing safety stops.
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$runtime=Join-Path $root '.runtime'
$ledgerPath=Join-Path $runtime 'demo-processes.json'
if(-not (Test-Path -LiteralPath $ledgerPath)){Write-Host 'No demo-owned processes recorded.';return}
$ledger=Get-Content -LiteralPath $ledgerPath -Raw | ConvertFrom-Json
foreach($name in @('dashboard','receiver','sensor','discovery')){
    $entry=$ledger.$name
    if(-not $entry){continue}
    $process=Get-Process -Id $entry.id -ErrorAction SilentlyContinue
    if(-not $process){continue}
    if($process.Path -ne $entry.path -or $process.StartTime.ToUniversalTime().ToString('o') -ne $entry.started){
        throw "$name process identity changed; refusing to stop it."
    }
    if($name -eq 'sensor'){
        $stopFile=Join-Path $runtime 'gate-demo.stop'
        $createdStop=-not (Test-Path -LiteralPath $stopFile)
        if($createdStop){Set-Content -LiteralPath $stopFile 'Requested demo shutdown'}
        try{Wait-Process -Id $process.Id -Timeout 15 -ErrorAction Stop}
        catch{throw 'Sender shutdown not confirmed; stop file and ledger retained.'}
        if($createdStop){Remove-Item -LiteralPath $stopFile}
    }else{
        & taskkill.exe /PID $process.Id /T /F | Out-Null
        if($LASTEXITCODE){throw "$name shutdown failed; ledger retained."}
    }
    Write-Host "Stopped demo-owned $name"
}
Remove-Item -LiteralPath $ledgerPath
Write-Host 'Demo stopped. Native broker/InfluxDB, safety holds and all data retained.'
