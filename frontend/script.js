const loginSection = document.getElementById("login-section");
const bankSection = document.getElementById("bank-section");

const loginForm = document.getElementById("login-form");
const loginMensagem = document.getElementById("login-mensagem");

const logoutButton = document.getElementById("logout-button");
const agenciaSelect = document.getElementById("agencia");

const TOKEN_KEY = "iceibank_token";
const PORTAS = [4093, 4094, 4095];

// conta mostrada no cartão de saldo (para atualizar depois das operações)
let contaAberta = null;

// =====================================================
// Utilidades
// =====================================================

function obterToken() {
  return localStorage.getItem(TOKEN_KEY);
}

function obterUrlBase() {
  return `http://localhost:${agenciaSelect.value}`;
}

function mostrarBanco() {
  loginSection.hidden = true;
  bankSection.hidden = false;
  iniciarMonitorLideranca();
}

function mostrarLogin() {
  loginSection.hidden = false;
  bankSection.hidden = true;
  pararMonitorLideranca();
}

/** Mensagem de retorno: tipo "ok", "falha" ou "info". */
function mostrarMensagem(elemento, mensagem, sucesso = false, tipo = null) {
  elemento.className = `retorno ${tipo || (sucesso ? "ok" : "falha")}`;
  elemento.textContent = mensagem;
}

function escaparHtml(texto) {
  return String(texto ?? "").replace(
    /[&<>"']/g,
    (c) =>
      ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c],
  );
}

const formatoReal = new Intl.NumberFormat("pt-BR", {
  style: "currency",
  currency: "BRL",
});

function real(valor) {
  return formatoReal.format(Number(valor));
}

function horaCurta(data) {
  return new Date(data).toLocaleTimeString("pt-BR");
}

/** Desabilita o botão enquanto a requisição está em andamento. */
async function comBotao(botao, acao) {
  botao.disabled = true;
  try {
    await acao();
  } finally {
    botao.disabled = false;
  }
}

async function fazerRequisicao(url, opcoes = {}) {
  const token = obterToken();

  const headers = {
    ...(opcoes.headers || {}),
  };

  if (token) {
    headers["Authorization"] = `Bearer ${token}`;
  }

  if (opcoes.body) {
    headers["Content-Type"] = "application/json";
  }

  let resposta;
  try {
    resposta = await fetch(url, { ...opcoes, headers });
  } catch {
    throw new Error(
      `A agência da porta ${new URL(url).port} não respondeu. Ela está rodando?`,
    );
  }

  let dados = null;

  try {
    dados = await resposta.json();
  } catch {
    dados = null;
  }

  if (resposta.status === 401) {
    localStorage.removeItem(TOKEN_KEY);
    mostrarLogin();

    mostrarMensagem(
      loginMensagem,
      "Sessão expirada ou token inválido. Faça login novamente.",
    );

    throw new Error("Sessão expirada ou token inválido.");
  }

  if (!resposta.ok) {
    const mensagem =
      dados?.erro ||
      dados?.message ||
      `Erro na operação. Código HTTP: ${resposta.status}`;

    throw new Error(mensagem);
  }

  return dados;
}

// =====================================================
// Login / logout
// =====================================================

loginForm.addEventListener("submit", async (event) => {
  event.preventDefault();

  const usuario = document.getElementById("usuario").value;
  const senha = document.getElementById("senha").value;
  const botao = loginForm.querySelector("button[type=submit]");

  await comBotao(botao, async () => {
    try {
      const resposta = await fetch(`${obterUrlBase()}/auth/login`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ usuario: usuario, senha: senha }),
      });

      let dados = null;
      try {
        dados = await resposta.json();
      } catch {
        dados = null;
      }

      if (!resposta.ok) {
        mostrarMensagem(
          loginMensagem,
          dados?.erro || "Usuário ou senha inválidos.",
        );
        return;
      }

      localStorage.setItem(TOKEN_KEY, dados.token);
      loginMensagem.textContent = "";
      loginMensagem.className = "retorno";
      mostrarBanco();
    } catch (erro) {
      mostrarMensagem(
        loginMensagem,
        "Não foi possível conectar à agência. Verifique se as agências estão rodando.",
      );
      console.error(erro);
    }
  });
});

