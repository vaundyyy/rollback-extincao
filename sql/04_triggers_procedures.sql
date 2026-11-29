-- ============================================================================
-- ARQUIVO: 04_triggers_procedures.sql
-- PROJETO: Gestão de Biodiversidade e Espécies Ameaçadas (PostgreSQL)
-- FRENTE 3: Automação, Máquina de Estados e Procedures Controladas 
-- ============================================================================

-- ============================================================================
-- PARTE 1: TRIGGER DE ALERTA AUTOMÁTICO (ESPÉCIE 'CR' FORA DE ÁREA PROTEGIDA)
-- Garantias aplicadas:
--   1. SECURITY DEFINER + search_path fixo: permite que o perfil 'pesquisador'
--      insira/atualize avistamentos sem precisar de permissão direta em alerta_risco.
--   2. REVOKE FROM PUBLIC: bloqueia chamada direta da função de gatilho.
--   3. Trigger único para INSERT e UPDATE (quando id_area passa a NULL ou muda
--      espécie/dispositivo fora de UC), com guarda TG_OP contra reprocessamento.
--   4. Deduplicação de 24h por espécie + dispositivo para evitar tempestade de alertas.
-- ============================================================================

CREATE OR REPLACE FUNCTION fn_gerar_alerta_especie_cr_fora_area()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_status_iucn    CHAR(2);
    v_alerta_recente BOOLEAN;
BEGIN
    -- Em UPDATE, ignora se já estava fora de área sem troca de espécie ou dispositivo
    IF TG_OP = 'UPDATE'
       AND OLD.id_area IS NULL
       AND OLD.id_especie = NEW.id_especie
       AND OLD.id_dispositivo = NEW.id_dispositivo THEN
        RETURN NEW;
    END IF;

    -- Consulta o status de ameaça na tabela especie (preservando a 3ª FN)
    SELECT status_iucn
      INTO v_status_iucn
      FROM especie
     WHERE id_especie = NEW.id_especie;

    IF v_status_iucn = 'CR' THEN
        -- Evita alertas duplicados nas últimas 24h para a mesma espécie e dispositivo
        SELECT EXISTS (
            SELECT 1
              FROM alerta_risco ar
              JOIN avistamento a
                ON a.id_avistamento = ar.id_avistamento
             WHERE a.id_especie = NEW.id_especie
               AND a.id_dispositivo = NEW.id_dispositivo
               AND ar.tipo_ameaca = 'Espécie Fora de Área'
               AND ar.status_alerta IN ('Aberto', 'Em Atendimento')
               AND ar.data_abertura >= (now() - INTERVAL '24 hours')
        ) INTO v_alerta_recente;

        IF NOT v_alerta_recente THEN
            INSERT INTO alerta_risco (
                tipo_ameaca,
                nivel_gravidade,
                status_alerta,
                id_avistamento
            ) VALUES (
                'Espécie Fora de Área',
                'Crítico',
                'Aberto',
                NEW.id_avistamento
            );
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION fn_gerar_alerta_especie_cr_fora_area() FROM PUBLIC;

DROP TRIGGER IF EXISTS trg_alerta_especie_cr_fora_area ON avistamento;

CREATE TRIGGER trg_alerta_especie_cr_fora_area
    AFTER INSERT OR UPDATE OF id_area, id_especie, id_dispositivo ON avistamento
    FOR EACH ROW
    WHEN (NEW.id_area IS NULL)
    EXECUTE FUNCTION fn_gerar_alerta_especie_cr_fora_area();


-- ============================================================================
-- PARTE 2: TRIGGER DE MÁQUINA DE ESTADOS EM ALERTA_RISCO
-- Garantias aplicadas:
--   1. SECURITY DEFINER + search_path fixo + REVOKE FROM PUBLIC: funciona mesmo
--      quando acionada por perfis sem SELECT direto em acao_mitigacao.
--   2. Fluxo unidirecional: Aberto -> Em Atendimento -> Resolvido (ou Aberto -> Resolvido).
--   3. Proíbe alterar/reabrir alertas já Resolvidos.
--   4. Exige ao menos 1 ação registrada e ZERO ações pendentes para resolver.
-- ============================================================================

CREATE OR REPLACE FUNCTION fn_valida_transicao_alerta()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_total_acoes     INTEGER;
    v_acoes_pendentes INTEGER;
