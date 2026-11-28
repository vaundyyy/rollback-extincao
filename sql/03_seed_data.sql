-- 03_seed_data.sql
-- Carga inicial (massa de dados) para teste do modelo em PostgreSQL
-- SGBD alvo: PostgreSQL
-- Pré-requisito: executar após 01_create_tables.sql e 02_indexes.sql

-- ============================================================================
-- 1. BLOCO 1: INSTITUIÇÕES, ÁREAS DE PRESERVAÇÃO, GESTÃO E PESQUISADORES
-- ============================================================================

insert into instituicao (nome, cnpj, tipo_orgao) values
    ('Instituto Chico Mendes de Conservação da Biodiversidade', '08829974000194', 'Órgão Público'),
    ('Universidade de São Paulo', '63025530000104', 'Universidade'),
    ('Instituto Onça-Pintada', '04123456000189', 'ONG');

insert into area_preservacao (nome_area, categoria_uc, bioma, uf, hectares) values
    ('Parque Nacional do Iguaçu', 'Parque Nacional', 'Mata Atlântica', 'PR', 185262.50),
    ('Reserva Biológica do Gurupi', 'Reserva Biológica', 'Amazônia', 'MA', 271196.80),
    ('APA da Chapada do Araripe', 'APA', 'Caatinga', 'CE', 1062632.00);

insert into gestao_area (id_instituicao, id_area, data_inicio_gestao, papel_responsabilidade) values
    (1, 1, '2015-03-10', 'Gestor Principal'),
    (2, 1, '2021-08-01', 'Pesquisa'),
    (1, 2, '2018-05-20', 'Gestor Principal'),
    (3, 3, '2022-02-15', 'Cogestor');

insert into pesquisador (nome, cpf, registro_crbio, email, id_instituicao) values
    ('Marina Silva', '12345678901', 'CRBio-01-45892', 'marina.silva@icmbio.gov.br', 1),
    ('Rafael Mendes', '23456789012', 'CRBio-01-78210', 'rafael.mendes@usp.br', 2),
    ('Camila Rocha', '34567890123', null, 'camila.rocha@oncapintada.org.br', 3);

-- ============================================================================
-- 2. BLOCO 2: ESPÉCIES AMEAÇADAS E DISPOSITIVOS DE MONITORAMENTO
-- ============================================================================

insert into especie (nome_cientifico, nome_popular, familia_taxonomica, status_iucn, dieta_principal) values
    ('Panthera onca', 'Onça-pintada', 'Felidae', 'VU', 'Carnívora'),
    ('Leontopithecus rosalia', 'Mico-leão-dourado', 'Callitrichidae', 'EN', 'Onívora'),
    ('Ararinha-cyanopsitta spixii', 'Ararinha-azul', 'Psittacidae', 'CR', 'Frugívora');

insert into dispositivo_monitoramento (codigo_patrimonio, tipo_equipamento, status_operacional, id_area) values
    ('PAT-IGU-AF-001', 'Armadilha Fotográfica', 'Ativo', 1),
    ('PAT-IGU-GPS-002', 'Colar GPS', 'Ativo', 1),
    ('PAT-GUR-DRN-003', 'Drone', 'Em Manutenção', 2),
    ('PAT-ARA-OBS-004', 'Observação Direta', 'Ativo', 3);

-- ============================================================================
-- 3. BLOCO 3: MONITORAMENTO POPULACIONAL, AVISTAMENTOS, ALERTAS E MITIGAÇÃO
-- ============================================================================

insert into monitoramento_populacional (
    ano_referencia,
    trimestre,
    populacao_estimada,
    metodo_estimativa,
    id_especie,
    id_area
) values
    (2025, 1, 48, 'Armadilha fotográfica - captura e recaptura', 1, 1),
    (2025, 2, 50, 'Armadilha fotográfica - captura e recaptura', 1, 1),
    (2025, 1, 320, 'Transecto linear', 2, 1),
    (2025, 1, 0, 'Busca ativa em área histórica', 3, 3);

-- Cenário 1: avistamento registrado por pesquisador dentro de área protegida
insert into avistamento (
    data_hora,
    latitude,
    longitude,
    quantidade_individuos,
    evidencia_url,
    id_especie,
    id_pesquisador,
    id_dispositivo,
    id_area
) values
    (
        '2026-03-14 08:30:00-03',
        -25.695000,
        -54.436000,
        1,
        'https://evidencias.biodiversidade.org/iguacu-001.jpg',
        1,
        1,
        1,
        1
    ),
    -- Cenário 2: registro automático via sensor (id_pesquisador nulo) fora de área protegida (id_area nulo)
    (
        '2026-04-02 22:15:00-03',
        -25.410000,
        -54.120000,
        1,
        'https://evidencias.biodiversidade.org/gps-colar-002.gpx',
        1,
        null,
        2,
        null
    ),
    -- Cenário 3: avistamento com quantidade padrão (default 1) e evidência nula
    (
        '2026-05-10 14:05:00-03',
        -7.230000,
        -39.410000,
        2,
        null,
        2,
        3,
        4,
        3
    );

insert into alerta_risco (
    data_abertura,
    tipo_ameaca,
    nivel_gravidade,
    status_alerta,
    id_avistamento
) values
    (
        '2026-04-02 22:20:00-03',
        'Espécie Fora de Área',
        'Alto',
        'Aberto',
        2
    ),
    (
        '2026-03-14 10:00:00-03',
        'Caça Ilegal',
        'Crítico',
        'Em Atendimento',
        1
    );

insert into acao_mitigacao (
    data_execucao,
    descricao_intervencao,
    custo_estimado,
    resultado_obtido,
    id_alerta,
    id_instituicao_executora
) values
    (
        '2026-04-03',
        'Rastreamento remoto do colar GPS e contato com propriedades vizinhas para evitar conflito.',
        1850.00,
        'Indivíduo monitorado em deslocamento seguro',
        1,
        1
    ),
    (
        '2026-03-15',
        'Ronda preventiva intensificada na trilha e retirada de armadilhas ilegais.',
        null,
        null,
        2,
        1
    );