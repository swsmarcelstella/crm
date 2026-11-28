-- CRM SAVE: endurecimento de permissões (RLS e grants) — projeto Supabase "SaveOperacoes".
--
-- NÃO APLICAR sem aprovação do Marcel. Passo a passo e testes: docs/SEGURANCA.md
-- Reversão: supabase/rollback/20261128120000_crm_endurecimento_permissoes_rollback.sql
--
-- O que faz:
--   1. Cria funções auxiliares (SECURITY DEFINER) que dizem se o usuário logado tem perfil ativo / é admin.
--   2. Remove as políticas atuais das tabelas do CRM (e de perfis_usuario) e cria políticas por papel,
--      todas restritas ao papel `authenticated` + perfil ativo em perfis_usuario.
--   3. Revoga todos os grants do papel `anon` e os de TRUNCATE/REFERENCES/TRIGGER do `authenticated`.
--
-- Regras (espelham o que o index.html já faz na tela):
--   - Usuário comum (perfil ativo): lê tudo do CRM; cria/edita prospectos, escopo, pipeline; cria propostas próprias.
--   - Admin (perfis_usuario.is_admin): tudo acima + editar/excluir propostas, gerir catálogo, fornecedores,
--     tipos de serviço e perfis de usuário.
--   - Sem login (anon): nenhum acesso. Única exceção: a função crm_sem_perfis() (devolve só true/false)
--     usada pela tela de "primeiro acesso".
--   - Usuário autenticado SEM perfil ativo (inclui qualquer pessoa que se cadastre sozinha no Auth): nenhum acesso.

begin;

-- 1) Funções auxiliares ------------------------------------------------------------------------------
create or replace function public.crm_is_user()
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.perfis_usuario p where p.id = auth.uid() and p.ativo)
$$;

create or replace function public.crm_is_admin()
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.perfis_usuario p where p.id = auth.uid() and p.ativo and p.is_admin)
$$;

-- true somente enquanto não existe nenhum perfil (fluxo de primeiro acesso)
create or replace function public.crm_sem_perfis()
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select not exists (select 1 from public.perfis_usuario)
$$;

revoke all on function public.crm_is_user(), public.crm_is_admin(), public.crm_sem_perfis() from public, anon, authenticated;
grant execute on function public.crm_is_user(), public.crm_is_admin() to authenticated;
grant execute on function public.crm_sem_perfis() to anon, authenticated;

-- 2) Remover políticas atuais ------------------------------------------------------------------------
do $$
declare r record;
begin
  for r in
    select policyname, tablename from pg_policies
    where schemaname = 'public'
      and tablename in ('prospectos','prospecto_servicos','pipeline_vendas','pipeline_historico','propostas',
                        'proposta_itens_terceirizados','tipos_servico','fornecedores','fornecedor_visitas',
                        'catalogo_fornecedor','catalogo_analises','perfis_usuario')
  loop
    execute format('drop policy %I on public.%I', r.policyname, r.tablename);
  end loop;
end $$;

-- garante RLS ligada
alter table public.prospectos                   enable row level security;
alter table public.prospecto_servicos           enable row level security;
alter table public.pipeline_vendas              enable row level security;
alter table public.pipeline_historico           enable row level security;
alter table public.propostas                    enable row level security;
alter table public.proposta_itens_terceirizados enable row level security;
alter table public.tipos_servico                enable row level security;
alter table public.fornecedores                 enable row level security;
alter table public.fornecedor_visitas           enable row level security;
alter table public.catalogo_fornecedor          enable row level security;
alter table public.catalogo_analises            enable row level security;
alter table public.perfis_usuario               enable row level security;

-- 3) Políticas por tabela ----------------------------------------------------------------------------

-- Prospectos: equipe comercial lê/cria/edita; só admin exclui (a tela usa exclusão lógica: ativo=false)
create policy prospectos_select on public.prospectos for select to authenticated using (public.crm_is_user());
create policy prospectos_insert on public.prospectos for insert to authenticated with check (public.crm_is_user());
create policy prospectos_update on public.prospectos for update to authenticated using (public.crm_is_user()) with check (public.crm_is_user());
create policy prospectos_delete on public.prospectos for delete to authenticated using (public.crm_is_admin());

