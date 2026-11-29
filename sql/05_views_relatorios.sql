-- ============================================================================
-- ARQUIVO: 05_views_relatorios.sql
-- PROJETO: Gestão de Biodiversidade e Espécies Ameaçadas (PostgreSQL)
-- FRENTE 3: Views Analíticas e Camada de Proteção (Compatível com v1 / Idempotente)
-- ============================================================================

-- ============================================================================
-- 1. VIEW PÚBLICA (Vitrine segura com security_barrier)
-- Compatibilidade e segurança:
--   - Mantém exatamente o nome, tipo e ordem das 11 colunas da v1 (sem precisar
--     de DROP VIEW, preservando GRANTs do 06_security.sql).
--   - Oculta latitude, longitude, evidencia_url e dados pessoais de pesquisadores.
--   - Para espécies 'CR', trunca data_hora para o 1º dia do mês (DATE_TRUNC),
--     mantendo o tipo TIMESTAMPTZ e impedindo rastreamento em tempo real.
--   - WITH (security_barrier = true) bloqueia vazamento via filtros maliciosos.
-- ============================================================================
CREATE OR REPLACE VIEW vw_avistamentos_publicos
WITH (security_barrier = true) AS
SELECT
    a.id_avistamento,
    CASE
        WHEN e.status_iucn = 'CR' THEN DATE_TRUNC('month', a.data_hora)
        ELSE a.data_hora
    END AS data_hora,
    e.nome_cientifico,
    COALESCE(e.nome_popular, 'Sem nome popular') AS nome_popular,
    e.familia_taxonomica,
    e.status_iucn,
    a.quantidade_individuos,
    COALESCE(ap.nome_area, 'Fora de Área Protegida') AS local_ocorrencia,
    COALESCE(ap.bioma, 'Não vinculado a UC') AS bioma,
    COALESCE(ap.uf, '--') AS uf,
    dm.tipo_equipamento AS fonte_registro
FROM avistamento a
INNER JOIN especie e
    ON a.id_especie = e.id_especie
INNER JOIN dispositivo_monitoramento dm
    ON a.id_dispositivo = dm.id_dispositivo
LEFT JOIN area_preservacao ap
    ON a.id_area = ap.id_area;


-- ============================================================================
-- 2. VIEW OPERACIONAL (Painel de alertas de risco, pendências e custos)
-- Compatibilidade e métricas:
--   - Mantém as 11 colunas originais da v1 na mesma ordem e acrescenta no final:
--     * dias_em_aberto (NULL quando Resolvido, evitando ambiguidade com 0 = hoje)
--     * acoes_pendentes (total de ações ainda sem resultado_obtido)
-- ============================================================================
CREATE OR REPLACE VIEW vw_painel_alertas_mitigacao AS
SELECT
    ar.id_alerta,
    ar.data_abertura,
    ar.tipo_ameaca,
    ar.nivel_gravidade,
    ar.status_alerta,
    e.nome_cientifico,
    e.status_iucn,
    COALESCE(ap.nome_area, 'Fora de Área Protegida') AS area_ocorrencia,
    COUNT(am.id_acao) AS total_acoes_executadas,
    COALESCE(SUM(am.custo_estimado), 0.00) AS custo_total_estimado,
    COALESCE(STRING_AGG(DISTINCT i.nome, ', '), 'Aguardando resposta') AS instituicoes_executoras,
    CASE
        WHEN ar.status_alerta = 'Resolvido' THEN NULL
        ELSE GREATEST(0, EXTRACT(DAY FROM (now() - ar.data_abertura))::INTEGER)
    END AS dias_em_aberto,
    COUNT(am.id_acao) FILTER (
        WHERE am.resultado_obtido IS NULL OR TRIM(am.resultado_obtido) = ''
    ) AS acoes_pendentes
FROM alerta_risco ar
INNER JOIN avistamento a
    ON ar.id_avistamento = a.id_avistamento