logoutButton.addEventListener("click", () => {
  localStorage.removeItem(TOKEN_KEY);
  mostrarLogin();
  loginMensagem.textContent = "";
  loginMensagem.className = "retorno";
});

// =====================================================
// Abas de operação
// =====================================================

const abas = document.querySelectorAll(".aba");
const paineis = document.querySelectorAll("[data-painel]");

abas.forEach((aba) => {
  aba.addEventListener("click", () => {
    abas.forEach((a) => {
      const ativa = a === aba;
      a.classList.toggle("ativa", ativa);
      a.setAttribute("aria-selected", String(ativa));
    });
    paineis.forEach((p) => {
      p.hidden = p.dataset.painel !== aba.dataset.aba;
    });
  });
});

/** Pré-preenche os campos de conta com a conta aberta no cartão. */
function preencherContaNosFormularios(id) {
  for (const campo of ["deposito-id", "saque-id", "transferencia-origem", "extrato-id"]) {
    const input = document.getElementById(campo);
    if (!input.value) input.value = id;
  }
}

// =====================================================
// Cartão de saldo
// =====================================================

const contaResultado = document.getElementById("conta-resultado");
const facetasCartao = contaResultado.querySelector(".facetas").outerHTML;

function desenharVetor(vetor, destaque) {
  if (!Array.isArray(vetor)) return "";
  return vetor
    .map(
      (v, i) =>
        `<span class="cubo${i === destaque ? " destaque" : ""}" title="Agência ${i}">${v}</span>`,
    )
    .join("");
}

function desenharCartao(conta, animar = false) {
  const agencia = conta.agencia ?? conta.id % 3;
  contaResultado.innerHTML = `
    ${facetasCartao}
    <div class="saldo-cabecalho">
      <div>
        <div class="saldo-titular">${escaparHtml(conta.titular)}</div>
        <div class="saldo-conta">Conta ${conta.id}</div>
      </div>
      <span class="saldo-agencia">Agência ${agencia}</span>
    </div>
    <div class="saldo-rotulo">Saldo disponível</div>
    <div class="saldo-valor${animar ? " atualizado" : ""}">${real(conta.disponivel ?? conta.saldo)}</div>
    ${conta.reservado > 0
      ? `<div class="saldo-reserva">${real(conta.reservado)} reservado por uma transferência em andamento (2PC) · saldo total ${real(conta.saldo)}</div>`
      : ""}
    <div class="saldo-rodape">
      <span>Relógio vetorial da agência</span>
      <span class="vetor">${desenharVetor(conta.vetorAtual, agencia)}</span>
    </div>
  `;
}

async function abrirConta(id, animar = false) {
  const conta = await fazerRequisicao(`${obterUrlBase()}/contas/${id}`, {
    method: "GET",
  });
  const mudou = animar || (contaAberta?.id === conta.id && contaAberta.saldo !== conta.saldo);
  contaAberta = conta;
  desenharCartao(conta, mudou);
  preencherContaNosFormularios(conta.id);
  return conta;
}

/** Depois de uma operação, atualiza o cartão se a conta afetada está aberta. */
async function atualizarCartaoSe(...ids) {
  if (!contaAberta) return;
  if (!ids.map(Number).includes(Number(contaAberta.id))) return;
  try {
    await abrirConta(contaAberta.id, true);
  } catch {
    // a conta pode estar em outra agência; o cartão continua como estava
  }
}

const consultaButton = document.getElementById("consulta-button");
const consultaId = document.getElementById("consulta-id");

async function consultar() {
  const id = consultaId.value;

  if (!id) {
    consultaId.focus();
    return;
  }

  await comBotao(consultaButton, async () => {
    try {
      await abrirConta(id, true);
    } catch (erro) {
      contaAberta = null;
      contaResultado.innerHTML = `
        ${facetasCartao}
        <div class="saldo-vazio">
          <strong>Não foi possível abrir a conta ${escaparHtml(id)}</strong>
          <span>${escaparHtml(erro.message)}</span>
        </div>
      `;
    }
  });
}

consultaButton.addEventListener("click", consultar);
consultaId.addEventListener("keydown", (e) => {
  if (e.key === "Enter") consultar();
});

// =====================================================
// Depósito
// =====================================================

