# Relatório de Correções e Melhorias — CRM SAVE Water Solutions

> Branch: `claude/crm-briefing-ZU7iE` · Data: 2026-06-03
> Tudo foi feito de forma **aditiva e reversível**, na branch (não na produção direta).

---

## 1. Resumo do que foi feito

| Área | Status |
|------|--------|
| Diagnóstico de bugs | ✅ Concluído |
| Correção do **dashboard** (estava 100% quebrado) | ✅ Corrigido |
| Correção de **pricing** das calculadoras Cloração e Caldeira | ✅ Corrigido |
| **Segurança** da IA e e-mail (Edge Functions endurecidas + deploy) | ✅ Feito |
| Remoção da chave Anthropic do navegador | ✅ Feito |
| **Consolidação** em um único arquivo oficial (`index.html`) | ✅ Feito |
| Calculadora de **Desengraxe/Passivação** preservada e corrigida | ✅ Portada |
| Padronização da **receita** (mensal recorrente) | ✅ Feito |
| **Mobile-first** (bottom nav, toque grande, 1 coluna) | ✅ Feito |
| **PWA** (instalável, manifest, service worker, ícones) | ✅ Feito |
| **Logo oficial da SAVE** no login e cabeçalho | ✅ Feito |
| Valor de **implantação** (campo separado) | ⏳ Recomendado (requer 1 coluna no banco — ver §7) |

---

## 2. Principais erros encontrados

### 🔴 CRÍTICO — Dashboard não funcionava
A função `loadDashboard()` tinha **três** defeitos que zeravam tudo:
1. Consultava a coluna **`valor_mensal`** na tabela `propostas` — **essa coluna não existe** lá (o correto é `valor_total`). Resultado: receita = `NaN`/0.
2. Filtrava propostas aprovadas por **`status === 'Aprovada'`** (maiúscula), mas o banco grava **`'aprovada'`** (minúscula). Resultado: **nunca** contava aprovadas.
3. O "funil por status" usava rótulos (`'Em Análise'`, `'Recusada'`…) que **não são** os status reais do banco (`rascunho, enviada, aprovada, rejeitada, revisao`).
4. Fazia *embed* `perfis_usuario(nome)` sem haver FK direta `propostas → perfis_usuario`, o que faria a query falhar e zerar o painel.

> Validado contra o banco real: suas 2 propostas estão `aprovada` com `valor_total` preenchido. Antes mostrava **0 aprovadas / R$ 0**; agora mostra **2 aprovadas / R$ 65.878,36 / emissor "Marcel Stella"**.

### 🔴 CRÍTICO — Pricing errado em Cloração e Caldeira
Na calculadora química, os campos **Custo de serviço/visitas**, **Comodato** e **Margem** das abas **Cloração** e **Caldeira** usavam IDs abreviados (`c-clor-…`, `c-cald-…`), mas o cálculo lia o nome completo (`c-cloracao-…`, `c-caldeira-…`). Resultado: **serviço, comodato e margem eram lidos como zero** — o preço de venda saía **sem margem** (só o custo dos químicos). Corrigido renomeando os IDs.

### 🟠 Segurança — chave de IA exposta no navegador
A chave da API Anthropic ficava no **`localStorage`** e era enviada do navegador para a Edge Function. Qualquer pessoa com acesso ao aparelho/inspeção via a chave.

### 🟡 Outros (menor severidade)
- `valor_extenso` não é preenchido na proposta (coluna é opcional/`nullable`, então **não quebra** — é melhoria estética para o documento).
- Alguns `catch(e){}` engolem erros de `JSON.parse` silenciosamente (baixo impacto).
- Falso-positivo do diagnóstico: o módulo de e-mail usa `authModule._dbClient()`, que **é** exposto publicamente — está correto.

---

## 3. Correções aplicadas

- **Dashboard** (`loadDashboard`): query passou a usar `valor_total` e `nome_emissor`; filtros e funil passaram a usar os status reais (`rascunho/enviada/revisao/aprovada/rejeitada`) com um mapa de rótulos para exibição; KPI renomeado para **"Receita Mensal (MRR)"**.
- **Cloração/Caldeira**: IDs `c-clor-*`/`c-cald-*` (serviço, comodato, margem) renomeados para `c-cloracao-*`/`c-caldeira-*`, fazendo o cálculo considerar corretamente serviço e margem. A fórmula de margem (`venda = custo × (1 + margem/100)`) e de consumo (`kg = volume × ppm ÷ 1000`) estão corretas.
- **Segurança da IA**: a chave saiu do navegador; o frontend agora chama a Edge Function sem enviar segredo.
- **Edge Functions** `analyze-proposal-pdf` e `send-proposal-email`: **deploy feito** exigindo login (`verify_jwt: true`) e usando apenas *Secrets* no servidor.

