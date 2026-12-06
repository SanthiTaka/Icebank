# Sprint 4 - captura do vídeo de demonstração.
# Roda todos os testes do Sprint 4 pelo frontend (num Edge sem janela, gravado
# pelo DevTools Protocol) e pelo terminal. Salva em scripts\sprint4\video-captura\:
#   frames\*.jpg + frames.csv   quadros do navegador com o horário de cada um
#   eventos.jsonl               marcas de cena, endereços abertos e saídas de terminal
# e compacta tudo em scripts\sprint4\video-captura.zip. A montagem do vídeo é
# feita depois, a partir desses arquivos.
. (Join-Path $PSScriptRoot 'comum.ps1')
$ErrorActionPreference = 'Continue'

$saida = Join-Path $PSScriptRoot 'video-captura'
Remove-Item $saida -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force -Path (Join-Path $saida 'frames') | Out-Null
$arqEventos = Join-Path $saida 'eventos.jsonl'
$arqFrames = Join-Path $saida 'frames.csv'
$utf8 = New-Object System.Text.UTF8Encoding $false
[IO.File]::WriteAllText($arqFrames, "seq,t`n", $utf8)
[IO.File]::WriteAllText($arqEventos, "", $utf8)

function Agora { [DateTimeOffset]::Now.ToUnixTimeMilliseconds() }
function Evento($obj) {
    $obj['t'] = Agora
    [IO.File]::AppendAllText($arqEventos, (($obj | ConvertTo-Json -Compress -Depth 5) + "`n"), $utf8)
}
function Marca($nome, $extra = @{}) {
    $e = @{ tipo = 'marca'; nome = $nome }
    foreach ($k in $extra.Keys) { $e[$k] = $extra[$k] }
    Evento $e
    Write-Host "  [marca] $nome" -ForegroundColor DarkGray
}