-- Escopo do prospecto: a tela apaga e regrava as linhas ao salvar, então a equipe também pode excluir
create policy prospecto_servicos_select on public.prospecto_servicos for select to authenticated using (public.crm_is_user());
create policy prospecto_servicos_insert on public.prospecto_servicos for insert to authenticated with check (public.crm_is_user());
create policy prospecto_servicos_update on public.prospecto_servicos for update to authenticated using (public.crm_is_user()) with check (public.crm_is_user());
create policy prospecto_servicos_delete on public.prospecto_servicos for delete to authenticated using (public.crm_is_user());

-- Pipeline: equipe lê/cria/move cards; só admin exclui
create policy pipeline_vendas_select on public.pipeline_vendas for select to authenticated using (public.crm_is_user());
create policy pipeline_vendas_insert on public.pipeline_vendas for insert to authenticated with check (public.crm_is_user());
create policy pipeline_vendas_update on public.pipeline_vendas for update to authenticated using (public.crm_is_user()) with check (public.crm_is_user());
create policy pipeline_vendas_delete on public.pipeline_vendas for delete to authenticated using (public.crm_is_admin());

-- Histórico do pipeline: gravado pelo trigger registrar_movimentacao_pipeline (com o usuário logado); imutável
create policy pipeline_historico_select on public.pipeline_historico for select to authenticated using (public.crm_is_user());
create policy pipeline_historico_insert on public.pipeline_historico for insert to authenticated with check (public.crm_is_user());

-- Propostas: equipe lê e cria (a proposta nasce com usuario_id = quem criou); só admin edita status/valor e exclui.
-- A leitura continua liberada à equipe porque o número da proposta (trigger gerar_numero_proposta, que usa
-- MAX()) e os cards do pipeline dependem de enxergar todas as propostas.
create policy propostas_select on public.propostas for select to authenticated using (public.crm_is_user());
create policy propostas_insert on public.propostas for insert to authenticated with check (public.crm_is_user() and usuario_id = auth.uid());
create policy propostas_update on public.propostas for update to authenticated using (public.crm_is_admin()) with check (public.crm_is_admin());
create policy propostas_delete on public.propostas for delete to authenticated using (public.crm_is_admin());

-- Itens terceirizados da proposta (tabela hoje sem uso no código): leitura da equipe, escrita só admin
create policy proposta_itens_terceirizados_select on public.proposta_itens_terceirizados for select to authenticated using (public.crm_is_user());
create policy proposta_itens_terceirizados_insert on public.proposta_itens_terceirizados for insert to authenticated with check (public.crm_is_admin());
create policy proposta_itens_terceirizados_update on public.proposta_itens_terceirizados for update to authenticated using (public.crm_is_admin()) with check (public.crm_is_admin());
create policy proposta_itens_terceirizados_delete on public.proposta_itens_terceirizados for delete to authenticated using (public.crm_is_admin());

-- Catálogo, fornecedores e tipos de serviço (contêm custo e margem): leitura da equipe, escrita só admin
create policy tipos_servico_select on public.tipos_servico for select to authenticated using (public.crm_is_user());
create policy tipos_servico_insert on public.tipos_servico for insert to authenticated with check (public.crm_is_admin());
create policy tipos_servico_update on public.tipos_servico for update to authenticated using (public.crm_is_admin()) with check (public.crm_is_admin());
create policy tipos_servico_delete on public.tipos_servico for delete to authenticated using (public.crm_is_admin());

create policy fornecedores_select on public.fornecedores for select to authenticated using (public.crm_is_user());
create policy fornecedores_insert on public.fornecedores for insert to authenticated with check (public.crm_is_admin());
create policy fornecedores_update on public.fornecedores for update to authenticated using (public.crm_is_admin()) with check (public.crm_is_admin());
create policy fornecedores_delete on public.fornecedores for delete to authenticated using (public.crm_is_admin());

