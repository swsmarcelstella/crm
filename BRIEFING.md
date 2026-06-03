# Briefing — CRM SAVE Water Solutions (Gestão de Propostas)

> Documento de situação atual do CRM. Data: 2026-06-03.

## 1. Visão geral

O **CRM SAVE Water Solutions** é uma aplicação de gestão comercial (prospecção →
proposta → fechamento) para uma empresa de **tratamento de água e análises
laboratoriais**. O foco do produto é estruturar o **funil de vendas** e a
**geração de propostas comerciais** (inclusive precificação de serviços próprios
e terceirizados), com apoio de **IA** para importar propostas de fornecedores.

- **Nome interno:** "CRM SAVE Water Solutions - Gestão de Propostas"
- **Tipo:** Single Page Application (SPA) em **HTML/CSS/JavaScript puro** (vanilla,
  sem framework e sem etapa de build).
- **Tamanho:** ~6.900 linhas / ~360 KB num único arquivo HTML.
- **Hospedagem:** Cloudflare Pages (servindo `index.html`).
- **Backend:** **Supabase** (projeto `SaveOperacoes`, ref `zhhptmnnkzsqktynjafe`,
  região `sa-east-1`, PostgreSQL 17). Acesso direto do browser via `supabase-js`.
- **Idioma:** Português (pt-BR).

## 2. Arquitetura e stack

| Camada | Tecnologia |
|--------|-----------|
| Frontend | HTML + CSS + JS vanilla (1 arquivo, sem build) |
| Cliente de dados | `@supabase/supabase-js@2` (CDN jsDelivr) |
| Geração de documentos | `docx@8.5.0` (Word/.docx) e `jspdf@2.5.1` (PDF) |
| Autenticação | Supabase Auth (e-mail/senha) |
| Banco de dados | PostgreSQL 17 (Supabase), RLS habilitado em todas as tabelas |
| Funções serverless | Supabase Edge Functions (Deno/TypeScript) |
| IA | API Anthropic Claude (`claude-sonnet-4-6`) para extração de PDFs |

Não há servidor de aplicação próprio: o frontend conversa diretamente com o
Supabase (PostgREST + Auth + Edge Functions). A segurança de dados depende
inteiramente das **políticas RLS** do banco.

### Edge Functions (Supabase)

- **`analyze-proposal-pdf`** — recebe um PDF em base64 e chama o Claude
  (`claude-sonnet-4-6`, beta de PDFs) para extrair **dados estruturados de
  propostas de fornecedores** (dados do fornecedor + itens/serviços, preços,
  normas, prazos) em JSON. `verify_jwt: false`.
- **`send-proposal-email`** — envio de proposta por e-mail. `verify_jwt: false`.
- **`send-webhook`** — disparo de webhook (usado pelo módulo operacional de
  fechamentos). `verify_jwt: true`.

## 3. Autenticação

Login por **e-mail/senha** via Supabase Auth (`signInWithPassword`, `signUp`,
`signOut`, `onAuthStateChange`). Há tabela `perfis_usuario` com `cargo`
(padrão "Consultor") e flag `is_admin`, vinculada a `auth.users`. As propostas
guardam `usuario_id` e `nome_emissor` (autoria/rastreabilidade).

## 4. Módulos / telas (abas)

A interface é organizada em abas (`data-tab`):

1. **Dashboard** — indicadores do funil e das propostas.
2. **Prospectos** — cadastro de leads/prospects (dados de contato, segmento,
   descrição do sistema, deficiências, instruções de agendamento).
3. **Pipeline** — funil de vendas em etapas (Kanban): `prospecto → agendamento →
   visita técnica → relatório → proposta enviada → followup → negociação →
   fechado (ganho/perdido)`. Tipo de venda: `contrato` ou `spot`.
4. **Proposta** — montagem e emissão da proposta (valor, validade, escopo,
   diferenciais, status), com exportação para **Word/PDF** e **envio por e-mail**.
5. **Escopo** — detalhamento do escopo técnico.
6. **Catálogo** — catálogo de fornecedores/serviços com custo, margem e preço de
   venda; **importação de propostas de fornecedor via IA**.
7. **Fornecedores** — cadastro de fornecedores e preços de visita por região;
   também com **importação via IA**.
8. **Histórico** — histórico de mudanças de etapa do pipeline.

### Calculadoras de precificação (tratamento químico)

Módulo `calcTratamento` com calculadoras de dosagem/consumo para precificar
propostas, por tipo de sistema:

- **Torre** (resfriamento), **Água Gelada**, **ETA**, **Cloração**, **Caldeira**.
- A versão `CRM_Propostas_SAVE.html` adiciona ainda **Desengraxe / Passivação**
  (serviço pontual / one-shot) — ver seção 7.

### Importação com IA

Botões "🤖 Importar Proposta com IA" no catálogo e em fornecedores. O usuário
informa a **chave da API Anthropic** (guardada em `localStorage` como
`anthropic_api_key`), faz upload do PDF da proposta do fornecedor e a Edge
Function `analyze-proposal-pdf` retorna os itens estruturados para cadastro.

## 5. Modelo de dados

O banco contém **dois domínios** na mesma instância Supabase.

### 5.1. Domínio comercial / CRM (populado — núcleo deste app)

