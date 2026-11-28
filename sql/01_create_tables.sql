-- 01_create_tables.sql
-- criação das 10 tabelas do modelo relacional em postgreSQL
-- pré-requisito: estar conectado ao banco de dados 'gestao_biodiversidade'

-- ============================================================================
-- parte 1: tabelas base (sem fks externas)
-- ============================================================================

create table instituicao (
    id_instituicao integer generated always as identity,
    nome           varchar(150) not null,
    cnpj           char(14)     not null,
    tipo_orgao     varchar(20)  not null,

    constraint pk_instituicao primary key (id_instituicao),
    constraint uq_instituicao_cnpj unique (cnpj),
    constraint ck_instituicao_cnpj_formato check (cnpj ~ '^[0-9]{14}$'),
    constraint ck_instituicao_tipo_orgao check (
        tipo_orgao in ('Universidade', 'Órgão Público', 'ONG')
    )
);

create table area_preservacao (
    id_area      integer       generated always as identity,
    nome_area    varchar(150)  not null,
    categoria_uc varchar(30)   not null,
    bioma        varchar(20)   not null,
    uf           char(2)       not null,
    hectares     numeric(12,2) not null,

    constraint pk_area_preservacao primary key (id_area),
    constraint ck_area_categoria_uc check (
        categoria_uc in ('Parque Nacional', 'Reserva Biológica', 'APA')
    ),
    constraint ck_area_bioma check (
        bioma in (
            'Amazônia',
            'Caatinga',
            'Cerrado',
            'Mata Atlântica',
            'Pampa',
            'Pantanal'
        )
    ),
    constraint ck_area_uf check (
        uf in (
            'AC', 'AL', 'AP', 'AM', 'BA', 'CE', 'DF', 'ES', 'GO',
            'MA', 'MT', 'MS', 'MG', 'PA', 'PB', 'PR', 'PE', 'PI',
            'RJ', 'RN', 'RS', 'RO', 'RR', 'SC', 'SP', 'SE', 'TO'
        )
    ),
    constraint ck_area_hectares check (hectares > 0)
);

create table especie (
    id_especie         integer      generated always as identity,
    nome_cientifico    varchar(150) not null,
    nome_popular       varchar(100) null,
    familia_taxonomica varchar(80)  not null,
    status_iucn        char(2)      not null,
    dieta_principal    varchar(30)  null,

    constraint pk_especie primary key (id_especie),
    constraint uq_especie_nome_cientifico unique (nome_cientifico),
    constraint ck_especie_status_iucn check (status_iucn in ('VU', 'EN', 'CR'))
);

-- ============================================================================
-- parte 2: tabelas com fks para instituicao, area_preservacao e especie
-- ============================================================================