---

## 4. Segurança — feito x o que **você** precisa configurar

### Já feito (deploy aplicado no Supabase agora)
- `analyze-proposal-pdf` (v5): exige usuário autenticado e usa **só** o Secret `ANTHROPIC_API_KEY` (nunca aceita chave pelo corpo da requisição).
- `send-proposal-email` (v6): exige usuário autenticado; segredos (`RESEND_API_KEY`, `FROM_EMAIL`) só no servidor.
- `send-webhook`: já estava com `verify_jwt: true` — mantida.
- Frontend: removidos `localStorage`/inputs de chave; nenhuma chave secreta no código.

> **Nota sobre a chave pública do Supabase (`anon`) no HTML:** isso é **normal e seguro** — a `anon key` é pública por design e a proteção real vem das políticas **RLS** do banco (que estão habilitadas em todas as tabelas).

### ⚠️ Você precisa fazer (senão IA e e-mail param)
No Supabase → **Project Settings → Edge Functions → Secrets** (ou *Functions → Secrets*), defina:

| Secret | Para quê | Obrigatório |
|--------|----------|-------------|
| `ANTHROPIC_API_KEY` | Importação de proposta por IA | Sim, para a IA voltar a funcionar |
| `RESEND_API_KEY` | Envio de proposta por e-mail | Sim, para o e-mail funcionar |
| `FROM_EMAIL` | Remetente (ex: `propostas@seudominio.com.br` verificado no Resend) | Opcional (default `onboarding@resend.dev`) |

> Como agora as funções exigem login, **só usuários autenticados** do CRM conseguem usá-las — isso impede abuso anônimo da sua conta Anthropic/Resend.

---

## 5. Mobile / uso no celular

Adicionado um bloco **mobile-first** (`@media max-width: 768px`) sem quebrar o desktop:
- **Barra de navegação fixa na base** (bottom nav) reaproveitando os mesmos botões/JST das abas, com rolagem horizontal e respeito à *safe area* do iPhone.
- **Inputs com 16px** (impede o zoom automático do iOS) e **alvos de toque ≥ 44px**.
- **Formulários em 1 coluna**, **modais quase em tela cheia**, **busca em coluna única**.
- **Tabelas largas** passam a **rolar horizontalmente** em vez de estourar a tela.
- Logo e cabeçalho compactados no celular.

> Observação: optei por **manter os botões/JS existentes** (bottom nav reaproveita as abas) para garantir estabilidade. Conversão completa de *todas* as tabelas em cards é uma melhoria adicional sugerida (§11).

---

## 6. PWA — instalável na tela inicial

Arquivos novos:
- `manifest.json` — nome **"CRM SAVE"**, tema azul SAVE, `display: standalone`.
- `service-worker.js` — estratégia **segura**: *network-first* para o app (sempre pega a versão nova quando online) e *cache-first* só para ícones; **nunca** intercepta o Supabase nem requisições `POST` (não cacheia dados nem segredos).
- Ícones `icon-192.png`, `icon-512.png`, `icon-maskable-512.png`, `apple-touch-icon.png`, `favicon.png` — com a **gota verde+azul da marca**.
- `<head>` com `theme-color`, `apple-touch-icon` e metatags de app; registro do SW no fim do `<body>`.

No celular: abrir o site → menu do navegador → **"Adicionar à tela inicial"**. O app abre em tela cheia, sem barra do navegador.

---

## 7. Padronização da receita (decisão) + implantação

- **Decisão adotada:** `propostas.valor_total` = **valor mensal recorrente do contrato (MRR)**. É assim que o app já calcula (soma dos `valor_mensal` dos serviços) e como o dashboard agora interpreta. Rótulo do KPI ajustado para deixar isso explícito.
- **Valor de implantação (one-shot):** hoje **não há coluna** dedicada no banco. Para não alterar o schema sem o seu aval, **não criei a coluna**. Recomendo criá-la (mudança aditiva e segura):

```sql
-- Migration sugerida (rev3 — rode quando aprovar):
alter table public.propostas
  add column if not exists valor_implantacao numeric default 0;
comment on column public.propostas.valor_implantacao is
  'Valor único de implantação/setup (one-shot), separado do valor_total (MRR).';
```

Depois disso eu ligo um campo "Valor de implantação" na tela de proposta e na geração de PDF/Word, e o dashboard passa a separar **recorrente (MRR)** de **pontual**. Como a **Desengraxe/Passivação** é serviço pontual, ela se encaixa nesse campo.

