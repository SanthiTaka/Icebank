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
  desenharParticao();
}

function mostrarLogin() {
  loginSection.hidden = false;
  bankSection.hidden = true;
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

/** Carimbo de Lamport da última transação da conta. */
function ultimoLamport(conta) {
  const transacoes = conta.transacoes || [];
  if (transacoes.length === 0) return null;
  return transacoes[transacoes.length - 1].timestampLamport;
}

function desenharCartao(conta, animar = false) {
  const agencia = conta.id % 3;
  const lamport = ultimoLamport(conta);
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
    <div class="saldo-valor${animar ? " atualizado" : ""}">${real(conta.saldo)}</div>
    <div class="saldo-rodape">
      <span>Conta ${conta.id} % 3 = ${agencia}, então mora na Agência ${agencia}</span>
      ${
        lamport === null || lamport === undefined
          ? ""
          : `<span class="vetor">Lamport <span class="cubo destaque">${lamport}</span></span>`
      }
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
  desenharParticao(conta.id);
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
          (remota ? ` (Agência ${idOrigem % 3} chamou a Agência ${idDestino % 3} por REST).` : "."),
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
      desenharParticao(conta.id);
    } catch (erro) {
      mostrarMensagem(criarContaResultado, erro.message);
    }
  });
});

// =====================================================
// Extrato (funcionalidade adicional do Sprint 1,
// com o carimbo do relógio de Lamport)
// =====================================================

const extratoButton = document.getElementById("extrato-button");
const extratoResultado = document.getElementById("extrato-resultado");

const NOMES_TIPO = {
  CRIAR_CONTA: "Abertura da conta",
  DEPOSITO: "Depósito",
  SAQUE: "Saque",
  TRANSFERENCIA_LOCAL_DEBITO: "Transferência enviada",
  TRANSFERENCIA_LOCAL_CREDITO: "Transferência recebida",
  TRANSFERENCIA_INTERAGENCIA_ENVIADA: "Transferência enviada para outra agência",
  TRANSFERENCIA_INTERAGENCIA_RECEBIDA: "Transferência recebida de outra agência",
};

const TIPOS_SAIDA = ["SAQUE", "TRANSFERENCIA_LOCAL_DEBITO", "TRANSFERENCIA_INTERAGENCIA_ENVIADA"];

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
              <span class="lancamento-meta">${horaCurta(t.dataHora)}, Lamport ${escaparHtml(t.timestampLamport)}</span>
              <span class="lancamento-meta">saldo ${real(t.saldoApos)}</span>
            </li>`;
        })
        .join("");

      extratoResultado.innerHTML = `
        <div class="extrato-resumo">
          <strong>Conta ${dados.idConta}, ${escaparHtml(dados.titular)}</strong>
          <span>Saldo ${real(dados.saldoAtual)}, relógio da Agência ${escaparHtml(dados.agencia)} em ${escaparHtml(dados.timestampLamport)}</span>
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
// Particionamento: mapa das 3 agências (sem chamadas à API,
// para não mexer no relógio de Lamport)
// =====================================================

const clusterEl = document.getElementById("cluster");
const particaoTexto = document.getElementById("particao-texto");

function desenharParticao(idConta = contaAberta?.id) {
  const entrada = PORTAS.indexOf(Number(agenciaSelect.value));
  const dona = idConta === undefined || idConta === null ? null : Number(idConta) % 3;

  clusterEl.innerHTML = PORTAS.map((porta, i) => {
    const exemplos = [i, i + 3, i + 6].join(", ");
    const classes = ["no"];
    if (i === entrada) classes.push("lider");
    const papel =
      i === entrada && i === dona
        ? "atendendo, dona da conta"
        : i === entrada
          ? "atendendo"
          : i === dona
            ? "dona da conta"
            : `porta ${porta}`;
    return `<div class="${classes.join(" ")}${i === dona ? " dona" : ""}"><div class="no-circulo">${i}</div><strong>Agência ${i}</strong><span>contas ${exemplos}...</span><span>${papel}</span></div>`;
  }).join("");

  if (dona === null) {
    particaoTexto.textContent =
      "A agência escolhida no topo atende os pedidos. Ela só mexe nas contas dela.";
  } else if (dona === entrada) {
    particaoTexto.textContent = `A conta ${idConta} é da Agência ${dona}, a mesma que está atendendo.`;
  } else {
    particaoTexto.textContent = `A conta ${idConta} é da Agência ${dona}. Para mexer nela, troque o topo para a Agência ${dona}.`;
  }
}

agenciaSelect.addEventListener("change", () => desenharParticao());

if (obterToken()) {
  mostrarBanco();
}
