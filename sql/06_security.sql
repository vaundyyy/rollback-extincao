-- ============================================================================
-- 06_security.sql
-- Controle de Acesso (RBAC), Privilégio Mínimo e Proteção LGPD
-- ============================================================================

-- 1. Bloqueia o acesso padrão do PostgreSQL (ninguém acessa nada sem permissão)
REVOKE ALL ON SCHEMA public FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC;

-- 2. Cria os 3 perfis de acesso do sistema
CREATE ROLE publico NOLOGIN;
CREATE ROLE pesquisador NOLOGIN;
CREATE ROLE fiscal NOLOGIN;

-- Libera apenas a entrada na pasta (schema) public para os 3 perfis
GRANT USAGE ON SCHEMA public TO publico, pesquisador, fiscal;

-- 3. Perfil PÚBLICO: só consulta a view pública (sem GPS e sem dados pessoais)
GRANT SELECT ON vw_avistamentos_publicos TO publico;

-- 4. Perfil PESQUISADOR: consulta os catálogos e registra novos avistamentos
GRANT SELECT ON especie, area_preservacao, dispositivo_monitoramento, vw_avistamentos_publicos TO pesquisador;
GRANT INSERT ON avistamento TO pesquisador;

-- 5. Perfil FISCAL: consulta painéis, esconde CPF (LGPD) e baixa alertas via Procedures
GRANT SELECT ON
    vw_avistamentos_publicos,
    vw_painel_alertas_mitigacao,
    vw_panorama_conservacao_areas,
    alerta_risco,
    acao_mitigacao,
    instituicao
TO fiscal;

-- Proteção LGPD: libera os dados do pesquisador, menos a coluna CPF
GRANT SELECT (id_pesquisador, nome, registro_crbio, email, id_instituicao) ON pesquisador TO fiscal;

-- Libera alterar alertas e ações APENAS pelas Stored Procedures
GRANT EXECUTE ON PROCEDURE sp_registrar_mitigacao_e_baixar_alerta(INTEGER, INTEGER, DATE, TEXT, NUMERIC, TEXT) TO fiscal;
GRANT EXECUTE ON PROCEDURE sp_concluir_acao_mitigacao(INTEGER, TEXT, NUMERIC) TO fiscal;


-- 1. Validação do perfil PÚBLICO (lê vitrine pública, mas bloqueia GPS)
BEGIN;
SET LOCAL ROLE publico;
SELECT id_avistamento, data_hora, nome_cientifico, status_iucn, local_ocorrencia FROM vw_avistamentos_publicos;
SELECT latitude, longitude FROM avistamento; -- Deve retornar: ERROR: permission denied for table avistamento
ROLLBACK;

-- 2. Validação do perfil PESQUISADOR (insere avistamento, mas bloqueia exclusão)
BEGIN;
SET LOCAL ROLE pesquisador;
INSERT INTO avistamento (data_hora, latitude, longitude, quantidade_individuos, id_especie, id_pesquisador, id_dispositivo, id_area)
VALUES (now(), -25.410000, -54.120000, 1, 3, 1, 2, NULL);
DELETE FROM avistamento WHERE id_avistamento = 1; -- Deve retornar: ERROR: permission denied for table avistamento
ROLLBACK;

-- 3. Validação do perfil FISCAL (proteção LGPD no CPF e alteração apenas via Procedure)
BEGIN;
SET LOCAL ROLE fiscal;
SELECT id_pesquisador, nome, registro_crbio, email FROM pesquisador;
SELECT cpf FROM pesquisador; -- Deve retornar: ERROR: permission denied for table pesquisador
UPDATE alerta_risco SET status_alerta = 'Resolvido' WHERE id_alerta = 1; -- Deve retornar: ERROR: permission denied
CALL sp_registrar_mitigacao_e_baixar_alerta(1, 1, CURRENT_DATE, 'Vistoria concluída', 350.00, 'Animal seguro');
ROLLBACK;