# ---------------- preparação (não aparece no vídeo) ----------------
Write-Host "Preparando o ambiente..." -ForegroundColor Yellow
Remove-Item Env:FALHA_2PC_0, Env:FALHA_2PC_1, Env:FALHA_2PC_2 -ErrorAction SilentlyContinue
$build = Join-Path $Raiz 'serverless\build'
if (-not (Test-Path (Join-Path $build 'gerar-comprovante.zip'))) {
    New-Item -ItemType Directory -Force -Path $build | Out-Null
    Compress-Archive -Path (Join-Path $Raiz 'serverless\gerar-comprovante\index.mjs') -DestinationPath (Join-Path $build 'gerar-comprovante.zip') -Force
    Compress-Archive -Path (Join-Path $Raiz 'serverless\consultar-comprovante\handler.py') -DestinationPath (Join-Path $build 'consultar-comprovante.zip') -Force
}
cmd.exe /c "docker compose --profile nuvem up -d 2>&1" | Out-Null
EsperarAgencias | Out-Null
for ($i = 0; $i -lt 90; $i++) { try { $s = Invoke-RestMethod http://localhost:4566/_localstack/health -TimeoutSec 2; if ($s.services.lambda) { break } } catch { }; Start-Sleep -Seconds 2 }
cmd.exe /c "docker compose exec -T agencia-2 sh -c `"rm -f /dados/falha-*`" 2>&1" | Out-Null
$initSaida = cmd.exe /c "docker compose exec -T localstack sh /scripts/init.sh 2>nul"
$ApiId = (($initSaida | Select-String '^API_ID=(.+)$' | Select-Object -First 1).Matches[0].Groups[1].Value).Trim()
function Lider($p) { try { (Invoke-RestMethod "http://localhost:$p/bully/lider" -TimeoutSec 2).liderAtual } catch { $null } }
for ($i = 0; $i -lt 90; $i++) { if ((Lider 4093) -eq 2 -and (Lider 4094) -eq 2 -and (Lider 4095) -eq 2) { break }; Start-Sleep -Seconds 2 }
$tok = (Invoke-RestMethod -Method Post http://localhost:4093/auth/login -ContentType 'application/json' -Body '{"usuario":"admin","senha":"123456"}').token
$H = @{ Authorization = "Bearer $tok" }
foreach ($c in @(@{p = 4093; id = 0; t = 'Ana'; s = 1000 }, @{p = 4094; id = 1; t = 'Bruno'; s = 500 }, @{p = 4095; id = 2; t = 'Carla'; s = 300 })) {
    try { Invoke-RestMethod "http://localhost:$($c.p)/contas/$($c.id)" -Headers $H | Out-Null }
    catch { Invoke-RestMethod -Method Post "http://localhost:$($c.p)/contas" -Headers $H -ContentType 'application/json' -Body (@{ titular = $c.t; saldo = $c.s } | ConvertTo-Json) | Out-Null }
}
function Conta($p, $id) { Invoke-RestMethod "http://localhost:$p/contas/$id" -Headers $H }

# ---------------- terminal ----------------
function Term($id, $mostrado, [scriptblock]$bloco) {
    Write-Host "PS> $mostrado" -ForegroundColor Yellow
    $t0 = Agora
    $linhas = @(& $bloco) | ForEach-Object { "$_" }
    $texto = ($linhas -join "`n").TrimEnd()
    Write-Host $texto
    Evento @{ tipo = 'terminal'; id = $id; cmd = $mostrado; saida = $texto; inicio = $t0 }
    Bombear 300
}
function Executar($linha) { cmd.exe /c "$linha 2>&1" }
function SoLinhas($linhas, $padrao) {
    $linhas | Where-Object { $_ -match $padrao } | ForEach-Object {
        (($_ -replace '\s+\|\s+', ' | ') -replace '(txId=[0-9a-f]{8})[0-9a-f-]{28}', '$1') -replace '^(agencia-\d)-1', '$1'
    }
}

# ---------------- navegador (Edge sem janela + DevTools Protocol) ----------------
$edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
$perfil = Join-Path $env:TEMP 'iceibank-edge-video'
Remove-Item $perfil -Recurse -Force -ErrorAction SilentlyContinue
cmd.exe /c "docker rm -f iceibank-frontend 2>&1" | Out-Null
cmd.exe /c "docker run -d --name iceibank-frontend -p 5500:80 -v `"$($Raiz)\frontend:/usr/share/nginx/html:ro`" nginx:alpine 2>&1" | Out-Null
$proc = Start-Process $edge -PassThru -ArgumentList '--headless=new', '--remote-debugging-port=9334', "--user-data-dir=$perfil", '--window-size=1400,984', '--hide-scrollbars', '--no-first-run', '--force-device-scale-factor=1', 'about:blank'
$pagina = $null
for ($i = 0; $i -lt 40 -and -not $pagina; $i++) {
    Start-Sleep -Milliseconds 500
    try { $pagina = (Invoke-RestMethod http://127.0.0.1:9334/json -TimeoutSec 2) | Where-Object { $_.type -eq 'page' } | Select-Object -First 1 } catch { }
}
$ws = New-Object System.Net.WebSockets.ClientWebSocket
$ws.ConnectAsync([Uri]$pagina.webSocketDebuggerUrl, [Threading.CancellationToken]::None).Wait()

$script:id = 0
$script:seq = 0
$script:rxBuf = New-Object byte[] 4194304
$script:rxMs = New-Object IO.MemoryStream
$script:rxTask = $null
$dirFrames = Join-Path $saida 'frames'

function Enviar($metodo, $params) {
    $script:id++
    $msg = @{ id = $script:id; method = $metodo; params = $params } | ConvertTo-Json -Depth 8 -Compress
    $bytes = [Text.Encoding]::UTF8.GetBytes($msg)
    $ws.SendAsync([ArraySegment[byte]]::new($bytes), 'Text', $true, [Threading.CancellationToken]::None).Wait()
    return $script:id
}
function ProximaMensagem([int]$ms) {
    $limite = (Agora) + $ms
    while ($true) {
        if (-not $script:rxTask) { $script:rxTask = $ws.ReceiveAsync([ArraySegment[byte]]::new($script:rxBuf), [Threading.CancellationToken]::None) }
        $resta = [Math]::Max(0, $limite - (Agora))
        if (-not $script:rxTask.Wait([int]$resta)) { return $null }
        $r = $script:rxTask.Result; $script:rxTask = $null
        $script:rxMs.Write($script:rxBuf, 0, $r.Count)
        if ($r.EndOfMessage) {
            $txt = [Text.Encoding]::UTF8.GetString($script:rxMs.ToArray()); $script:rxMs.SetLength(0)
            return ($txt | ConvertFrom-Json)
        }
    }
}
function Tratar($m) {
    if ($m.method -eq 'Page.screencastFrame') {
        $script:seq++
        $nome = '{0:D6}.jpg' -f $script:seq
        [IO.File]::WriteAllBytes((Join-Path $dirFrames $nome), [Convert]::FromBase64String($m.params.data))
        [IO.File]::AppendAllText($arqFrames, "$($script:seq),$(Agora)`n", $utf8)
        Enviar 'Page.screencastFrameAck' @{ sessionId = $m.params.sessionId } | Out-Null
    }
}
function Cdp($metodo, $params = @{}) {
    $meu = Enviar $metodo $params
    while ($true) {
        $m = ProximaMensagem 90000
        if ($null -eq $m) { Write-Host "  (sem resposta para $metodo)" -ForegroundColor Red; return $null }
        if ($m.id -eq $meu) { return $m.result }
        Tratar $m
    }
}
function Bombear([int]$ms) {
    $limite = (Agora) + $ms
    while ((Agora) -lt $limite) {
        $m = ProximaMensagem ([Math]::Max(1, $limite - (Agora)))
        if ($m) { Tratar $m }
    }
}
function Js($codigo) {
    $r = Cdp 'Runtime.evaluate' @{ expression = $codigo; awaitPromise = $true; returnByValue = $true }
    if ($r.exceptionDetails) { Write-Host "  JS: $($r.exceptionDetails.exception.description)" -ForegroundColor Red }
    return $r.result.value
}
function Ir($url, $rotulo) {
    Evento @{ tipo = 'url'; url = $url; rotulo = $rotulo }
    Cdp 'Page.navigate' @{ url = $url } | Out-Null
    Bombear 2500
}

