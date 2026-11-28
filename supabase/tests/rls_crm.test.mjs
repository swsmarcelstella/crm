// Teste local das políticas (RLS) em um Postgres em memória (PGlite) com DADOS SINTÉTICOS.
// Não toca em nenhum banco real. Uso: npm i @electric-sql/pglite && node supabase/tests/rls_crm.test.mjs
// Réplica mínima das tabelas (só as colunas usadas pelas políticas); o schema real é o do projeto SaveOperacoes.
import { PGlite } from '@electric-sql/pglite';
import fs from 'fs';
const db = new PGlite();
const mig = fs.readFileSync(new URL('../migrations/20261128120000_crm_endurecimento_permissoes.sql', import.meta.url),'utf8');
const rb = fs.readFileSync(new URL('../rollback/20261128120000_crm_endurecimento_permissoes_rollback.sql', import.meta.url),'utf8');
await db.exec(`
create role anon nologin; create role authenticated nologin;
create schema auth;
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.sub', true),'')::uuid $$;
create table perfis_usuario(id uuid primary key, nome text not null, cargo text not null default 'Consultor', is_admin boolean not null default false, ativo boolean not null default true, created_at timestamptz default now());
create table prospectos(id uuid primary key default gen_random_uuid(), nome text, ativo boolean default true);
create table prospecto_servicos(id uuid primary key default gen_random_uuid(), prospecto_id uuid);
create table pipeline_vendas(id uuid primary key default gen_random_uuid(), etapa text);
create table pipeline_historico(id uuid primary key default gen_random_uuid(), notas text);
create table propostas(id uuid primary key default gen_random_uuid(), usuario_id uuid, status text default 'rascunho');
create table proposta_itens_terceirizados(id uuid primary key default gen_random_uuid());
create table tipos_servico(id uuid primary key default gen_random_uuid(), nome text);
create table fornecedores(id uuid primary key default gen_random_uuid(), nome text);
create table fornecedor_visitas(id uuid primary key default gen_random_uuid());
create table catalogo_fornecedor(id uuid primary key default gen_random_uuid());
create table catalogo_analises(id uuid primary key default gen_random_uuid());
`);
const tabs=['prospectos','prospecto_servicos','pipeline_vendas','pipeline_historico','propostas','proposta_itens_terceirizados','tipos_servico','fornecedores','fornecedor_visitas','catalogo_fornecedor','catalogo_analises','perfis_usuario'];
// estado original
for (const t of tabs){ await db.exec(`alter table ${t} enable row level security; grant all on ${t} to anon, authenticated;`);
  if(t!=='perfis_usuario') await db.exec(`create policy "Acesso total ${t}" on ${t} for all to public using (true) with check (true);`);}