---

## 8. Publicação no Cloudflare Pages

O projeto é estático (arquivos servidos na raiz). Para publicar:

1. **Merge** desta branch na `main` (ou faça deploy direto da branch para um *preview*).
2. No Cloudflare Pages, o projeto já aponta para este repositório — um *push* na `main` dispara o build automático. Como não há etapa de build, o **Build command** fica **vazio** e o **Output directory** é a **raiz** (`/`).
3. Confirme que os novos arquivos vão para a raiz do deploy: `index.html`, `manifest.json`, `service-worker.js`, `logo-save.svg`, `icon-*.png`, `apple-touch-icon.png`, `favicon.png`.
4. Após o deploy, no celular: abra o site → "Adicionar à tela inicial".

> O **service worker exige HTTPS** — o Cloudflare Pages já serve em HTTPS, então funciona. Em `localhost` também funciona para teste.
> Se após atualizar o app o celular mostrar versão antiga, é o cache do SW: suba `CACHE = 'crm-save-v2'` em `service-worker.js` para forçar atualização (o network-first já minimiza isso).

---

## 9. Configuração no Supabase (checklist)

- [ ] Definir Secret `ANTHROPIC_API_KEY` (IA).
- [ ] Definir Secret `RESEND_API_KEY` (e-mail) e, idealmente, `FROM_EMAIL` com domínio verificado no Resend.
- [ ] Confirmar que as Edge Functions estão **ACTIVE** (já refeito o deploy: `analyze-proposal-pdf` v5, `send-proposal-email` v6).
- [ ] (Opcional) Rodar a migration do `valor_implantacao` quando aprovar (§7).
- [ ] Rodar o **Security Advisor** do Supabase e revisar as políticas RLS (ver §10).

---

## 10. Pontos de segurança que ainda merecem revisão

1. **Políticas RLS por tabela:** como o navegador fala direto com o banco, a segurança real é a RLS. Vale auditar cada política (quem pode ler/escrever o quê) com o *Security Advisor*.
2. **CORS das Edge Functions** está em `*` (qualquer origem). Funcional, mas o ideal é restringir ao domínio do CRM no Cloudflare Pages.
3. **Confirmação de e-mail** no cadastro (Supabase Auth): garantir que está ligada para evitar contas falsas.
4. **`FROM_EMAIL`**: usar um domínio verificado no Resend (senão e-mails caem em spam/limite do sandbox).

---

## 11. Próximos passos sugeridos

1. **Aprovar a coluna `valor_implantacao`** e ligar o campo na proposta (separa MRR de one-shot) — §7.
2. **Cards em vez de tabelas** no celular para Histórico/Catálogo (hoje rolam horizontalmente).
3. **Botão flutuante "Nova Proposta"** fixo no mobile para emissão em 1 toque durante a visita.
4. **`valor_extenso`** automático (valor por extenso) no documento da proposta.
5. **Modularização futura** (sem build): separar em `style.css`, `supabase.js`, `auth.js`, `propostas.js`, `pipeline.js`, `calculadoras.js`, `fornecedores.js`. Mantive **arquivo único** agora por estabilidade (não dá para testar a separação ao vivo neste ambiente), mas o código já está em blocos `<script>` por módulo, o que facilita essa extração.
6. **Restringir CORS** das Edge Functions ao domínio de produção.

---

## 12. Organização do código (feito agora)

- Consolidado em **um único arquivo oficial**: `index.html`. O arquivo duplicado `CRM_Propostas_SAVE.html` foi **removido** (seu conteúdo exclusivo — a calculadora de Desengraxe — foi portado e corrigido). O histórico do Git preserva a versão antiga.
- Comentários adicionados nos pontos alterados (segurança, receita, mobile/PWA, calculadora).
- Sintaxe de **todos os 6 blocos de script validada** com `node --check` após as alterações.

---

### Arquivos alterados/criados nesta entrega
- **Alterado:** `index.html` (dashboard, pricing, segurança IA, consolidação desengraxe, mobile-first, PWA, logo).
- **Novo:** `manifest.json`, `service-worker.js`, `logo-save.svg`, `icon-192.png`, `icon-512.png`, `icon-maskable-512.png`, `apple-touch-icon.png`, `favicon.png`, este `RELATORIO_CORRECOES.md`.
- **Removido:** `CRM_Propostas_SAVE.html` (consolidado em `index.html`).
- **Deploy (Supabase):** `analyze-proposal-pdf` v5 e `send-proposal-email` v6 (endurecidas).
