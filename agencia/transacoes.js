// Sprint 4 - Parte E: mostra, para cada agência, as transações 2PC que ela
// conhece e em que estado estão (rota interna GET /2pc/transacoes).
//
// Uso (PowerShell, na pasta do repositório, com as agências no docker compose):
//   node agencia/transacoes.js            -> resumo + as 3 transações mais recentes
//   node agencia/transacoes.js 5          -> as 5 mais recentes
//   node agencia/transacoes.js 7fab847c   -> só a transação com esse prefixo de txId
//
// O token interno vem de TOKEN_INTERNO ou, se não estiver definido, do arquivo .env.
// As URLs vêm de AGENCIAS_URLS (separadas por vírgula) ou são localhost:4000-4002.
// Não depende de nenhum pacote: usa o fetch do Node 18+.
import fs from 'fs';
import path from 'path';
import { fileURLToPath } from 'url';

const raiz = path.join(path.dirname(fileURLToPath(import.meta.url)), '..');

function tokenInterno() {
  if (process.env.TOKEN_INTERNO) return process.env.TOKEN_INTERNO;
  try {
    const linha = fs.readFileSync(path.join(raiz, '.env'), 'utf-8').split(/\r?\n/).find((l) => l.startsWith('TOKEN_INTERNO='));
    return linha ? linha.slice('TOKEN_INTERNO='.length).trim() : '';
  } catch {
    return '';
  }
}

const TOKEN = tokenInterno();
const URLS = (process.env.AGENCIAS_URLS || 'http://localhost:4000,http://localhost:4001,http://localhost:4002').split(',');
const argumento = process.argv[2] || '3';
const filtroTx = /^\d+$/.test(argumento) ? null : argumento;
const ultimas = filtroTx ? 0 : parseInt(argumento, 10);

const curto = (txId) => String(txId).slice(0, 8);
const contar = (lista, campo) =>
  Object.entries(lista.reduce((acc, x) => ({ ...acc, [x[campo]]: (acc[x[campo]] || 0) + 1 }), {}))
    .map(([estado, n]) => `${n} ${estado}`)
    .join(', ') || 'nenhuma';

// 1) consulta as 3 agências
const agencias = [];
for (const [id, url] of URLS.entries()) {
  try {
    const resp = await fetch(`${url}/2pc/transacoes`, {
      headers: { 'x-token-interno': TOKEN },
      signal: AbortSignal.timeout(2000),
    });
    if (!resp.ok) {
      agencias.push({ id, url, erro: `resposta ${resp.status} (token interno correto?)` });
      continue;
    }
    agencias.push({ id, url, ...(await resp.json()) });
  } catch {
    agencias.push({ id, url, erro: 'fora do ar' });
  }
}

// 2) escolhe quais transações detalhar: as N coordenações mais recentes (de
//    qualquer agência) + tudo que ainda não terminou
const todas = agencias.flatMap((a) => a.coordenacoes || []);
const recentes = new Set(
  [...todas].sort((x, y) => String(y.iniciadaEm).localeCompare(String(x.iniciadaEm))).slice(0, ultimas).map((c) => c.txId)
);
const emAberto = (estado) => ['PREPARANDO', 'DECIDIDA', 'PREPARADO'].includes(estado);
const mostrar = (txId, estado) => (filtroTx ? String(txId).startsWith(filtroTx) : recentes.has(txId) || emAberto(estado));

// 3) imprime
for (const a of agencias) {
  console.log(`\n=== Agência ${a.id} (${a.url}) ===`);
  if (a.erro) {
    console.log(`  ${a.erro}`);
    continue;
  }
  console.log(`  resumo: coordenações [${contar(a.coordenacoes, 'estado')}]  |  participações [${contar(a.participacoes, 'estado')}]  |  vetor ${JSON.stringify(a.vetor)}`);
  for (const c of a.coordenacoes.filter((c) => mostrar(c.txId, c.estado))) {
    const votos = c.participantes.map((p) => `Ag${p.agencia}:${p.operacao.tipo}=${p.voto ?? '-'}${p.confirmou ? '(ok)' : ''}`).join(' ');
    console.log(`  [coordenador]  ${curto(c.txId)}  estado=${c.estado.padEnd(10)} decisao=${String(c.decisao).padEnd(6)} ${votos}`);
  }
  for (const p of a.participacoes.filter((p) => mostrar(p.txId, p.estado))) {
    console.log(`  [participante] ${curto(p.txId)}  ${p.operacao.tipo.padEnd(7)} conta ${p.operacao.idConta} valor ${p.operacao.valor}  estado=${p.estado}  coordenador=${p.coordenador}${p.motivo ? `  (${p.motivo})` : ''}`);
  }
  if (a.coordenacoes.length + a.participacoes.length === 0) console.log('  (nenhuma transação)');
}