const depositoButton = document.getElementById("deposito-button");
const depositoResultado = document.getElementById("deposito-resultado");

depositoButton.addEventListener("click", async () => {
  const id = document.getElementById("deposito-id").value;
  const valor = Number(document.getElementById("deposito-valor").value);

  if (!id) {
    mostrarMensagem(depositoResultado, "Informe o número da conta.");
    return;
  }

  if (!valor || valor <= 0) {
    mostrarMensagem(depositoResultado, "Informe um valor de depósito maior que zero.");
    return;
  }

  mostrarMensagem(depositoResultado, "Processando...", false, "info");

  await comBotao(depositoButton, async () => {
    try {
      const conta = await fazerRequisicao(
        `${obterUrlBase()}/contas/${id}/deposito`,
        { method: "POST", body: JSON.stringify({ valor: valor }) },
      );

      mostrarMensagem(
        depositoResultado,
        `Depósito de ${real(valor)} feito na conta ${conta.id}. Novo saldo: ${real(conta.saldo)}.`,
        true,
      );
      document.getElementById("deposito-valor").value = "";
      await atualizarCartaoSe(conta.id);
    } catch (erro) {
      mostrarMensagem(depositoResultado, erro.message);
    }
  });
});

// =====================================================
// Saque
// =====================================================

const saqueButton = document.getElementById("saque-button");
const saqueResultado = document.getElementById("saque-resultado");

saqueButton.addEventListener("click", async () => {
  const id = document.getElementById("saque-id").value;
  const valor = Number(document.getElementById("saque-valor").value);

  if (!id) {
    mostrarMensagem(saqueResultado, "Informe o número da conta.");
    return;
  }

  if (!valor || valor <= 0) {
    mostrarMensagem(saqueResultado, "Informe um valor de saque maior que zero.");
    return;
  }

  await comBotao(saqueButton, async () => {
    try {
      const conta = await fazerRequisicao(
        `${obterUrlBase()}/contas/${id}/saque`,
        { method: "POST", body: JSON.stringify({ valor: valor }) },
      );

      mostrarMensagem(
        saqueResultado,
        `Saque de ${real(valor)} feito na conta ${conta.id}. Novo saldo: ${real(conta.saldo)}.`,
        true,
      );
      document.getElementById("saque-valor").value = "";
      await atualizarCartaoSe(conta.id);
    } catch (erro) {
      if (erro.message.includes("Código HTTP: 400")) {
        mostrarMensagem(saqueResultado, "Saldo insuficiente ou valor inválido.");
      } else {
        mostrarMensagem(saqueResultado, erro.message);
      }
    }
  });
});

// =====================================================
// Transferência
// =====================================================

const transferenciaButton = document.getElementById("transferencia-button");
const transferenciaResultado = document.getElementById("transferencia-resultado");

transferenciaButton.addEventListener("click", async () => {
  const origemTexto = document.getElementById("transferencia-origem").value;
  const destinoTexto = document.getElementById("transferencia-destino").value;
  const idOrigem = Number(origemTexto);
  const idDestino = Number(destinoTexto);
  const valor = Number(document.getElementById("transferencia-valor").value);

  if (!origemTexto || !destinoTexto) {
    mostrarMensagem(transferenciaResultado, "Informe as contas de origem e destino.");
    return;
  }

  if (idOrigem === idDestino) {
    mostrarMensagem(
      transferenciaResultado,
      "A conta de origem e a de destino precisam ser diferentes.",
    );
    return;
  }

  if (!valor || valor <= 0) {
    mostrarMensagem(transferenciaResultado, "Informe um valor de transferência maior que zero.");
    return;
  }

  await comBotao(transferenciaButton, async () => {
    try {
      const resultado = await fazerRequisicao(`${obterUrlBase()}/transferencias`, {
        method: "POST",
        body: JSON.stringify({ idOrigem: idOrigem, idDestino: idDestino, valor: valor }),
      });

      const remota = idOrigem % 3 !== idDestino % 3;
      mostrarMensagem(
        transferenciaResultado,
        `${resultado.mensagem} ${real(valor)} da conta ${idOrigem} para a ${idDestino}` +
          (remota ? ` (Agência ${idOrigem % 3} para Agência ${idDestino % 3}).` : ".") +
          (resultado.txId ? ` Coordenada pela Agência ${resultado.coordenador} (2PC, txId ${String(resultado.txId).slice(0, 8)}).` : ""),
        true,
      );

      document.getElementById("transferencia-destino").value = "";
      document.getElementById("transferencia-valor").value = "";
      await atualizarCartaoSe(idOrigem, idDestino);
    } catch (erro) {
      mostrarMensagem(transferenciaResultado, erro.message);
    }
  });
});