| Tabela | Função | Linhas |
|--------|--------|:---:|
| `prospectos` | Leads/prospects | 5 |
| `prospecto_servicos` | Serviços de interesse por prospecto (volume, nº análises/visitas, valor) | 11 |
| `tipos_servico` | Tipos de serviço (`proprio`/`terceirizado`) | 7 |
| `propostas` | Propostas (número, valor, validade, escopo, diferenciais, status) | 2 |
| `proposta_itens_terceirizados` | Itens terceirizados da proposta (qtd, custo, margem, frequência) | 0 |
| `pipeline_vendas` | Funil de vendas (etapa, responsável, previsão, motivo de perda) | 4 |
| `pipeline_historico` | Histórico de mudança de etapa | 10 |
| `fornecedores` | Fornecedores (CNPJ, contato, cidade/UF) | 3 |
| `catalogo_fornecedor` | Catálogo: custo, margem %, **preço de venda gerado**, prazos, norma | 5 |
| `catalogo_analises` | Análises do catálogo (unidade, LQ, método) | 29 |
| `fornecedor_visitas` | Preço de visita do fornecedor por região | 6 |
| `perfis_usuario` | Perfis (cargo, is_admin) | 1 |

**Status de proposta:** `rascunho`, `enviada`, `aprovada`, `rejeitada`, `revisao`.
**Etapas do pipeline:** `prospecto`, `agendamento`, `visita_tecnica`, `relatorio`,
`proposta_enviada`, `followup`, `negociacao`, `fechado_ganho`, `fechado_perdido`.
`catalogo_fornecedor.preco_venda` é coluna **gerada** = `preco_custo × (1 + margem/100)`.

### 5.2. Domínio operacional de campo (atualmente vazio — módulo separado)

Conjunto de tabelas de **operação/coletas de análise em campo** (sufixo `_ops`),
compartilhando o mesmo Supabase mas sem dados no momento (0 linhas). Sugere um
app operacional/mobile irmão (captura de análises com **GPS** e webhook):

`clientes`, `plantas`, `sistemas_cliente`, `tipos_sistema`, `equipamentos`,
`pontos_coleta_ops`, `ponto_parametros`, `parametros_analise`,
`ponto_sistema_vinculo`, `visitas_ops`, `analises_ops` (com `valores` jsonb,
lat/long, `geo_fonte`), `fechamentos_ops` (geolocalização + webhook),
`produtos_quimicos`, `sistema_produtos`, `app_config`.

## 6. Histórico de evolução (migrations)

26 migrations entre **2026-02-14 e 2026-05-12**. Linha do tempo resumida:

- **Fev/2026:** base do módulo operacional (`tipos_sistema`, `pontos_coleta_ops`,
  `analises_ops`, `fechamentos_ops`), clientes/visitas, hierarquia
  cliente→planta→sistema→equipamento, políticas RLS.
- **Mar/2026:** criação do **CRM comercial** (`prospectos`, `pipeline`),
  fornecedores e serviços terceirizados, refino do catálogo ("modelo Conforlab"),
  vínculo com `auth.users` + emissor, endereço e instruções de agendamento.
- **Abr–Mai/2026:** cascade de exclusão de propostas, coluna `geo_fonte` (fonte
  de geolocalização: gps/rede/falha/indisponível).

## 7. Os dois arquivos HTML

| Arquivo | Papel |
|---------|-------|
| `index.html` | Versão **publicada** (Cloudflare Pages). |
| `CRM_Propostas_SAVE.html` | Versão **estendida** (≈41 linhas a mais). |

São essencialmente o **mesmo app**. A diferença real: `CRM_Propostas_SAVE.html`
inclui a calculadora **"Desengraxe / Passivação"** (serviço pontual one-shot,
com produtos como desengraxante, nitrito de passivação e benzotriazol) que ainda
**não está presente** no `index.html` publicado. Há também detecção ampliada de
palavras-chave (`desengraxe|passiva|flushing|limpeza química`). **Recomendação:**
unificar — portar essa calculadora para o `index.html` e manter um único arquivo
fonte para evitar divergência.

## 8. Pontos de atenção / observações técnicas

- **Arquivo único e monolítico** (~6.900 linhas HTML+CSS+JS): dificulta
  manutenção, versionamento e revisão. Vale considerar modularização.
- **Duas cópias divergentes** (`index.html` vs `CRM_Propostas_SAVE.html`): risco
  de a versão publicada ficar defasada. Definir uma fonte única de verdade.
- **Chave da API Anthropic no `localStorage`** e enviada à Edge Function pelo
  cliente: prático, porém exposto no browser do usuário. Avaliar migrar a chave
  para *Secret* da Edge Function (o código já suporta `ANTHROPIC_API_KEY` via env).
- **Edge Functions com `verify_jwt: false`** (`analyze-proposal-pdf`,
  `send-proposal-email`): endpoints públicos — convém validar/limitar uso.
- **Segurança depende 100% de RLS** (acesso direto do browser ao banco). RLS está
  habilitado em todas as tabelas; recomenda-se auditar as políticas com o
  *Security Advisor* do Supabase.
- **Banco compartilhado** entre o CRM comercial e o módulo operacional de campo
  (este último ainda sem dados) — atenção ao escopo e às políticas por domínio.

## 9. Resumo executivo

CRM comercial **funcional e em produção** para a SAVE Water Solutions, cobrindo
**prospecção, funil de vendas e emissão de propostas** de tratamento de água,
com **calculadoras de precificação química**, **exportação Word/PDF**, **envio de
e-mail** e **importação inteligente de propostas de fornecedores via Claude**.
Arquitetura enxuta (SPA + Supabase, sem backend próprio). Principais oportunidades
de melhoria: **unificar os dois HTMLs**, **modularizar o código** e **endurecer a
segurança** (chave de IA e RLS/Edge Functions).