create table pesquisador (
    id_pesquisador integer      generated always as identity,
    nome           varchar(150) not null,
    cpf            char(11)     not null,
    registro_crbio varchar(20)  null,
    email          varchar(150) not null,
    id_instituicao integer      not null,

    constraint pk_pesquisador primary key (id_pesquisador),
    constraint uq_pesquisador_cpf unique (cpf),
    constraint uq_pesquisador_registro_crbio unique (registro_crbio),
    constraint uq_pesquisador_email unique (email),
    constraint ck_pesquisador_cpf_formato check (cpf ~ '^[0-9]{11}$'),
    constraint ck_pesquisador_email_formato check (email ~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'),
    constraint fk_pesquisador_instituicao foreign key (id_instituicao)
        references instituicao (id_instituicao)
        on delete restrict
);

create table gestao_area (
    id_instituicao       integer     not null,
    id_area              integer     not null,
    data_inicio_gestao   date        not null,
    papel_responsabilidade varchar(30) not null,

    constraint pk_gestao_area primary key (id_instituicao, id_area),
    constraint ck_gestao_area_papel check (
        papel_responsabilidade in (
            'Gestor Principal',
            'Cogestor',
            'Fiscalização',
            'Pesquisa'
        )
    ),
    constraint fk_gestao_area_instituicao foreign key (id_instituicao)
        references instituicao (id_instituicao)
        on delete restrict,
    constraint fk_gestao_area_area foreign key (id_area)
        references area_preservacao (id_area)
        on delete restrict
);

create table dispositivo_monitoramento (
    id_dispositivo     integer     generated always as identity,
    codigo_patrimonio  varchar(30) not null,
    tipo_equipamento   varchar(25) not null,
    status_operacional varchar(15) not null default 'Ativo',
    id_area            integer     not null,

    constraint pk_dispositivo_monitoramento primary key (id_dispositivo),
    constraint uq_dispositivo_codigo_patrimonio unique (codigo_patrimonio),
    constraint ck_dispositivo_tipo_equipamento check (
        tipo_equipamento in (
            'Armadilha Fotográfica',
            'Colar GPS',
            'Drone',
            'Observação Direta'
        )
    ),
    constraint ck_dispositivo_status_operacional check (
        status_operacional in ('Ativo', 'Em Manutenção', 'Inativo')
    ),
    constraint fk_dispositivo_area foreign key (id_area)
        references area_preservacao (id_area)
        on delete restrict
);

create table monitoramento_populacional (
    id_monitoramento   integer     generated always as identity,
    ano_referencia     smallint    not null,
    trimestre          smallint    not null,
    populacao_estimada integer     not null,
    metodo_estimativa  varchar(60) not null,
    id_especie         integer     not null,
    id_area            integer     not null,

    constraint pk_monitoramento_populacional primary key (id_monitoramento),
    constraint uq_monitoramento_especie_area_periodo unique (
        id_especie,
        id_area,
        ano_referencia,
        trimestre
    ),
    constraint ck_monitoramento_ano check (ano_referencia between 1900 and 2100),
    constraint ck_monitoramento_trimestre check (trimestre between 1 and 4),
    constraint ck_monitoramento_populacao check (populacao_estimada >= 0),
    constraint fk_monitoramento_especie foreign key (id_especie)
        references especie (id_especie)
        on delete restrict,
    constraint fk_monitoramento_area foreign key (id_area)
        references area_preservacao (id_area)
        on delete restrict
);

-- ============================================================================
-- parte 3: operação de campo, alertas e mitigação
-- ============================================================================

create table avistamento (
    id_avistamento        bigint        generated always as identity,
    data_hora             timestamptz   not null,
    latitude              numeric(9,6)  not null,
    longitude             numeric(9,6)  not null,
    quantidade_individuos integer       not null default 1,
    evidencia_url         varchar(500)  null,
    id_especie            integer       not null,
    id_pesquisador        integer       null,
    id_dispositivo        integer       not null,
    id_area               integer       null,

    constraint pk_avistamento primary key (id_avistamento),
    constraint ck_avistamento_latitude check (latitude between -34 and 6),
    constraint ck_avistamento_longitude check (longitude between -74 and -28),
    constraint ck_avistamento_quantidade check (quantidade_individuos > 0),
    constraint fk_avistamento_especie foreign key (id_especie)
        references especie (id_especie)
        on delete restrict,
    constraint fk_avistamento_pesquisador foreign key (id_pesquisador)
        references pesquisador (id_pesquisador)
        on delete restrict,
    constraint fk_avistamento_dispositivo foreign key (id_dispositivo)
        references dispositivo_monitoramento (id_dispositivo)
        on delete restrict,
    constraint fk_avistamento_area foreign key (id_area)
        references area_preservacao (id_area)
        on delete restrict
);

create table alerta_risco (
    id_alerta       integer     generated always as identity,
    data_abertura   timestamptz not null default now(),
    tipo_ameaca     varchar(25) not null,
    nivel_gravidade varchar(10) not null,
    status_alerta   varchar(15) not null default 'Aberto',
    id_avistamento  bigint      not null,

    constraint pk_alerta_risco primary key (id_alerta),
    constraint ck_alerta_tipo_ameaca check (
        tipo_ameaca in (
            'Desmatamento',
            'Caça Ilegal',
            'Incêndio',
            'Espécie Fora de Área'
        )
    ),
    constraint ck_alerta_nivel_gravidade check (
        nivel_gravidade in ('Médio', 'Alto', 'Crítico')
    ),
    constraint ck_alerta_status check (
        status_alerta in ('Aberto', 'Em Atendimento', 'Resolvido')
    ),
    constraint fk_alerta_avistamento foreign key (id_avistamento)
        references avistamento (id_avistamento)
        on delete restrict
);

create table acao_mitigacao (
    id_acao                  integer       generated always as identity,
    data_execucao            date          not null,
    descricao_intervencao    text          not null,
    custo_estimado           numeric(12,2) null,
    resultado_obtido         text          null,
    id_alerta                integer       not null,
    id_instituicao_executora integer       not null,

    constraint pk_acao_mitigacao primary key (id_acao),
    constraint ck_acao_custo_estimado check (
        custo_estimado is null or custo_estimado >= 0
    ),
    constraint fk_acao_alerta foreign key (id_alerta)
        references alerta_risco (id_alerta)
        on delete restrict,
    constraint fk_acao_instituicao_executora foreign key (id_instituicao_executora)
        references instituicao (id_instituicao)
        on delete restrict
);