$ajudante = @'
window.__demo = {
  sleep(ms) { return new Promise(r => setTimeout(r, ms)); },
  cursor() {
    let c = document.getElementById('__cur');
    if (!c) {
      c = document.createElement('div'); c.id = '__cur';
      c.style.cssText = 'position:fixed;left:0;top:0;width:26px;height:26px;margin:-13px 0 0 -13px;border-radius:50%;' +
        'border:3px solid #fff;background:rgba(30,79,216,.45);box-shadow:0 2px 10px rgba(0,0,0,.35);z-index:2147483647;' +
        'pointer-events:none;transition:transform .65s cubic-bezier(.4,0,.2,1);transform:translate(700px,560px)';
      document.body.appendChild(c);
    }
    return c;
  },
  async move(sel) {
    const el = document.querySelector(sel);
    if (!el) throw new Error('sem elemento ' + sel);
    const r0 = el.getBoundingClientRect();
    if (r0.top < 70 || r0.bottom > innerHeight - 30) { el.scrollIntoView({ block: 'center' }); await this.sleep(250); }
    const r = el.getBoundingClientRect();
    this.cursor().style.transform = `translate(${r.left + Math.min(r.width / 2, 120)}px,${r.top + r.height / 2}px)`;
    await this.sleep(750);
    return el;
  },
  async click(sel) {
    const el = await this.move(sel);
    this.cursor().animate([{ background: 'rgba(30,79,216,.45)' }, { background: 'rgba(139,232,245,.95)' }, { background: 'rgba(30,79,216,.45)' }], { duration: 350 });
    el.click();
    await this.sleep(450);
  },
  async type(sel, texto) {
    const el = await this.move(sel);
    el.focus(); el.value = '';
    for (const ch of String(texto)) { el.value += ch; el.dispatchEvent(new Event('input', { bubbles: true })); await this.sleep(85); }
    await this.sleep(300);
  },
  async select(sel, valor) {
    const el = await this.move(sel);
    el.value = String(valor); el.dispatchEvent(new Event('change', { bubbles: true }));
    await this.sleep(700);
  },
  json() {
    let o; try { o = JSON.parse(document.body.innerText); } catch (e) { return false; }
    const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;');
    const pinta = (v, n) => {
      const pad = '  '.repeat(n);
      if (Array.isArray(v)) return v.length ? '[\n' + v.map(x => pad + '  ' + pinta(x, n + 1)).join(',\n') + '\n' + pad + ']' : '[]';
      if (v && typeof v === 'object') return '{\n' + Object.entries(v).map(([k, x]) => pad + '  <span class=k>"' + esc(k) + '"</span>: ' + pinta(x, n + 1)).join(',\n') + '\n' + pad + '}';
      if (typeof v === 'string') return '<span class=s>"' + esc(v) + '"</span>';
      return '<span class=n>' + esc(v) + '</span>';
    };
    document.head.innerHTML = '<style>body{margin:0;background:#f6f8fc;font:22px/1.55 Consolas,"Cascadia Mono",monospace;color:#1a2433}' +
      'pre{margin:0;padding:34px 44px;white-space:pre-wrap}.k{color:#1e4fd8}.s{color:#0f8a6a}.n{color:#c2410c}</style>';
    document.body.innerHTML = '<pre>' + pinta(o, 0) + '</pre>';
    return true;
  }
};
'@

