# Sprint 4 - continuidade: o que os Sprints 1 a 3 entregaram continua
# funcionando com as agências em containers e o 2PC.
# Prints: continuidade-api.png (JWT, portas antigas, CORS, contratos usados
# pelo frontend e pelo app) e continuidade-frontend.png (o frontend web de
# verdade, num Edge sem janela controlado pelo DevTools Protocol).
. (Join-Path $PSScriptRoot 'comum.ps1')
Start-Transcript -Path (Join-Path $PSScriptRoot 'continuidade.log') -Force | Out-Null

function Codigo($bloco) {
    try { & $bloco | Out-Null; return 200 }
    catch { if ($_.Exception.Response) { return [int]$_.Exception.Response.StatusCode } else { return 0 } }
}
function Linha($ok, $texto) {
    Write-Host ("    {0} {1}" -f $(if ($ok) { '[ok]   ' } else { '[FALHA]' }), $texto) -ForegroundColor $(if ($ok) { 'Green' } else { 'Red' })
}
function LerErro($erro) {
    $s = $erro.Exception.Response.GetResponseStream(); if ($s.CanSeek) { $s.Position = 0 }
    $texto = $erro.ErrorDetails.Message; if (-not $texto) { $texto = (New-Object System.IO.StreamReader($s)).ReadToEnd() }
    return $texto | ConvertFrom-Json
}