INNER JOIN especie e
    ON a.id_especie = e.id_especie
LEFT JOIN area_preservacao ap
    ON a.id_area = ap.id_area
LEFT JOIN acao_mitigacao am
    ON ar.id_alerta = am.id_alerta
LEFT JOIN instituicao i
    ON am.id_instituicao_executora = i.id_instituicao
GROUP BY
    ar.id_alerta,
    ar.data_abertura,
    ar.tipo_ameaca,
    ar.nivel_gravidade,
    ar.status_alerta,
    e.nome_cientifico,
    e.status_iucn,
    ap.nome_area;


-- ============================================================================
-- 3. VIEW GERENCIAL (Panorama de governança, sensores e biodiversidade por UC)
-- Compatibilidade e métricas:
--   - Mantém as 10 colunas originais da v1 na mesma ordem e acrescenta no final:
--     * dispositivos_ativos (equipamentos com status_operacional = 'Ativo')
--     * alertas_nao_resolvidos (alertas 'Aberto' ou 'Em Atendimento' na UC)
--   - Usa CTEs isoladas para evitar multiplicação cartesiana nas agregações.
-- ============================================================================
CREATE OR REPLACE VIEW vw_panorama_conservacao_areas AS
WITH gestores_por_area AS (
    SELECT
        ga.id_area,
        STRING_AGG(
            i.nome || ' (' || ga.papel_responsabilidade || ')',
            '; ' ORDER BY ga.data_inicio_gestao
        ) AS governanca
    FROM gestao_area ga
    INNER JOIN instituicao i
        ON ga.id_instituicao = i.id_instituicao
    GROUP BY ga.id_area
),
avistamentos_por_area AS (
    SELECT
        a.id_area,
        COUNT(a.id_avistamento) AS total_avistamentos,
        COUNT(DISTINCT a.id_especie) AS especies_distintas_observadas,
        COALESCE(SUM(a.quantidade_individuos), 0) AS total_individuos_registrados
    FROM avistamento a
    WHERE a.id_area IS NOT NULL
    GROUP BY a.id_area
),
dispositivos_por_area AS (
    SELECT
        dm.id_area,
        COUNT(*) FILTER (WHERE dm.status_operacional = 'Ativo') AS dispositivos_ativos
    FROM dispositivo_monitoramento dm
    GROUP BY dm.id_area
),
alertas_por_area AS (
    SELECT
        a.id_area,
        COUNT(ar.id_alerta) FILTER (
            WHERE ar.status_alerta IN ('Aberto', 'Em Atendimento')
        ) AS alertas_nao_resolvidos
    FROM alerta_risco ar
    INNER JOIN avistamento a
        ON ar.id_avistamento = a.id_avistamento
    WHERE a.id_area IS NOT NULL
    GROUP BY a.id_area
)
SELECT
    ap.id_area,
    ap.nome_area,
    ap.categoria_uc,
    ap.bioma,
    ap.uf,
    ap.hectares,
    COALESCE(g.governanca, 'Sem gestor vinculado') AS instituicoes_gestoras,
    COALESCE(av.total_avistamentos, 0) AS total_avistamentos,
    COALESCE(av.especies_distintas_observadas, 0) AS especies_distintas_observadas,
    COALESCE(av.total_individuos_registrados, 0) AS total_individuos_registrados,
    COALESCE(d.dispositivos_ativos, 0) AS dispositivos_ativos,
    COALESCE(al.alertas_nao_resolvidos, 0) AS alertas_nao_resolvidos
FROM area_preservacao ap
LEFT JOIN gestores_por_area g
    ON ap.id_area = g.id_area
LEFT JOIN avistamentos_por_area av
    ON ap.id_area = av.id_area
LEFT JOIN dispositivos_por_area d
    ON ap.id_area = d.id_area
LEFT JOIN alertas_por_area al
    ON ap.id_area = al.id_area;