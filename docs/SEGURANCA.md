# Segurança do CRM SAVE: endurecimento de permissões

Este PR reforça as permissões de acesso ao banco do CRM (projeto Supabase **SaveOperacoes**). **A migração SQL não é aplicada pelo merge**: ela só roda quando alguém executar o arquivo no Supabase, e isso **precisa de aprovação do Marcel**.

## Arquivos
- `supabase/migrations/20261128120000_crm_endurecimento_permissoes.sql`: políticas por papel e revogação de grants.
- `supabase/rollback/20261128120000_crm_endurecimento_permissoes_rollback.sql`: volta ao estado anterior (só emergência).
- `supabase/tests/rls_crm.test.mjs`: teste local em Postgres em memória, com dados sintéticos (61 verificações).
- `index.html`: 3 ajustes pequenos (primeiro acesso por função RPC; cadastro de usuário sem trocar a sessão do admin).

## Regras resultantes
| Quem | Pode |
|---|---|
| Sem login (anon) | Nada. Única exceção: a função `crm_sem_perfis()` (devolve só verdadeiro/falso) para a tela de primeiro acesso |
| Logado **sem** perfil ativo em `perfis_usuario` | Nada |
| Usuário comum (perfil ativo) | Ler todo o CRM; criar/editar prospectos, escopo e pipeline; criar propostas próprias |
| Admin (`is_admin`) | Tudo acima, mais editar/excluir propostas, gerir catálogo, fornecedores, tipos de serviço e perfis |

## Ordem de aplicação (checklist)
1. [ ] **Backup** do projeto SaveOperacoes (Supabase → Database → Backups) e exportar as políticas atuais.
2. [ ] **Perfis:** o acesso passa a exigir perfil ativo. Hoje há contas de login sem perfil. Para cada pessoa legítima, um admin cria o perfil (tela "Usuários") ou o Marcel roda no SQL Editor:
   `insert into public.perfis_usuario (id, nome, cargo, is_admin) values ('<uuid do auth.users>', '<nome>', '<cargo>', false);`
   Contas que não forem reconhecidas ficam sem acesso (comportamento desejado).
3. [ ] **Merge e deploy do `index.html`** primeiro (funciona antes e depois da migração).
4. [ ] Se possível, aplicar a migração antes em uma **branch de desenvolvimento** do Supabase e rodar os testes abaixo.
5. [ ] Aplicar a migração em produção (SQL Editor ou `supabase db push`). Ela roda em uma única transação e se desfaz sozinha se a verificação interna falhar.
6. [ ] Rodar os testes abaixo. Se algo essencial quebrar, executar o rollback e avisar a engenharia.
7. [ ] **Depois:** tornar o repositório **privado** e **rotacionar a chave anon** (a chave atual continua no histórico do git). Atenção: o projeto é compartilhado com outros apps SAVE, que precisarão da chave nova.

## Testes
**Sem login** (chave anon vinda do painel, nunca commitar): todas devem negar ou devolver lista vazia.
```bash
for t in prospectos propostas pipeline_vendas fornecedores catalogo_fornecedor perfis_usuario; do
  curl -s "$SUPABASE_URL/rest/v1/$t?select=*&limit=1" -H "apikey: $SUPABASE_ANON_KEY" -H "Authorization: Bearer $SUPABASE_ANON_KEY"; echo
done
```
Esperado: erro `permission denied`. Tentar também `POST` e `DELETE`: devem falhar.

**Com login** (um usuário comum e um admin):
- [ ] Comum: abre Prospectos, Escopo, Proposta e Pipeline; cria prospecto, salva escopo, salva proposta (recebe o número), move card.
- [ ] Comum: não vê "Editar/Excluir" no Histórico; salvar fornecedor/catálogo mostra erro (esperado).
- [ ] Admin: edita status de proposta, exclui proposta de teste, edita catálogo e fornecedor, abre "Usuários" e cria um usuário (o admin continua logado).
- [ ] Conta logada sem perfil: tela abre mas sem dados.

**Verificação no catálogo (somente leitura):**
```sql
select tablename, policyname, cmd, roles from pg_policies where schemaname='public' order by 1,2;
select table_name, grantee, privilege_type from information_schema.role_table_grants
 where table_schema='public' and grantee='anon';  -- esperado: sem linhas nas tabelas do CRM
```

## Pendências recomendadas (próximos passos, fora deste PR)
- Restringir a leitura de propostas ao dono para usuários comuns (exige ajustar a numeração automática).
- Esconder custo e margem do catálogo de quem não for gerência.
- Checagem de perfil dentro das Edge Functions do CRM e revisão da função de e-mail de despesas.
- Criação de usuários por Edge Function (service role) e desativar o cadastro público no Auth.
- Tabelas de outros módulos do mesmo projeto (`user_roles` e demais) merecem revisão própria.