// =====================================================
// Criar conta
// =====================================================

const criarContaButton = document.getElementById("criar-conta-button");
const criarContaResultado = document.getElementById("criar-conta-resultado");

criarContaButton.addEventListener("click", async () => {
  const titular = document.getElementById("criar-titular").value.trim();
  const saldo = Number(document.getElementById("criar-saldo").value);

  if (!titular) {
    mostrarMensagem(criarContaResultado, "Informe o nome do titular.");
    return;
  }

  if (isNaN(saldo) || saldo < 0) {
    mostrarMensagem(criarContaResultado, "Informe um saldo inicial válido.");
    return;
  }

  await comBotao(criarContaButton, async () => {
    try {
      const conta = await fazerRequisicao(`${obterUrlBase()}/contas`, {
        method: "POST",
        body: JSON.stringify({ titular: titular, saldo: saldo }),
      });

      mostrarMensagem(
        criarContaResultado,
        `Conta ${conta.id} criada para ${conta.titular} com ${real(conta.saldo)}.`,
        true,
      );
      document.getElementById("criar-titular").value = "";
      document.getElementById("criar-saldo").value = "";

      consultaId.value = conta.id;
      contaAberta = conta;
      desenharCartao(conta, true);
      preencherContaNosFormularios(conta.id);
    } catch (erro) {
      mostrarMensagem(criarContaResultado, erro.message);
    }
  });
});

// =====================================================
// Extrato (funcionalidade adicional do Sprint 1,
// com o carimbo do relógio vetorial)
// =====================================================

const extratoButton = document.getElementById("extrato-button");
const extratoResultado = document.getElementById("extrato-resultado");

const NOMES_TIPO = {
  CRIAR_CONTA: "Abertura da conta",
  DEPOSITO: "Depósito",
  DEPOSITO_OFFLINE: "Depósito sincronizado",
  SAQUE: "Saque",
  SAQUE_OFFLINE: "Saque sincronizado",
  TRANSFERENCIA_DEBITO: "Transferência enviada",
  TRANSFERENCIA_CREDITO: "Transferência recebida",
  TRANSFERENCIA_CREDITO_REMOTO: "Transferência recebida de outra agência",
};

const TIPOS_SAIDA = ["SAQUE", "SAQUE_OFFLINE", "TRANSFERENCIA_DEBITO"];

extratoButton.addEventListener("click", async () => {
  const id = document.getElementById("extrato-id").value;

  if (!id) {
    extratoResultado.innerHTML = `<p class="retorno falha">Informe o número da conta.</p>`;
    return;
  }

  await comBotao(extratoButton, async () => {
    try {
      const dados = await fazerRequisicao(`${obterUrlBase()}/contas/${id}/extrato`, {
        method: "GET",
      });

      const transacoes = [...(dados.transacoes || [])].reverse();

      const itens = transacoes
        .map((t) => {
          const saida = TIPOS_SAIDA.includes(t.tipo);
          return `
            <li class="lancamento">
              <span class="lancamento-tipo">${escaparHtml(NOMES_TIPO[t.tipo] || t.tipo)}</span>
              <span class="lancamento-valor${saida ? "" : " credito"}">${saida ? "−" : "+"}${real(t.valor)}</span>
              <span class="lancamento-meta">${horaCurta(t.dataHora)}, vetor ${escaparHtml(JSON.stringify(t.timestampVetorial))}</span>
              <span class="lancamento-meta">saldo ${real(t.saldoApos)}</span>
            </li>`;
        })
        .join("");

      extratoResultado.innerHTML = `
        <div class="extrato-resumo">
          <strong>Conta ${dados.idConta}, ${escaparHtml(dados.titular)}</strong>
          <span>Saldo ${real(dados.saldoAtual)}, vetor atual ${escaparHtml(JSON.stringify(dados.vetorAtual))}</span>
        </div>
        ${
          itens
            ? `<ul class="lancamentos">${itens}</ul>`
            : `<p class="dica">Nenhuma transação registrada.</p>`
        }
      `;
    } catch (erro) {
      extratoResultado.innerHTML = `<p class="retorno falha">${escaparHtml(erro.message)}</p>`;
    }
  });
});