await db.exec(`create policy perfis_select on perfis_usuario for select to public using (auth.uid() is not null);
create policy perfis_insert on perfis_usuario for insert to public with check (auth.uid() is not null);
create policy perfis_update_own on perfis_usuario for update to public using ((auth.uid()=id) or exists (select 1 from perfis_usuario pu where pu.id=auth.uid() and pu.is_admin=true));
create policy perfis_delete_admin on perfis_usuario for delete to public using (exists (select 1 from perfis_usuario pu where pu.id=auth.uid() and pu.is_admin=true));`);
const A='00000000-0000-0000-0000-00000000000a', U='00000000-0000-0000-0000-00000000000b', X='00000000-0000-0000-0000-00000000000c', I='00000000-0000-0000-0000-00000000000d';
// dados de teste (sintéticos)
await db.exec(`insert into prospectos(nome) values ('p1'); insert into propostas(usuario_id) values ('${A}'); insert into fornecedores(nome) values ('f1');`);
let pass=0, fail=0;
async function as(role, sub, sql){ 
  await db.exec(`reset role; select set_config('request.jwt.sub','${sub||''}',false); set role ${role};`);
  try { const r = await db.query(sql); await db.exec('reset role'); return {ok:true, rows:r.rows, n:r.affectedRows}; }
  catch(e){ await db.exec('reset role'); return {ok:false, err:e.message}; }
}
function check(name, cond){ if(cond){pass++; console.log('PASS',name)} else {fail++; console.log('FAIL',name)} }
// ANTES: anon lê (vulnerável) — prova do problema
let r = await as('anon','', 'select * from prospectos'); check('antes: anon lê prospectos (estado vulnerável reproduzido)', r.ok && r.rows.length===1);
// perfil admin inicial (pré-existente)
await db.exec(`insert into perfis_usuario(id,nome,cargo,is_admin) values ('${A}','admin','Diretor',true)`);
// aplica migração
await db.exec(mig); console.log('migração aplicada');
// ANON
for (const t of tabs){ r = await as('anon','', `select * from ${t}`); check('anon nega select '+t, !r.ok && /permission denied/.test(r.err)); }
r = await as('anon','', `insert into prospectos(nome) values ('x')`); check('anon nega insert', !r.ok);
r = await as('anon','', `select public.crm_sem_perfis() as v`); check('anon rpc crm_sem_perfis = false (há perfis)', r.ok && r.rows[0].v===false);
r = await as('anon','', `select public.crm_is_admin()`); check('anon não executa crm_is_admin', !r.ok);
r = await as('anon','', `truncate prospectos`); check('anon nega truncate', !r.ok);
// admin
r = await as('authenticated',A,'select * from prospectos'); check('admin lê prospectos', r.ok && r.rows.length===1);
r = await as('authenticated',A,`update propostas set status='aprovada'`); check('admin edita proposta', r.ok && r.n===1);
r = await as('authenticated',A,`insert into fornecedores(nome) values ('f2')`); check('admin insere fornecedor', r.ok);
r = await as('authenticated',A,`insert into perfis_usuario(id,nome,cargo,is_admin) values ('${U}','vend','Consultor',false)`); check('admin cria perfil de usuário', r.ok);
r = await as('authenticated',A,`truncate prospectos`); check('authenticated nega truncate', !r.ok);
// usuário comum
r = await as('authenticated',U,'select * from prospectos'); check('usuário lê prospectos', r.ok && r.rows.length===1);
r = await as('authenticated',U,`insert into prospectos(nome) values ('novo')`); check('usuário cria prospecto', r.ok);
r = await as('authenticated',U,`update prospectos set nome='y'`); check('usuário edita prospecto', r.ok && r.n>=1);
r = await as('authenticated',U,`delete from prospectos`); check('usuário NÃO exclui prospecto', r.ok && r.n===0);
r = await as('authenticated',U,`insert into propostas(usuario_id) values ('${U}')`); check('usuário cria proposta própria', r.ok);
r = await as('authenticated',U,`insert into propostas(usuario_id) values ('${A}')`); check('usuário NÃO cria proposta em nome de outro', !r.ok);
r = await as('authenticated',U,`update propostas set status='aprovada'`); check('usuário NÃO edita proposta', r.ok && r.n===0);
r = await as('authenticated',U,`delete from propostas`); check('usuário NÃO exclui proposta', r.ok && r.n===0);
r = await as('authenticated',U,`insert into fornecedores(nome) values ('f3')`); check('usuário NÃO cria fornecedor', !r.ok);
r = await as('authenticated',U,`select * from fornecedores`); check('usuário lê fornecedores', r.ok && r.rows.length===2);
r = await as('authenticated',U,`insert into pipeline_vendas(etapa) values ('prospecto')`); check('usuário cria card', r.ok);
r = await as('authenticated',U,`insert into pipeline_historico(notas) values ('mov')`); check('usuário grava histórico (trigger)', r.ok);
r = await as('authenticated',U,`update pipeline_historico set notas='z'`); check('histórico imutável', r.ok && r.n===0);
r = await as('authenticated',U,`insert into prospecto_servicos(prospecto_id) values (gen_random_uuid())`); check('usuário grava escopo', r.ok);
r = await as('authenticated',U,`delete from prospecto_servicos`); check('usuário regrava escopo (delete)', r.ok && r.n===1);
r = await as('authenticated',U,`update perfis_usuario set is_admin=true where id='${U}'`); check('usuário NÃO se promove a admin', r.ok && r.n===0);
r = await as('authenticated',U,`insert into perfis_usuario(id,nome,is_admin) values ('${X}','x',true)`); check('usuário NÃO cria perfil', !r.ok);
r = await as('authenticated',U,`select * from perfis_usuario`); check('usuário lê perfis', r.ok && r.rows.length===2);
// autenticado sem perfil (auto-cadastro)
for (const t of tabs){ r = await as('authenticated',X, `select * from ${t}`); check('sem perfil nega/0 linhas '+t, r.ok ? r.rows.length===0 || (t==='perfis_usuario' && r.rows.length===0) : true); }
r = await as('authenticated',X,`insert into perfis_usuario(id,nome,is_admin) values ('${X}','auto',true)`); check('sem perfil NÃO se cria admin (já existem perfis)', !r.ok);
r = await as('authenticated',X,`insert into prospectos(nome) values ('h')`); check('sem perfil NÃO insere prospecto', !r.ok);
// inativo
await db.exec(`update perfis_usuario set ativo=false where id='${U}'`);
r = await as('authenticated',U,'select * from prospectos'); check('perfil inativo não lê', r.ok && r.rows.length===0);
// primeiro acesso (tabela vazia)
await db.exec(`delete from perfis_usuario`);
r = await as('anon','', `select public.crm_sem_perfis() as v`); check('anon rpc = true quando vazio', r.ok && r.rows[0].v===true);
r = await as('authenticated',X,`insert into perfis_usuario(id,nome,cargo,is_admin) values ('${X}','primeiro','Diretor',true)`); check('primeiro admin se cria quando vazio', r.ok);
r = await as('authenticated',I,`insert into perfis_usuario(id,nome,cargo,is_admin) values ('${I}','segundo','Diretor',true)`); check('segundo auto-cadastro bloqueado', !r.ok);
// rollback
await db.exec(rb); console.log('rollback aplicado');
r = await as('anon','', 'select * from prospectos'); check('rollback restaura estado original', r.ok);
r = await db.query(`select count(*)::int c from pg_proc where proname like 'crm_%'`); check('rollback remove funções', r.rows[0].c===0);
// reaplicar após rollback (idempotência)
await db.exec(mig); r = await as('anon','', 'select * from prospectos'); check('reaplicar migração após rollback', !r.ok);
console.log(`\nResultado: ${pass} ok, ${fail} falhas`);