BEGIN
    IF NEW.status_alerta = OLD.status_alerta THEN
        RETURN NEW;
    END IF;

    -- Bloqueia qualquer alteração de status após Resolvido
    IF OLD.status_alerta = 'Resolvido' THEN
        RAISE EXCEPTION 'Transição inválida: o alerta ID % já está Resolvido e não pode ser alterado.', OLD.id_alerta;
    END IF;

    -- Bloqueia retrocesso de Em Atendimento para Aberto
    IF OLD.status_alerta = 'Em Atendimento' AND NEW.status_alerta = 'Aberto' THEN
        RAISE EXCEPTION 'Transição inválida: o alerta ID % não pode voltar de Em Atendimento para Aberto.', OLD.id_alerta;
    END IF;

    -- Exige ações registradas e nenhuma pendente para encerrar como Resolvido
    IF NEW.status_alerta = 'Resolvido' THEN
        SELECT COUNT(*),
               COUNT(*) FILTER (WHERE resultado_obtido IS NULL OR TRIM(resultado_obtido) = '')
          INTO v_total_acoes, v_acoes_pendentes
          FROM acao_mitigacao
         WHERE id_alerta = OLD.id_alerta;

        IF v_total_acoes = 0 THEN
            RAISE EXCEPTION 'Não é possível resolver o alerta ID % sem nenhuma ação de mitigação registrada.', OLD.id_alerta;
        END IF;

        IF v_acoes_pendentes > 0 THEN
            RAISE EXCEPTION 'Não é possível resolver o alerta ID % enquanto houver % ação(ões) de mitigação pendente(s) de resultado.',
                OLD.id_alerta, v_acoes_pendentes;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION fn_valida_transicao_alerta() FROM PUBLIC;

DROP TRIGGER IF EXISTS trg_valida_transicao_alerta ON alerta_risco;

CREATE TRIGGER trg_valida_transicao_alerta
    BEFORE UPDATE OF status_alerta ON alerta_risco
    FOR EACH ROW
    EXECUTE FUNCTION fn_valida_transicao_alerta();


-- ============================================================================
-- PARTE 3: STORED PROCEDURES CONTROLADAS (PORTAL ÚNICO DE MITIGAÇÃO)
-- Garantias aplicadas:
--   1. SECURITY DEFINER + search_path fixo + REVOKE FROM PUBLIC: o perfil 'fiscal'
--      recebe apenas GRANT EXECUTE no 06_security.sql, sem precisar de INSERT/UPDATE
--      direto nas tabelas instituicao, acao_mitigacao ou alerta_risco.
--   2. Validações explícitas de data, descrição, custo e instituição executora.
--   3. Normalização de espaços em branco para NULL via NULLIF(TRIM(...), '').
--   4. Só marca alerta como Resolvido quando não restar nenhuma ação pendente.
-- ============================================================================

