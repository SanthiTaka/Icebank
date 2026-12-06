# Sprint 4 - Parte A: sobe as agências no Docker, testa persistência e token interno,
# e salva os prints compose-up.png, persistencia-volume.png e token-interno-401.png.
. (Join-Path $PSScriptRoot 'comum.ps1')
Start-Transcript -Path (Join-Path $PSScriptRoot 'parte-a.log') -Force | Out-Null

# Docker Desktop precisa estar rodando
docker info *> $null
if ($LASTEXITCODE -ne 0) {
    Write-Host "Iniciando o Docker Desktop..." -ForegroundColor Yellow
    Start-Process "C:\Program Files\Docker\Docker\Docker Desktop.exe" -ErrorAction SilentlyContinue
    for ($i = 0; $i -lt 60; $i++) { Start-Sleep 5; docker info *> $null; if ($LASTEXITCODE -eq 0) { break } }
}

# Agências antigas rodando fora do Docker ocupam as portas 4093-4095
foreach ($p in 4093, 4094, 4095) {
    Get-NetTCPConnection -LocalPort $p -State Listen -ErrorAction SilentlyContinue | ForEach-Object {
        $proc = Get-Process -Id $_.OwningProcess -ErrorAction SilentlyContinue
        if ($proc -and $proc.ProcessName -eq 'java') {
            Write-Host "Parando agência antiga (java, porta $p)..." -ForegroundColor Yellow
            Stop-Process -Id $proc.Id -Force
        }
    }
}

Write-Host "Construindo e subindo as agências (a primeira vez demora)..." -ForegroundColor Yellow
docker compose up --build -d
if ($LASTEXITCODE -ne 0) { Write-Host "docker compose falhou." -ForegroundColor Red; Stop-Transcript; return }
if (-not (EsperarAgencias)) { docker compose logs --tail 80; Stop-Transcript; return }
Start-Sleep -Seconds 8   # tempo para a eleição do Bully terminar

# ---------- print 1: compose-up ----------
Titulo "Parte A: 3 agências em containers"
Comando "docker compose ps --format 'table {{.Name}}\t{{.Service}}\t{{.Status}}\t{{.Ports}}'"
docker compose ps --format "table {{.Name}}`t{{.Service}}`t{{.Status}}`t{{.Ports}}" | Out-Host
Comando "docker compose logs | Select-String 'LÍDER|Started AgenciaApplication'"
docker compose logs 2>$null | Select-String 'tornou-se a L|Started AgenciaApplication' | Select-Object -Last 6 | ForEach-Object { $_.Line } | Out-Host
Print "compose-up.png"

# ---------- print 2: persistencia-volume ----------
Titulo "Parte A: estado persistido no volume"
$h = Login
Comando "Invoke-RestMethod -Method Post http://localhost:4000/contas -Body '{""titular"":""Ana"",""saldo"":1000}'"
try { Invoke-RestMethod http://localhost:4000/contas/0 -Headers $h | Out-Null; Write-Host "(conta 0 já existe)" }
catch { Invoke-RestMethod -Method Post http://localhost:4000/contas -Headers $h -ContentType 'application/json' -Body '{"titular":"Ana","saldo":1000}' | Format-List id, titular, saldo | Out-Host }
foreach ($c in @(@{p=4001; id=1; t='Bruno'; s=500}, @{p=4002; id=2; t='Carla'; s=300})) {
    try { Invoke-RestMethod "http://localhost:$($c.p)/contas/$($c.id)" -Headers $h | Out-Null }
    catch { Invoke-RestMethod -Method Post "http://localhost:$($c.p)/contas" -Headers $h -ContentType 'application/json' -Body (@{titular=$c.t; saldo=$c.s} | ConvertTo-Json) | Out-Null }
}
Comando "Invoke-RestMethod http://localhost:4000/contas/0   (antes do restart)"
Invoke-RestMethod http://localhost:4000/contas/0 -Headers $h | Format-Table id, titular, saldo, reservado, disponivel -AutoSize | Out-Host
Comando "docker compose restart agencia-0"
cmd /c "docker compose restart agencia-0 2>&1" | Out-Host
EsperarAgencias @(4000) | Out-Null
Comando "docker compose logs agencia-0 | Select-String 'ESTADO'"
docker compose logs agencia-0 2>$null | Select-String '\[ESTADO\]' | Select-Object -Last 1 | ForEach-Object { $_.Line } | Out-Host
Comando "Invoke-RestMethod http://localhost:4000/contas/0   (depois do restart)"
Invoke-RestMethod http://localhost:4000/contas/0 -Headers $h | Format-Table id, titular, saldo, reservado, disponivel -AutoSize | Out-Host
Print "persistencia-volume.png"

# ---------- print 3: token-interno-401 ----------
Titulo "Parte A: rotas internas protegidas pelo token"
Comando "Invoke-RestMethod http://localhost:4000/2pc/transacoes        (sem o token)"
try { Invoke-RestMethod http://localhost:4000/2pc/transacoes | Out-Host }
catch { Write-Host ("HTTP " + [int]$_.Exception.Response.StatusCode + " " + $_.Exception.Response.StatusCode) -ForegroundColor Red; Write-Host $_.ErrorDetails.Message }
Comando "Invoke-RestMethod http://localhost:4000/2pc/transacoes -Headers @{ 'x-token-interno' = '$Token' }"
Invoke-RestMethod http://localhost:4000/2pc/transacoes -Headers @{ 'x-token-interno' = $Token } | ConvertTo-Json -Depth 5 | Out-Host
Comando "Invoke-RestMethod http://localhost:4000/bully/lider            (continua público)"
Invoke-RestMethod http://localhost:4000/bully/lider | Format-List | Out-Host
Print "token-interno-401.png"

Stop-Transcript | Out-Null
Write-Host "Parte A concluída. As agências continuam rodando (docker compose ps)." -ForegroundColor Green
