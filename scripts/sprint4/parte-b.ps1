# Sprint 4 - Parte B: simula o coordenador à mão chamando as rotas internas do
# participante (preparar e decidir), como na seção 6.5 do roteiro.
. (Join-Path $PSScriptRoot 'comum.ps1')
Start-Transcript -Path (Join-Path $PSScriptRoot 'parte-b.log') -Force | Out-Null

Write-Host "Reconstruindo as agências com o código da Parte B..." -ForegroundColor Yellow
docker compose up --build -d
if ($LASTEXITCODE -ne 0) { Write-Host "docker compose falhou." -ForegroundColor Red; Stop-Transcript; return }
if (-not (EsperarAgencias)) { docker compose logs --tail 80; Stop-Transcript; return }
Start-Sleep -Seconds 8

$h = Login
$hi = @{ 'x-token-interno' = $Token }
$sufixo = Get-Date -Format 'HHmmss'
try { Invoke-RestMethod http://localhost:4000/contas/0 -Headers $h | Out-Null }
catch { Invoke-RestMethod -Method Post http://localhost:4000/contas -Headers $h -ContentType 'application/json' -Body '{"titular":"Ana","saldo":1000}' | Out-Null }

function Conta0 {
    $c = Invoke-RestMethod http://localhost:4000/contas/0 -Headers $h
    Write-Host ("    conta {0} ({1}): saldo {2}  |  reservado {3}  |  disponivel {4}" -f $c.id, $c.titular, $c.saldo, $c.reservado, $c.disponivel) -ForegroundColor White
}
function Preparar($tx, $valor) {
    $corpo = @{ txId = $tx; operacao = @{ tipo = 'DEBITO'; idConta = 0; valor = $valor }; coordenador = 2 } | ConvertTo-Json -Compress
    Comando "POST /2pc/preparar  $corpo"
    $r = Invoke-RestMethod -Method Post http://localhost:4000/2pc/preparar -ContentType 'application/json' -Headers $hi -Body $corpo
    $cor = if ($r.voto -eq 'SIM') { 'Green' } else { 'Red' }
    Write-Host ("    voto: {0}{1}" -f $r.voto, $(if ($r.motivo) { "  (motivo: $($r.motivo))" } else { '' })) -ForegroundColor $cor
}
function Decidir($tx, $decisao) {
    $corpo = @{ txId = $tx; decisao = $decisao } | ConvertTo-Json -Compress
    Comando "POST /2pc/decidir   $corpo"
    $r = Invoke-RestMethod -Method Post http://localhost:4000/2pc/decidir -ContentType 'application/json' -Headers $hi -Body $corpo
    Write-Host ("    ok: {0}" -f $r.ok) -ForegroundColor Green
}

# ---------- COMMIT com idempotência ----------
$t1 = "teste-commit-$sufixo"
Titulo "Parte B: participante - voto SIM, reserva e COMMIT (idempotente)"
Comando "GET /contas/0  (antes)"; Conta0
Preparar $t1 100
Comando "GET /contas/0  (depois de votar SIM: 100 reservado)"; Conta0
Preparar $t1 100
Write-Host "    (mesma pergunta de novo: voto repetido, reserva NÃO duplica)" -ForegroundColor DarkGray
Decidir $t1 'COMMIT'
Decidir $t1 'COMMIT'
Comando "GET /contas/0  (depois de 2x COMMIT: debitou 100 uma vez só)"; Conta0
Print "2pc-participante-commit.png"

# ---------- ABORT e voto NAO ----------
$t2 = "teste-abort-$sufixo"
$t3 = "teste-semsaldo-$sufixo"
Titulo "Parte B: participante - ABORT libera a reserva e voto NAO"
Comando "GET /contas/0  (antes)"; Conta0
Preparar $t2 50
Comando "GET /contas/0  (50 reservado)"; Conta0
Decidir $t2 'ABORT'
Comando "GET /contas/0  (ABORT: reserva liberada, saldo igual)"; Conta0
Preparar $t3 99999
Comando "GET /2pc/transacoes  (participações desta execução)"
(Invoke-RestMethod http://localhost:4000/2pc/transacoes -Headers $hi).participacoes |
    Where-Object { $_.txId -like "*$sufixo" } |
    Select-Object txId, estado, @{n='operacao'; e={"$($_.operacao.tipo) conta $($_.operacao.idConta) valor $($_.operacao.valor)"}}, motivo |
    Format-Table -AutoSize | Out-Host
Print "2pc-participante-abort.png"

Stop-Transcript | Out-Null
Write-Host "Parte B concluída." -ForegroundColor Green
