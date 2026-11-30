# Sprint 3 - Parte E (tarefa 9.5): reproduz o conflito de sincronizacao offline-first.
# Uso (com a Agencia 0 no ar):  .\scripts\teste-sincronizacao.ps1
param(
    [string]$Base = "http://localhost:4093"
)

Get-Date

$login = Invoke-RestMethod -Uri "$Base/auth/login" -Method Post -ContentType "application/json" `
    -Body '{"usuario":"admin","senha":"123456"}'
$headers = @{ Authorization = "Bearer $($login.token)" }

Write-Host "`n1) Criando conta e lendo o vetorAtual" -ForegroundColor Cyan
$conta = Invoke-RestMethod -Uri "$Base/contas" -Method Post -ContentType "application/json" `
    -Headers $headers -Body '{"titular":"Teste Offline","saldo":100}'
$leitura = Invoke-RestMethod -Uri "$Base/contas/$($conta.id)" -Headers $headers
$vetorAntigo = $leitura.vetorAtual
Write-Host "Conta $($conta.id) | saldo $($leitura.saldo) | vetorAtual guardado: [$($vetorAntigo -join ', ')]"

Write-Host "`n2) Deposito direto (mudanca 'enquanto o app estava offline')" -ForegroundColor Cyan
$dep = Invoke-RestMethod -Uri "$Base/contas/$($conta.id)/deposito" -Method Post -ContentType "application/json" `
    -Headers $headers -Body '{"valor":25}'
Write-Host "Saldo agora: $($dep.saldo) | vetorAtual: [$($dep.vetorAtual -join ', ')]"

Write-Host "`n3) Sincronizando com o vetor ANTIGO -> esperado 409" -ForegroundColor Cyan
$corpo = @{ tipo = "SAQUE"; valor = 10; vetorConhecido = $vetorAntigo } | ConvertTo-Json -Compress
try {
    Invoke-RestMethod -Uri "$Base/contas/$($conta.id)/sincronizar" -Method Post -ContentType "application/json" `
        -Headers $headers -Body $corpo
    Write-Host "Inesperado: a sincronizacao foi aceita." -ForegroundColor Red
} catch {
    $status = $_.Exception.Response.StatusCode.value__
    Write-Host "HTTP $status" -ForegroundColor Yellow
    $conflito = $_.ErrorDetails.Message | ConvertFrom-Json
    $conflito | ConvertTo-Json -Depth 5
    $vetorNovo = $conflito.vetorAtual
}

Write-Host "`n5) Sincronizando de novo com o vetorAtual devolvido no 409 -> esperado 200" -ForegroundColor Cyan
$corpo = @{ tipo = "SAQUE"; valor = 10; vetorConhecido = $vetorNovo } | ConvertTo-Json -Compress
Invoke-RestMethod -Uri "$Base/contas/$($conta.id)/sincronizar" -Method Post -ContentType "application/json" `
    -Headers $headers -Body $corpo | ConvertTo-Json -Depth 5