-- 3.1 Registra nova ação de mitigação e atualiza o status do alerta
CREATE OR REPLACE PROCEDURE sp_registrar_mitigacao_e_baixar_alerta(
    p_id_alerta                INTEGER,
    p_id_instituicao_executora INTEGER,
    p_data_execucao            DATE,
    p_descricao_intervencao    TEXT,
    p_custo_estimado           NUMERIC(12,2) DEFAULT NULL,
    p_resultado_obtido         TEXT DEFAULT NULL
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_status_atual    VARCHAR(15);
    v_data_abertura   TIMESTAMPTZ;
    v_resultado_limpo TEXT;
    v_acoes_pendentes INTEGER;
    v_novo_status     VARCHAR(15);
BEGIN
    IF p_data_execucao IS NULL OR p_data_execucao > CURRENT_DATE THEN
        RAISE EXCEPTION 'Data de execução inválida (%): não pode ser nula ou futura.', p_data_execucao;
    END IF;

    IF p_descricao_intervencao IS NULL OR TRIM(p_descricao_intervencao) = '' THEN
        RAISE EXCEPTION 'A descrição da intervenção é obrigatória e não pode ser vazia.';
    END IF;

    IF p_custo_estimado IS NOT NULL AND p_custo_estimado < 0 THEN
        RAISE EXCEPTION 'O custo estimado (%) não pode ser negativo.', p_custo_estimado;
    END IF;

    PERFORM 1
       FROM instituicao
      WHERE id_instituicao = p_id_instituicao_executora;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Instituição executora ID % não encontrada.', p_id_instituicao_executora;
    END IF;

    SELECT status_alerta, data_abertura
      INTO v_status_atual, v_data_abertura
      FROM alerta_risco
     WHERE id_alerta = p_id_alerta
       FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Alerta de risco ID % não encontrado.', p_id_alerta;
    END IF;

    IF v_status_atual = 'Resolvido' THEN
        RAISE EXCEPTION 'O alerta ID % já está com status Resolvido.', p_id_alerta;
    END IF;

    IF p_data_execucao < v_data_abertura::DATE THEN
        RAISE EXCEPTION 'Data de execução (%) não pode ser anterior à abertura do alerta (%).',
            p_data_execucao, v_data_abertura::DATE;
    END IF;

    v_resultado_limpo := NULLIF(TRIM(p_resultado_obtido), '');

    INSERT INTO acao_mitigacao (
        data_execucao,
        descricao_intervencao,
        custo_estimado,
        resultado_obtido,
        id_alerta,
        id_instituicao_executora
    ) VALUES (
        p_data_execucao,
        TRIM(p_descricao_intervencao),
        p_custo_estimado,
        v_resultado_limpo,
        p_id_alerta,
        p_id_instituicao_executora
    );

    SELECT COUNT(*)
      INTO v_acoes_pendentes
      FROM acao_mitigacao
     WHERE id_alerta = p_id_alerta
       AND (resultado_obtido IS NULL OR TRIM(resultado_obtido) = '');

    IF v_acoes_pendentes = 0 THEN
        v_novo_status := 'Resolvido';
    ELSE
        v_novo_status := 'Em Atendimento';
    END IF;

    IF v_novo_status <> v_status_atual THEN
        UPDATE alerta_risco
           SET status_alerta = v_novo_status
         WHERE id_alerta = p_id_alerta;
    END IF;
END;
$$;

REVOKE ALL ON PROCEDURE sp_registrar_mitigacao_e_baixar_alerta(
    INTEGER, INTEGER, DATE, TEXT, NUMERIC, TEXT
) FROM PUBLIC;


-- 3.2 Conclui uma ação de mitigação pendente e resolve o alerta se não houver outras pendências
CREATE OR REPLACE PROCEDURE sp_concluir_acao_mitigacao(
    p_id_acao          INTEGER,
    p_resultado_obtido TEXT,
    p_custo_estimado   NUMERIC(12,2) DEFAULT NULL
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_id_alerta       INTEGER;
    v_resultado_atual TEXT;
    v_resultado_limpo TEXT;
    v_status_alerta   VARCHAR(15);
    v_acoes_pendentes INTEGER;
BEGIN
    v_resultado_limpo := NULLIF(TRIM(p_resultado_obtido), '');

    IF v_resultado_limpo IS NULL THEN
        RAISE EXCEPTION 'O resultado obtido é obrigatório para concluir a ação de mitigação.';
    END IF;

    IF p_custo_estimado IS NOT NULL AND p_custo_estimado < 0 THEN
        RAISE EXCEPTION 'O custo estimado (%) não pode ser negativo.', p_custo_estimado;
    END IF;

    SELECT id_alerta, resultado_obtido
      INTO v_id_alerta, v_resultado_atual
      FROM acao_mitigacao
     WHERE id_acao = p_id_acao
       FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Ação de mitigação ID % não encontrada.', p_id_acao;
    END IF;

    IF v_resultado_atual IS NOT NULL AND TRIM(v_resultado_atual) <> '' THEN
        RAISE EXCEPTION 'A ação de mitigação ID % já foi concluída anteriormente.', p_id_acao;
    END IF;

    UPDATE acao_mitigacao
       SET resultado_obtido = v_resultado_limpo,
           custo_estimado   = COALESCE(p_custo_estimado, custo_estimado)
     WHERE id_acao = p_id_acao;

    SELECT status_alerta
      INTO v_status_alerta
      FROM alerta_risco
     WHERE id_alerta = v_id_alerta
       FOR UPDATE;

    SELECT COUNT(*)
      INTO v_acoes_pendentes
      FROM acao_mitigacao
     WHERE id_alerta = v_id_alerta
       AND (resultado_obtido IS NULL OR TRIM(resultado_obtido) = '');

    IF v_acoes_pendentes = 0 AND v_status_alerta <> 'Resolvido' THEN
        UPDATE alerta_risco
           SET status_alerta = 'Resolvido'
         WHERE id_alerta = v_id_alerta;
    END IF;
END;
$$;

REVOKE ALL ON PROCEDURE sp_concluir_acao_mitigacao(
    INTEGER, TEXT, NUMERIC
) FROM PUBLIC;