Cdp 'Page.enable' | Out-Null
Cdp 'Emulation.setDeviceMetricsOverride' @{ width = 1400; height = 984; deviceScaleFactor = 1; mobile = $false } | Out-Null
Cdp 'Page.addScriptToEvaluateOnNewDocument' @{ source = $ajudante } | Out-Null
Cdp 'Page.startScreencast' @{ format = 'jpeg'; quality = 82; maxWidth = 1280; maxHeight = 900; everyNthFrame = 1 } | Out-Null

$APP = 'http://127.0.0.1:5500/'
function D($js) { Js "(async () => { $js })()" | Out-Null }
function Transferir($origem, $destino, $valor) {
    D "await __demo.click('.aba[data-aba=transferencia]'); await __demo.type('#transferencia-origem','$origem'); await __demo.type('#transferencia-destino','$destino'); await __demo.type('#transferencia-valor','$valor'); await __demo.click('#transferencia-button');"
    Bombear 2500
    $msg = Js "document.getElementById('transferencia-resultado').innerText"
    Write-Host "    frontend: $msg" -ForegroundColor Cyan
    return $msg
}
function Consultar($porta, $id) {
    D "await __demo.select('#agencia','$porta'); await __demo.type('#consulta-id','$id'); await __demo.click('#consulta-button');"
    Bombear 1500
}
function AbrirJson($url, $rotulo) {
    Ir $url $rotulo
    for ($i = 0; $i -lt 60; $i++) { if (Js "!!(window.__demo && __demo.json())") { break }; Bombear 500 }
    Bombear 2500
}
function VoltarApp {
    Ir $APP 'frontend'
    Bombear 2000
}

Marca 'inicio' @{ apiId = $ApiId }

# ===== 1. Docker =====
Marca 'docker'
Term 'ps' 'docker compose ps' { docker compose --profile nuvem ps --format "table {{.Service}}`t{{.Status}}" 2>&1 }

# ===== 2. Login e contas =====
Ir $APP 'frontend'
Marca 'login'
D "await __demo.type('#usuario','admin'); await __demo.type('#senha','123456'); await __demo.click('#login-form button[type=submit]');"
Bombear 4500
Marca 'contas'
Consultar 4094 1
Consultar 4095 2
Consultar 4093 0
Marca 'contas-fim'

# ===== 3. COMMIT =====
Marca 'commit'
$m = Transferir 0 1 25
$px = ([regex]::Match($m, 'txId ([0-9a-f]{8})')).Groups[1].Value
Bombear 1500
Marca 'commit-fim' @{ tx = $px }
Start-Sleep -Seconds 1
Term 'logs-commit' "docker compose logs | Select-String $px" { SoLinhas (Executar 'docker compose logs --no-color agencia-0 agencia-1 agencia-2') $px | Where-Object { $_ -match '2PC_(INICIO|VOTO|DECISAO_COMMIT|COMMIT_APLICADO|CONCLUIDA)' } }
Marca 'repasse'
Consultar 4094 1
Transferir 1 0 10 | Out-Null
Bombear 1500
Marca 'repasse-fim'

# ===== 4. ABORT =====
Marca 'abort'
Consultar 4093 0
Transferir 0 1 999999 | Out-Null
Bombear 1200
Marca 'abort-saldo-fim'
Transferir 0 100 10 | Out-Null
Bombear 1000
Consultar 4093 0
Marca 'abort-fim'
Term 'logs-abort' 'docker compose logs --since 20s | Select-String "VOTO|ABORT"' { SoLinhas (Executar 'docker compose logs --no-color --since 20s agencia-0 agencia-1 agencia-2') '2PC_(VOTO|DECISAO_ABORT|ABORT_APLICADO)' }

