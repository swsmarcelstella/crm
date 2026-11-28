-- ROLLBACK do endurecimento de permissões do CRM SAVE (projeto "SaveOperacoes").
--
-- ATENÇÃO: isto devolve o banco ao estado ANTERIOR à migração de endurecimento.
-- Use só em emergência (ex.: o CRM parou de funcionar para a equipe) e reaplique o endurecimento logo depois
-- de corrigir o problema. Precisa de aprovação do Marcel.

begin;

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

-- Políticas originais "Acesso total"
create policy "Acesso total prospectos"                   on public.prospectos                   for all to public using (true) with check (true);
create policy "Acesso total prospecto_servicos"           on public.prospecto_servicos           for all to public using (true) with check (true);
create policy "Acesso total pipeline_vendas"              on public.pipeline_vendas              for all to public using (true) with check (true);
create policy "Acesso total pipeline_historico"           on public.pipeline_historico           for all to public using (true) with check (true);
create policy "Acesso total propostas"                    on public.propostas                    for all to public using (true) with check (true);
create policy "Acesso total proposta_itens_terceirizados" on public.proposta_itens_terceirizados for all to public using (true) with check (true);
create policy "Acesso total tipos_servico"                on public.tipos_servico                for all to public using (true) with check (true);
create policy "Acesso total fornecedores"                 on public.fornecedores                 for all to public using (true) with check (true);
create policy "Acesso total fornecedor_visitas"           on public.fornecedor_visitas           for all to public using (true) with check (true);
create policy "Acesso total catalogo_fornecedor"          on public.catalogo_fornecedor          for all to public using (true) with check (true);
create policy "Acesso total catalogo_analises"            on public.catalogo_analises            for all to public using (true) with check (true);

-- Políticas originais de perfis_usuario
create policy perfis_select on public.perfis_usuario for select to public using (auth.uid() is not null);
create policy perfis_insert on public.perfis_usuario for insert to public with check (auth.uid() is not null);
create policy perfis_update_own on public.perfis_usuario for update to public
  using ((auth.uid() = id) or exists (select 1 from public.perfis_usuario pu where pu.id = auth.uid() and pu.is_admin = true));
create policy perfis_delete_admin on public.perfis_usuario for delete to public
  using (exists (select 1 from public.perfis_usuario pu where pu.id = auth.uid() and pu.is_admin = true));

-- Grants originais (anon e authenticated com todos os privilégios)
grant all on table
  public.prospectos, public.prospecto_servicos, public.pipeline_vendas, public.pipeline_historico, public.propostas,
  public.proposta_itens_terceirizados, public.tipos_servico, public.fornecedores, public.fornecedor_visitas,
  public.catalogo_fornecedor, public.catalogo_analises, public.perfis_usuario
to anon, authenticated;

-- Funções auxiliares criadas pela migração
drop function if exists public.crm_is_user();
drop function if exists public.crm_is_admin();
drop function if exists public.crm_sem_perfis();

commit;