// =====================================================
// Liderança (Sprint 3): consulta /bully/status das 3 agências
// =====================================================

const clusterEl = document.getElementById("cluster");
const liderTitulo = document.getElementById("lider-titulo");
const liderAtivas = document.getElementById("lider-ativas");
const liderAtualizado = document.getElementById("lider-atualizado");
const historicoResumo = document.getElementById("historico-resumo");
const historicoLista = document.getElementById("historico-lista");

let monitorLideranca = null;

async function lerStatus(porta) {
  const controle = new AbortController();
  const limite = setTimeout(() => controle.abort(), 2000);
  try {
    const resposta = await fetch(`http://localhost:${porta}/bully/status`, {
      signal: controle.signal,
    });
    if (!resposta.ok) return null;
    return await resposta.json();
  } catch {
    return null;
  } finally {
    clearTimeout(limite);
  }
}

async function atualizarLideranca() {
  const status = await Promise.all(PORTAS.map(lerStatus));
  const ativas = status.filter(Boolean);

  // líder: a que a maioria das agências no ar informa
  const votos = {};
  for (const s of ativas) {
    if (s.liderAtual !== null && s.liderAtual !== undefined) {
      votos[s.liderAtual] = (votos[s.liderAtual] || 0) + 1;
    }
  }
  const lider = Object.keys(votos).sort((a, b) => votos[b] - votos[a])[0];
  const emEleicao = ativas.some((s) => s.eleicaoEmAndamento);

  if (ativas.length === 0) {
    liderTitulo.textContent = "Nenhuma agência respondeu";
  } else if (lider === undefined || emEleicao) {
    liderTitulo.textContent = "Eleição em andamento";
  } else {
    liderTitulo.textContent = `Líder: Agência ${lider}`;
  }
  liderAtivas.textContent = `${ativas.length}/3 no ar`;
  liderAtualizado.textContent = `Atualizado às ${horaCurta(Date.now())}, nova consulta a cada 3 s.`;

  clusterEl.innerHTML = status
    .map((s, i) => {
      if (!s) {
        return `<div class="no fora"><div class="no-circulo">${i}</div><strong>Agência ${i}</strong><span>fora do ar</span></div>`;
      }
      const ehLider = String(i) === lider;
      const visao = ehLider
        ? "líder"
        : s.liderAtual === null || s.liderAtual === undefined
          ? "sem líder"
          : `vê líder: ${s.liderAtual}`;
      return `<div class="no${ehLider ? " lider" : ""}"><div class="no-circulo">${i}</div><strong>Agência ${i}</strong><span>${visao}</span></div>`;
    })
    .join("");

  // histórico da agência que está atendendo (ou da primeira no ar)
  const indiceEntrada = PORTAS.indexOf(Number(agenciaSelect.value));
  const fonte = status[indiceEntrada] ? indiceEntrada : status.findIndex(Boolean);
  const historico = fonte >= 0 ? status[fonte].historicoLideres || [] : [];

  historicoResumo.textContent = `Histórico de lideranças (${historico.length})`;
  historicoLista.innerHTML = historico.length
    ? historico
        .map((t) => {
          const de = t.de === null || t.de === undefined ? "sem líder" : `Agência ${t.de}`;
          const para = t.para === null || t.para === undefined ? "sem líder" : `Agência ${t.para}`;
          return `<li><span>${de} para ${para}</span><time>${horaCurta(t.horario)}</time></li>`;
        })
        .join("") + `<li class="dica">Trocas vistas pela Agência ${fonte}.</li>`
    : `<li>Nenhuma troca registrada ainda.</li>`;
}

function iniciarMonitorLideranca() {
  if (monitorLideranca) return;
  atualizarLideranca();
  monitorLideranca = setInterval(atualizarLideranca, 3000);
}

function pararMonitorLideranca() {
  clearInterval(monitorLideranca);
  monitorLideranca = null;
}

if (obterToken()) {
  mostrarBanco();
}