# ===== 5. Failover =====
Marca 'failover'
Term 'stop2' 'docker compose stop agencia-2' { Executar 'docker compose stop agencia-2' }
Marca 'failover-espera'
for ($i = 0; $i -lt 30; $i++) { Bombear 1000; if ((Lider 4093) -eq 1) { break } }
Bombear 3500
Marca 'failover-lider1'
Transferir 0 1 15 | Out-Null
Bombear 1000
Transferir 0 2 15 | Out-Null
Bombear 1000
Consultar 4093 0
Marca 'failover-fim'
Term 'start2' 'docker compose start agencia-2' { Executar 'docker compose start agencia-2' }
Marca 'volta-espera'
for ($i = 0; $i -lt 120; $i++) { Bombear 1000; if ((Lider 4093) -eq 2 -and (Lider 4094) -eq 2) { break } }
Bombear 3500
Marca 'volta-lider2'
Transferir 0 2 15 | Out-Null
Bombear 1500
Marca 'volta-fim'

# ===== 6. Persistência =====
Marca 'persist'
Consultar 4093 0
Marca 'persist-antes'
Term 'rm' 'docker compose rm --stop --force agencia-0 agencia-1 agencia-2' { Executar 'docker compose rm --stop --force agencia-0 agencia-1 agencia-2' }
Term 'up' 'docker compose up -d agencia-0 agencia-1 agencia-2' { Executar 'docker compose up -d agencia-0 agencia-1 agencia-2' }
Marca 'persist-espera'
for ($i = 0; $i -lt 240; $i++) { Bombear 1000; if ((Lider 4093) -eq 2 -and (Lider 4094) -eq 2 -and (Lider 4095) -eq 2) { break } }
Bombear 3000
Marca 'persist-volta'
Consultar 4093 0
D "await __demo.type('#extrato-id','0'); await __demo.click('#extrato-button');"
Bombear 2500
Marca 'persist-fim'

