-- 02_indexes.sql
-- criação de índices para otimização de fks, joins e filtros críticos
-- sgbd alvo: postgreSQL

-- ============================================================================
-- 1. bloco 1: atores, unidades de conservação e governança
-- ============================================================================

create index idx_pesquisador_id_instituicao
    on pesquisador (id_instituicao);

create index idx_gestao_area_id_area
    on gestao_area (id_area);

-- ============================================================================
-- 2. bloco 2: catálogo biológico e fontes de coleta
-- ============================================================================

create index idx_dispositivo_id_area
    on dispositivo_monitoramento (id_area);

-- ============================================================================
-- 3. bloco 3: operação de campo, alertas e impacto mensurável
-- ============================================================================

create index idx_avistamento_id_especie
    on avistamento (id_especie);

create index idx_avistamento_id_pesquisador
    on avistamento (id_pesquisador);

create index idx_avistamento_id_dispositivo
    on avistamento (id_dispositivo);

create index idx_avistamento_id_area
    on avistamento (id_area);

create index idx_avistamento_data_hora
    on avistamento (data_hora desc);

create index idx_monitoramento_id_area
    on monitoramento_populacional (id_area);

create index idx_alerta_risco_id_avistamento
    on alerta_risco (id_avistamento);

create index idx_alerta_risco_status
    on alerta_risco (status_alerta);

create index idx_acao_mitigacao_id_alerta
    on acao_mitigacao (id_alerta);

create index idx_acao_mitigacao_id_instituicao
    on acao_mitigacao (id_instituicao_executora);