Remove-Item Env:FALHA_2PC_* -ErrorAction SilentlyContinue
Write-Host "Subindo as agências (docker compose up -d)..." -ForegroundColor Yellow
docker compose up -d 2>&1 | Out-Null
EsperarAgencias | Out-Null
for ($i = 0; $i -lt 60; $i++) { try { if ((Invoke-RestMethod http://localhost:4093/bully/lider -TimeoutSec 2).liderAtual -eq 2) { break } } catch { }; Start-Sleep -Seconds 2 }

# ---------- print 1: API ----------
Titulo "Continuidade: JWT, portas dos Sprints 1-3, CORS e contratos do frontend e do app"

Comando "GET http://localhost:4093/contas/0   (sem token)"
$c = Codigo { Invoke-RestMethod http://localhost:4093/contas/0 }
Linha ($c -eq 401 -or $c -eq 403) "HTTP $($c): as rotas bancárias continuam exigindo JWT"

Comando "POST http://localhost:4093/auth/login   {usuario: admin, senha: 123456}"
$login = Invoke-RestMethod -Method Post http://localhost:4093/auth/login -ContentType 'application/json' -Body '{"usuario":"admin","senha":"123456"}'
$h = @{ Authorization = "Bearer $($login.token)" }
Linha ([bool]$login.token) ("token JWT emitido ({0}...)" -f $login.token.Substring(0, 20))
$c = Codigo { Invoke-RestMethod -Method Post http://localhost:4093/auth/login -ContentType 'application/json' -Body '{"usuario":"admin","senha":"errada"}' }
Linha ($c -eq 401) "senha errada: HTTP $c"

Comando "GET /contas/{id} com o token nas portas 4093, 4094 e 4095 (as dos Sprints 1-3)"
foreach ($p in 4093, 4094, 4095) {
    $id = $p - 4093
    try {
        $conta = Invoke-RestMethod "http://localhost:$p/contas/$id" -Headers $h
        Linha $true ("porta {0} -> Agência {1}: conta {2} ({3}) saldo {4}  disponível {5}  vetor [{6}]" -f $p, $conta.agencia, $conta.id, $conta.titular, $conta.saldo, $conta.disponivel, ($conta.vetorAtual -join ', '))
    } catch {
        $c = [int]$_.Exception.Response.StatusCode
        Linha ($c -eq 404) ("porta {0} -> HTTP {1} (conta {2} não existe nesta agência, mas o JWT foi aceito)" -f $p, $c, $id)
    }
}
$token1 = (Invoke-RestMethod -Method Post http://localhost:4094/auth/login -ContentType 'application/json' -Body '{"usuario":"admin","senha":"123456"}').token
$c = Codigo { Invoke-RestMethod http://localhost:4095/contas -Headers @{ Authorization = "Bearer $token1" } }
Linha ($c -eq 200) "token emitido pela Agência 1 aceito pela Agência 2 (mesma chave JWT): HTTP $c"

Comando "OPTIONS http://localhost:4094/transferencias   Origin: http://127.0.0.1:5500 (Live Server)"
$pre = Invoke-WebRequest -Method Options http://localhost:4094/transferencias -UseBasicParsing -Headers @{ Origin = 'http://127.0.0.1:5500'; 'Access-Control-Request-Method' = 'POST'; 'Access-Control-Request-Headers' = 'authorization,content-type' }
Linha ($pre.Headers['Access-Control-Allow-Origin'] -eq 'http://127.0.0.1:5500') ("CORS: Access-Control-Allow-Origin = {0}" -f $pre.Headers['Access-Control-Allow-Origin'])

Comando "POST http://localhost:4094/transferencias   (o que o frontend e o app chamam)"
# Invoke-WebRequest + UTF-8: o PowerShell 5.1 leria os acentos como ISO-8859-1
$bruto = Invoke-WebRequest -UseBasicParsing -Method Post http://localhost:4094/transferencias -Headers $h -ContentType 'application/json' -Body '{"idOrigem":0,"idDestino":1,"valor":1}'
$t = [Text.Encoding]::UTF8.GetString($bruto.RawContentStream.ToArray()) | ConvertFrom-Json
Linha ($t.mensagem -and $t.resultado -eq 'COMMIT') ("HTTP 200  mensagem: '{0}'  (campo lido pelo frontend e pelo app)  resultado: {1}" -f $t.mensagem, $t.resultado)
try { Invoke-RestMethod -Method Post http://localhost:4094/transferencias -Headers $h -ContentType 'application/json' -Body '{"idOrigem":0,"idDestino":1,"valor":999999}' | Out-Null }
catch { $e = LerErro $_; Linha ([bool]$e.erro) ("HTTP {0}  erro: '{1}'  (o campo que o frontend e o app mostram)" -f [int]$_.Exception.Response.StatusCode, $e.erro) }

Comando "GET http://localhost:4095/bully/status   (painel de liderança do app e do frontend)"
$st = Invoke-RestMethod http://localhost:4095/bully/status
Linha ($st.liderAtual -eq 2) ("idAgencia {0}  liderAtual {1}  eleicaoEmAndamento {2}  historicoLideres: {3} registro(s)" -f $st.idAgencia, $st.liderAtual, $st.eleicaoEmAndamento, @($st.historicoLideres).Count)

Comando "POST http://localhost:4093/contas/0/sincronizar   (fila offline do app, Sprint 3)"
$antes = Invoke-RestMethod http://localhost:4093/contas/0 -Headers $h
try {
    $r = Invoke-RestMethod -Method Post http://localhost:4093/contas/0/sincronizar -Headers $h -ContentType 'application/json' -Body (@{ tipo = 'DEPOSITO'; valor = 1; vetorConhecido = $antes.vetorAtual } | ConvertTo-Json -Compress)
    Linha $true ("vetor atual [{0}]: HTTP 200, depósito aplicado, saldo {1}" -f ($antes.vetorAtual -join ', '), $r.saldo)
} catch { $e = LerErro $_; Linha $false ("HTTP {0} {1}" -f [int]$_.Exception.Response.StatusCode, $e.erro) }
try {
    Invoke-RestMethod -Method Post http://localhost:4093/contas/0/sincronizar -Headers $h -ContentType 'application/json' -Body '{"tipo":"SAQUE","valor":1,"vetorConhecido":[0,0,0]}' | Out-Null
    Linha $false "vetor antigo deveria dar 409"
} catch {
    $c = [int]$_.Exception.Response.StatusCode
    Linha ($c -eq 409) "vetor antigo [0, 0, 0]: HTTP $c (conflito, a operação offline não é aplicada)"
}
Print "continuidade-api.png"

# ---------- print 2: o frontend web ----------
Write-Host ""
Write-Host "Abrindo o frontend web (nginx na porta 5500, como o Live Server) num Edge sem janela..." -ForegroundColor Yellow
docker rm -f iceibank-frontend 2>&1 | Out-Null
docker run -d --name iceibank-frontend -p 5500:80 -v "$($Raiz)\frontend:/usr/share/nginx/html:ro" nginx:alpine 2>&1 | Out-Null
$edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
$perfil = Join-Path $env:TEMP 'iceibank-edge-continuidade'
Remove-Item $perfil -Recurse -Force -ErrorAction SilentlyContinue
$proc = Start-Process $edge -PassThru -ArgumentList '--headless=new', '--remote-debugging-port=9333', "--user-data-dir=$perfil", '--window-size=1400,1000', '--no-first-run', 'about:blank'
$pagina = $null
for ($i = 0; $i -lt 30 -and -not $pagina; $i++) {
    Start-Sleep -Milliseconds 500
    try { $pagina = (Invoke-RestMethod http://127.0.0.1:9333/json -TimeoutSec 2) | Where-Object { $_.type -eq 'page' } | Select-Object -First 1 } catch { }
}
$ws = New-Object System.Net.WebSockets.ClientWebSocket
$ws.ConnectAsync([Uri]$pagina.webSocketDebuggerUrl, [Threading.CancellationToken]::None).Wait()
$script:cdpId = 0
function Cdp($metodo, $params = @{}) {
    $script:cdpId++
    $msg = @{ id = $script:cdpId; method = $metodo; params = $params } | ConvertTo-Json -Depth 6 -Compress
    $bytes = [Text.Encoding]::UTF8.GetBytes($msg)
    $ws.SendAsync([ArraySegment[byte]]::new($bytes), 'Text', $true, [Threading.CancellationToken]::None).Wait()
    $buffer = New-Object byte[] 1048576
    while ($true) {
        $ms = New-Object IO.MemoryStream
        do {
            $r = $ws.ReceiveAsync([ArraySegment[byte]]::new($buffer), [Threading.CancellationToken]::None).Result
            $ms.Write($buffer, 0, $r.Count)
        } while (-not $r.EndOfMessage)
        $resp = [Text.Encoding]::UTF8.GetString($ms.ToArray()) | ConvertFrom-Json
        if ($resp.id -eq $script:cdpId) { return $resp.result }
    }
}
function Js($codigo) { Cdp 'Runtime.evaluate' @{ expression = $codigo; awaitPromise = $true } | Out-Null }

Cdp 'Page.navigate' @{ url = 'http://127.0.0.1:5500/' } | Out-Null
Start-Sleep -Seconds 3
Js "document.getElementById('usuario').value='admin'; document.getElementById('senha').value='123456'; document.getElementById('login-form').requestSubmit();"
Start-Sleep -Seconds 3
Js "document.getElementById('consulta-id').value='0'; document.getElementById('consulta-button').click();"
Start-Sleep -Seconds 2
Js "document.querySelector('.aba[data-aba=transferencia]').click(); document.getElementById('transferencia-origem').value='0'; document.getElementById('transferencia-destino').value='1'; document.getElementById('transferencia-valor').value='25'; document.getElementById('transferencia-button').click();"
Start-Sleep -Seconds 5   # o painel de liderança atualiza a cada 3 s
$altura = [int][Math]::Ceiling((Cdp 'Page.getLayoutMetrics').cssContentSize.height)
$foto = Cdp 'Page.captureScreenshot' @{ format = 'png'; captureBeyondViewport = $true; clip = @{ x = 0; y = 0; width = 1400; height = $altura; scale = 1 } }
$destino = Join-Path $Raiz 'evidencias\sprint4\continuidade-frontend.png'
[IO.File]::WriteAllBytes($destino, [Convert]::FromBase64String($foto.data))
Write-Host "[print salvo: evidencias\sprint4\continuidade-frontend.png]" -ForegroundColor DarkGray
$texto = (Cdp 'Runtime.evaluate' @{ expression = "document.getElementById('transferencia-resultado').innerText"; returnByValue = $true }).result.value
Write-Host "    resultado mostrado no frontend: $texto" -ForegroundColor Green

$ws.Dispose()
Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" | Where-Object { $_.CommandLine -match 'iceibank-edge-continuidade' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
docker rm -f iceibank-frontend 2>&1 | Out-Null

Stop-Transcript | Out-Null
Write-Host "Continuidade concluída." -ForegroundColor Green
