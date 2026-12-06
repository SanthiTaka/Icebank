# Sprint 4 - Parte C: transferências pela rota pública passando pelo 2PC
# (coordenadas pela líder), com os logs das duas fases. Prints: 2pc-commit.png,
# 2pc-abort.png e 2pc-abort-conta-inexistente.png.
. (Join-Path $PSScriptRoot 'comum.ps1')
Start-Transcript -Path (Join-Path $PSScriptRoot 'parte-c.log') -Force | Out-Null

Write-Host "Reconstruindo as agências com o código da Parte C..." -ForegroundColor Yellow
docker compose up --build -d
if ($LASTEXITCODE -ne 0) { Write-Host "docker compose falhou." -ForegroundColor Red; Stop-Transcript; return }
if (-not (EsperarAgencias)) { docker compose logs --tail 80; Stop-Transcript; return }
Start-Sleep -Seconds 10

$h = Login
foreach ($c in @(@{p=4000; id=0; t='Ana'; s=1000}, @{p=4001; id=1; t='Bruno'; s=500})) {
    try { Invoke-RestMethod "http://localhost:$($c.p)/contas/$($c.id)" -Headers $h | Out-Null }
    catch { Invoke-RestMethod -Method Post "http://localhost:$($c.p)/contas" -Headers $h -ContentType 'application/json' -Body (@{titular=$c.t; saldo=$c.s} | ConvertTo-Json) | Out-Null }
}

function Conta($porta, $id) {
    $c = Invoke-RestMethod "http://localhost:$porta/contas/$id" -Headers $h
    Write-Host ("    conta {0} ({1}, Agência {2}): saldo {3}  |  reservado {4}  |  disponivel {5}" -f $c.id, $c.titular, ($id % 3), $c.saldo, $c.reservado, $c.disponivel) -ForegroundColor White
}
function Transferir($origem, $destino, $valor) {
    $corpo = @{ idOrigem = $origem; idDestino = $destino; valor = $valor } | ConvertTo-Json -Compress
    Comando "Invoke-RestMethod -Method Post http://localhost:4000/transferencias -Body '$corpo'   (Agência 0, que NÃO é a líder)"
    try {
        $r = Invoke-RestMethod -Method Post http://localhost:4000/transferencias -Headers $h -ContentType 'application/json' -Body $corpo
        Write-Host "    HTTP 200" -ForegroundColor Green
    } catch {
        $codigo = [int]$_.Exception.Response.StatusCode
        $nome = @{ 422 = 'Unprocessable Entity'; 503 = 'Service Unavailable'; 400 = 'Bad Request' }[$codigo]
        Write-Host ("    HTTP {0} {1}" -f $codigo, $nome) -ForegroundColor Red
        $texto = $_.ErrorDetails.Message
        if (-not $texto) {
            # o PowerShell 5.1 nem sempre preenche ErrorDetails: lê o corpo da resposta
            $stream = $_.Exception.Response.GetResponseStream()
            if ($stream.CanSeek) { $stream.Position = 0 }
            $texto = (New-Object System.IO.StreamReader($stream)).ReadToEnd()
        }
        $r = $texto | ConvertFrom-Json
    }
    Write-Host ("    resultado: {0}   coordenador: Agência {1}   txId: {2}" -f $r.resultado, $r.coordenador, $r.txId) -ForegroundColor $(if ($r.resultado -eq 'COMMIT') { 'Green' } else { 'Red' })
    if ($r.motivos) { Write-Host ("    motivos: {0}" -f ($r.motivos -join ' ')) -ForegroundColor Red }
    return $r.txId
}
function LogsDa($txId) {
    Comando "docker compose logs | Select-String '$($txId.Substring(0,8))'   (as duas fases, nas três agências)"
    docker compose logs --no-color 2>$null | Select-String $txId |
        ForEach-Object { ($_.Line -replace '\s+\|\s+', ' | ') -replace "txId=$txId", "txId=$($txId.Substring(0,8))" } |
        ForEach-Object { if ($_.Length -gt 175) { $_.Substring(0, 175) + '...' } else { $_ } } | Out-Host
}

# ---------- COMMIT ----------
Titulo "Parte C: transferência entre agências pelo 2PC (COMMIT)"
Comando "GET /contas/0 e /contas/1  (antes)"; Conta 4000 0; Conta 4001 1
$tx = Transferir 0 1 100
Comando "GET /contas/0 e /contas/1  (depois: débito e crédito aplicados)"; Conta 4000 0; Conta 4001 1
LogsDa $tx
Print "2pc-commit.png"

# ---------- ABORT: saldo insuficiente ----------
Titulo "Parte C: transferência abortada por saldo insuficiente (ABORT)"
Comando "GET /contas/0 e /contas/1  (antes)"; Conta 4000 0; Conta 4001 1
$tx = Transferir 0 1 99999
Comando "GET /contas/0 e /contas/1  (depois: nada mudou, nenhuma reserva presa)"; Conta 4000 0; Conta 4001 1
LogsDa $tx
Print "2pc-abort.png"

# ---------- ABORT: conta de destino inexistente ----------
Titulo "Parte C: destino inexistente - o débito NÃO fica aplicado (no Sprint 2 o dinheiro sumia)"
Comando "GET /contas/0  (antes)"; Conta 4000 0
$tx = Transferir 0 99 50
Comando "GET /contas/0  (depois: saldo igual, reservado 0)"; Conta 4000 0
LogsDa $tx
Print "2pc-abort-conta-inexistente.png"

Stop-Transcript | Out-Null
Write-Host "Parte C concluída." -ForegroundColor Green