create policy fornecedor_visitas_select on public.fornecedor_visitas for select to authenticated using (public.crm_is_user());
create policy fornecedor_visitas_insert on public.fornecedor_visitas for insert to authenticated with check (public.crm_is_admin());
create policy fornecedor_visitas_update on public.fornecedor_visitas for update to authenticated using (public.crm_is_admin()) with check (public.crm_is_admin());
create policy fornecedor_visitas_delete on public.fornecedor_visitas for delete to authenticated using (public.crm_is_admin());

create policy catalogo_fornecedor_select on public.catalogo_fornecedor for select to authenticated using (public.crm_is_user());
create policy catalogo_fornecedor_insert on public.catalogo_fornecedor for insert to authenticated with check (public.crm_is_admin());
create policy catalogo_fornecedor_update on public.catalogo_fornecedor for update to authenticated using (public.crm_is_admin()) with check (public.crm_is_admin());
create policy catalogo_fornecedor_delete on public.catalogo_fornecedor for delete to authenticated using (public.crm_is_admin());

create policy catalogo_analises_select on public.catalogo_analises for select to authenticated using (public.crm_is_user());
create policy catalogo_analises_insert on public.catalogo_analises for insert to authenticated with check (public.crm_is_admin());
create policy catalogo_analises_update on public.catalogo_analises for update to authenticated using (public.crm_is_admin()) with check (public.crm_is_admin());
create policy catalogo_analises_delete on public.catalogo_analises for delete to authenticated using (public.crm_is_admin());

-- Perfis de usuário:
--   leitura: o próprio perfil ou qualquer perfil, se o usuário tem perfil ativo
--   criação: só admin (o index.html grava o perfil com a sessão do admin); ou o primeiro admin, enquanto não existe nenhum perfil
--   edição/exclusão: só admin (ninguém muda o próprio is_admin/ativo)
create policy perfis_select on public.perfis_usuario for select to authenticated using (id = auth.uid() or public.crm_is_user());
create policy perfis_insert on public.perfis_usuario for insert to authenticated
  with check (public.crm_is_admin() or (public.crm_sem_perfis() and id = auth.uid() and is_admin));
create policy perfis_update on public.perfis_usuario for update to authenticated using (public.crm_is_admin()) with check (public.crm_is_admin());
create policy perfis_delete on public.perfis_usuario for delete to authenticated using (public.crm_is_admin());

-- 4) Grants ------------------------------------------------------------------------------------------
revoke all on table
  public.prospectos, public.prospecto_servicos, public.pipeline_vendas, public.pipeline_historico, public.propostas,
  public.proposta_itens_terceirizados, public.tipos_servico, public.fornecedores, public.fornecedor_visitas,
  public.catalogo_fornecedor, public.catalogo_analises, public.perfis_usuario
from anon;

-- TRUNCATE ignora RLS; REFERENCES/TRIGGER não são necessários para o app
revoke truncate, references, trigger on table
  public.prospectos, public.prospecto_servicos, public.pipeline_vendas, public.pipeline_historico, public.propostas,
  public.proposta_itens_terceirizados, public.tipos_servico, public.fornecedores, public.fornecedor_visitas,
  public.catalogo_fornecedor, public.catalogo_analises, public.perfis_usuario
from authenticated;

-- 5) Verificação interna: aborta (e desfaz tudo) se sobrar política para anon/public ou grant para anon ---
do $$
declare n int;
begin
  select count(*) into n from pg_policies
   where schemaname = 'public'
     and tablename in ('prospectos','prospecto_servicos','pipeline_vendas','pipeline_historico','propostas',
                       'proposta_itens_terceirizados','tipos_servico','fornecedores','fornecedor_visitas',
                       'catalogo_fornecedor','catalogo_analises','perfis_usuario')
     and roles && array['public','anon']::name[];
  if n > 0 then raise exception 'Ainda existem % políticas para public/anon', n; end if;

  select count(*) into n from information_schema.role_table_grants
   where table_schema = 'public' and grantee = 'anon'
     and table_name in ('prospectos','prospecto_servicos','pipeline_vendas','pipeline_historico','propostas',
                        'proposta_itens_terceirizados','tipos_servico','fornecedores','fornecedor_visitas',
                        'catalogo_fornecedor','catalogo_analises','perfis_usuario');
  if n > 0 then raise exception 'Ainda existem % grants para anon', n; end if;
end $$;

commit;