# ===== 7. Bloqueio =====
Marca 'bloqueio'
Term 'arma' '$env:FALHA_2PC_2="coordenador-antes-de-decidir"; docker compose up -d agencia-2' {
    cmd.exe /c "docker compose exec -T agencia-2 sh -c `"rm -f /dados/falha-*`" 2>&1" | Out-Null
    $env:FALHA_2PC_2 = 'coordenador-antes-de-decidir'
    Executar 'docker compose up -d agencia-2'
}
Marca 'bloqueio-espera'
for ($i = 0; $i -lt 120; $i++) { Bombear 1000; if ((Lider 4093) -eq 2 -and (Lider 4094) -eq 2) { break } }
Bombear 2000
Marca 'bloqueio-pronto'
Consultar 4093 0
Transferir 0 1 50 | Out-Null
Marca 'bloqueio-503'
Term 'stop2b' 'docker compose stop agencia-2' { Executar 'docker compose stop agencia-2' }
Remove-Item Env:FALHA_2PC_2 -ErrorAction SilentlyContinue
Bombear 6000
Marca 'bloqueio-reserva'
Consultar 4093 0
Bombear 2500
Marca 'bloqueio-reserva-fim'
AbrirJson 'http://localhost:4093/saude' 'saude-degradado'
Marca 'bloqueio-saude-fim'
VoltarApp
Term 'logs-bloq' 'docker compose logs | Select-String "BLOQUEADA"' { SoLinhas (Executar 'docker compose logs --no-color --since 2m agencia-0 agencia-1') '2PC_BLOQUEADA' | Select-Object -Last 2 }
Term 'up2' 'docker compose up -d agencia-2   # sem a falha' { Executar 'docker compose up -d agencia-2' }
Marca 'bloqueio-espera2'
for ($i = 0; $i -lt 120; $i++) { Bombear 1000; try { if ((Conta 4093 0).reservado -eq 0 -and (Lider 4093) -eq 2) { break } } catch { } }
Bombear 2000
Marca 'bloqueio-volta'
Consultar 4093 0
Bombear 2000
Marca 'bloqueio-fim'
Term 'logs-presumido' 'docker compose logs | Select-String "PRESUMIDO|RESOLVIDA"' { SoLinhas (Executar 'docker compose logs --no-color --since 3m agencia-0 agencia-1 agencia-2') '2PC_(ABORTO_PRESUMIDO|RESOLVIDA_POR_CONSULTA)' | Select-Object -Last 3 }

# ===== 8. Nuvem =====
Marca 'nuvem'
$m = Transferir 0 1 20
$pxN = ([regex]::Match($m, 'txId ([0-9a-f]{8})')).Groups[1].Value
Bombear 4000
Marca 'nuvem-transf-fim' @{ tx = $pxN }
$txN = $null
for ($i = 0; $i -lt 30 -and -not $txN; $i++) {
    $ls = cmd.exe /c "docker compose exec -T localstack awslocal s3 ls s3://iceibank-comprovantes/comprovantes/ 2>nul"
    $l = $ls | Where-Object { $_ -match "($pxN[0-9a-f-]{28})\.json" } | Select-Object -First 1
    if ($l) { $txN = ([regex]::Match($l, "($pxN[0-9a-f-]{28})")).Groups[1].Value } else { Start-Sleep -Seconds 2 }
}
Term 's3' 'awslocal s3 ls s3://iceibank-comprovantes/comprovantes/' { cmd.exe /c "docker compose exec -T localstack awslocal s3 ls s3://iceibank-comprovantes/comprovantes/ 2>nul" | Select-Object -Last 4 }
AbrirJson "http://localhost:4566/restapis/$ApiId/dev/_user_request_/comprovantes/$txN" 'comprovante'
Marca 'nuvem-comprovante-fim'
VoltarApp
Term 'stopls' 'docker compose stop localstack' { Executar 'docker compose stop localstack' }
Marca 'nuvem-fora'
Consultar 4093 0
Transferir 0 1 10 | Out-Null
Bombear 1000
for ($i = 0; $i -lt 30; $i++) { try { if ((Invoke-RestMethod http://localhost:4095/saude).nuvem.ultimaPublicacao -eq 'FALHOU') { break } } catch { }; Bombear 1000 }
Marca 'nuvem-fora-fim'
AbrirJson 'http://localhost:4095/saude' 'saude-nuvem'
Marca 'nuvem-saude-fim'
VoltarApp
Term 'startls' 'docker compose start localstack; docker compose exec localstack sh /scripts/init.sh' {
    cmd.exe /c "docker compose start localstack 2>&1" | Out-Null
    for ($i = 0; $i -lt 90; $i++) { try { $s = Invoke-RestMethod http://localhost:4566/_localstack/health -TimeoutSec 2; if ($s.services.lambda) { break } } catch { }; Start-Sleep -Seconds 2 }
    cmd.exe /c "docker compose exec -T localstack sh /scripts/init.sh 2>nul" | Where-Object { $_ -match '^(Criando|Ligando|Expondo|API_ID|Pronto)' }
}
Marca 'nuvem-volta'
Consultar 4093 0
Transferir 0 1 5 | Out-Null
for ($i = 0; $i -lt 30; $i++) { try { if ((Invoke-RestMethod http://localhost:4095/saude).nuvem.ultimaPublicacao -eq 'OK') { break } } catch { }; Bombear 1000 }
Marca 'nuvem-volta-fim'
AbrirJson 'http://localhost:4095/saude' 'saude-ok'
Marca 'nuvem-fim'
VoltarApp

# ===== 9. Saúde e transacoes.js =====
Marca 'final'
Term 'ps-final' 'docker compose ps' { docker compose --profile nuvem ps --format "table {{.Service}}`t{{.Status}}" 2>&1 }
$rede = (docker network ls --format '{{.Name}}' | Where-Object { $_ -like '*icebank*default*' } | Select-Object -First 1)
Term 'transacoes' 'node agencia/transacoes.js 3' {
    docker run --rm --network $rede -v "$($Raiz):/repo" -w /repo -e AGENCIAS_URLS=http://agencia-0:4000,http://agencia-1:4001,http://agencia-2:4002 node:22-alpine node agencia/transacoes.js 3 2>&1
}
Marca 'fim'

# ---------------- encerra e compacta ----------------
Cdp 'Page.stopScreencast' | Out-Null
$ws.Dispose()
Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" | Where-Object { $_.CommandLine -match 'iceibank-edge-video' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
cmd.exe /c "docker rm -f iceibank-frontend 2>&1" | Out-Null
$zip = Join-Path $PSScriptRoot 'video-captura.zip'
Remove-Item $zip -Force -ErrorAction SilentlyContinue
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory($saida, $zip, [IO.Compression.CompressionLevel]::NoCompression, $false)
Write-Host ("Captura concluída: {0} quadros, {1:N0} MB." -f $script:seq, ((Get-Item $zip).Length / 1MB)) -ForegroundColor Green
