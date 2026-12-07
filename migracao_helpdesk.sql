-- =====================================================================
-- Migracao helpdesk (MySQL) -> CNSHUB (Protheus ZA1/ZA2)
-- Guardar: vai rodar de novo em producao.
-- Banco MySQL: helpdesk  |  datas gravadas como texto AAAAMMDD
-- De-para estado -> ZA1_STATUS:
--   1 Pendente Apia -> '4' | 2 Fechado -> '6' | 3 Pendente TOTVS -> '4' | 4 Pendente Cliente -> '5'
--   (numeracao 12/2026; o CNSMIGRA grava 1 Incompleto sem cliente e 2 Sem Resp. sem tecnico)
-- =====================================================================


-- ---------------------------------------------------------------------
-- 1) HISTORICO: anotacoes que tem OS  -> anotacoes_os.csv
--    OS ligada pela data: OS do mesmo chamado na mesma data da anotacao.
--    Chamado com 2 OS no mesmo dia = anotacao sai 1x por OS.
-- ---------------------------------------------------------------------
SELECT a.chamado_id     AS ZA2_IDCH,
       o.os             AS ZA2_OS,
       a.sequencia      AS SEQ,
       a.data_anotacao  AS ZA2_DATA,
       a.hora_anotacao  AS ZA2_HORA,
       a.inserido_por   AS ZA2_CONSUL,
       a.descricao      AS ZA2_DESCRI
FROM helpdesk.anotacoes a
JOIN helpdesk.chamado_responsavel_os o
  ON o.chamado_id = a.chamado_id
 AND o.data_os    = a.data_anotacao
 AND o.cancelada  = 0
ORDER BY a.chamado_id, a.sequencia;


-- ---------------------------------------------------------------------
-- 2) HISTORICO: chamados dessas anotacoes  -> chamados_os.csv
-- ---------------------------------------------------------------------
SELECT c.id              AS ZA1_IDCH,
       c.assunto         AS ZA1_ASSUNT,
       x.cliente_id      AS ZA1_CLIENT,
       c.loja_cliente    AS ZA1_LOJA,
       c.nome_cliente    AS ZA1_NOME,
       c.enviado_de      AS ZA1_EMAIL,
       c.responsavel     AS ZA1_CONSUL,
       c.data_abertura   AS ZA1_DATA,
       CASE c.estado WHEN 1 THEN '4' WHEN 2 THEN '6' WHEN 3 THEN '4' WHEN 4 THEN '5' END AS ZA1_STATUS,
       c.projeto         AS ZA1_PROJ,
       c.tarefa          AS ZA1_TAREFA,
       c.chamado_externo AS CHAMADO_CLIENTE,
       c.chamados_totvs  AS CHAMADO_TOTVS,
       c.descricao       AS ZA1_ANOT
FROM helpdesk.chamados c
JOIN (SELECT o.chamado_id, MAX(o.cliente_id) AS cliente_id
        FROM helpdesk.chamado_responsavel_os o
        JOIN helpdesk.anotacoes a
          ON a.chamado_id = o.chamado_id AND a.data_anotacao = o.data_os
       WHERE o.cancelada = 0
       GROUP BY o.chamado_id) x ON x.chamado_id = c.id
ORDER BY c.id;


-- ---------------------------------------------------------------------
-- 3) ENTRAM NO NOVO: chamados com anotacao com OS, ou nao fechados abertos a partir de 01/11/26
--    Lidos pelo U_CNSMIGRA (CNSMIGRA.TLPP). Rodar 3.0 + 3a + 3b JUNTOS na mesma aba (F9):
--    as tabelas temporarias so existem na conexao.
--    Textos: CR/LF/;/aspas viram #CR# #LF# #PV# #AS# (MySQL antigo sem TO_BASE64) - o ADVPL desfaz.
--    Exportar: CSV, UTF-8, separador ;  ->  3a = chamados_novos.csv | 3b = anotacoes_novas.csv
--    Trocar a data de corte em producao se mudar.
-- ---------------------------------------------------------------------

USE helpdesk;

-- 3.0) De-para tecnico: id MySQL -> AA1_CODTEC (temporaria)
DROP TEMPORARY TABLE IF EXISTS tmp_tec;
CREATE TEMPORARY TABLE tmp_tec (id INT PRIMARY KEY, codtec CHAR(6));
INSERT INTO tmp_tec VALUES
 (1,'000016'),(2,'000109'),(3,'000048'),(4,'000020'),(6,'000054'),(7,'000064'),
 (8,'000001'),(9,'000042'),(10,'000089'),(11,'000004'),(12,'000027'),
 (13,'000102'),  -- CONFERIR: Gustavo Condack(000102) ou Kloh(000088)
 (14,'000069'),(15,'000074'),(16,'000010'),(17,'000033'),(18,'000039'),(19,'000021'),
 (20,'000090'),(21,'000106'),(22,'000112'),(23,'000095'),
 (24,'000104'),  -- CONFERIR: Paulo Cesar Ribeiro = PAULO CESAR CUNHA?
 (25,'000050'),(26,'000024'),(28,'000022'),(29,'000029'),
 (30,'000085'),  -- CONFERIR: Adriana Barros = DRIKA BARROS?
 (32,'000110'),
 (33,'000120'),  -- CONFERIR: Raquel Pimentel = RAQUEL CASTRO?
 (34,'000108'),(35,'000121'),(36,'000115'),(37,'000096'),(38,'000073'),(39,'000125'),
 (40,'000126'),(42,'000077'),(44,'000132'),
 (45,'000133'),  -- CONFERIR: Rujany 000133 ou 000134
 (46,'000135'),(47,'000137'),(48,'000138'),(49,'000139'),(50,'000060'),(51,'000140');

-- nome (anotacoes.inserido_por) -> id
DROP TEMPORARY TABLE IF EXISTS tmp_nome;
CREATE TEMPORARY TABLE tmp_nome AS
SELECT nome, MIN(responsavel_id) AS id
FROM helpdesk.chamado_responsavel_os GROUP BY nome;

-- ids que entram: (tem anotacao com OS - qualquer data) OU (nao fechado E aberto a partir de 01/11/26)
DROP TEMPORARY TABLE IF EXISTS tmp_ids;
CREATE TEMPORARY TABLE tmp_ids (id INT PRIMARY KEY);
INSERT IGNORE INTO tmp_ids
SELECT DISTINCT o.chamado_id
FROM helpdesk.chamado_responsavel_os o
JOIN helpdesk.anotacoes a ON a.chamado_id = o.chamado_id AND a.data_anotacao = o.data_os
WHERE o.cancelada = 0;
INSERT IGNORE INTO tmp_ids
SELECT id FROM helpdesk.chamados
WHERE estado <> 2 AND data_abertura >= '20261101';

-- 3a) chamados_novos.csv  (loja_cliente = LLCCCCCC: 2 de loja + 6 do A1_COD)
SELECT c.id                                          AS ID_LEGADO,
       REPLACE(REPLACE(REPLACE(REPLACE(c.assunto, CHAR(13), '#CR#'), CHAR(10), '#LF#'), ';', '#PV#'), '"', '#AS#')       AS ASSUNTO_TXT,
       RIGHT(TRIM(c.loja_cliente), 6)                AS A1_COD,
       LEFT(TRIM(c.loja_cliente), 2)                 AS A1_LOJA,
       t.codtec                                      AS CONSUL,
       c.data_abertura                               AS DATA,
       CASE c.estado WHEN 1 THEN '4' WHEN 2 THEN '6' WHEN 3 THEN '4' WHEN 4 THEN '5' END AS STATUS,
       c.projeto                                     AS PROJ,
       c.tarefa                                      AS TAREFA,
       c.chamado_externo                             AS CH_CLIENTE,
       c.chamados_totvs                              AS CH_TOTVS,
       REPLACE(REPLACE(REPLACE(REPLACE(c.descricao, CHAR(13), '#CR#'), CHAR(10), '#LF#'), ';', '#PV#'), '"', '#AS#')     AS DESCRI_TXT
FROM helpdesk.chamados c
JOIN tmp_ids x ON x.id = c.id
LEFT JOIN tmp_tec t ON t.id = c.responsavel
ORDER BY c.id;

-- 3b) anotacoes_novas.csv  (todas desses chamados, com ou sem OS, logs inclusive)
SELECT a.chamado_id                                  AS ID_LEGADO,
       a.sequencia                                   AS SEQ,
       (SELECT MIN(o.os) FROM helpdesk.chamado_responsavel_os o
         WHERE o.chamado_id = a.chamado_id AND o.data_os = a.data_anotacao
           AND o.cancelada = 0)                      AS OS,
       a.data_anotacao                               AS DATA,
       a.hora_anotacao                               AS HORA,
       t.codtec                                      AS CONSUL,
       a.inserido_por                                AS NOME,
       REPLACE(REPLACE(REPLACE(REPLACE(a.descricao, CHAR(13), '#CR#'), CHAR(10), '#LF#'), ';', '#PV#'), '"', '#AS#')     AS DESCRI_TXT
FROM helpdesk.anotacoes a
JOIN tmp_ids x ON x.id = a.chamado_id
LEFT JOIN tmp_nome n ON n.nome = a.inserido_por
LEFT JOIN tmp_tec  t ON t.id   = n.id
ORDER BY a.chamado_id, a.sequencia;


-- ---------------------------------------------------------------------
-- 4) PARA OS TECNICOS: anotacoes sem OS (tecnico trabalhou e nao fez OS)
--    Tira o log automatico do sistema (Estado/Responsavel/Cliente alterado).
--    Corte a partir de 01/11 - trocar se quiser outro periodo.
-- ---------------------------------------------------------------------
SELECT a.inserido_por   AS TECNICO,
       a.chamado_id     AS CHAMADO,
       c.nome_cliente   AS CLIENTE,
       c.assunto        AS ASSUNTO,
       a.data_anotacao  AS DATA,
       a.hora_anotacao  AS HORA,
       LEFT(a.descricao, 500) AS ANOTACAO
FROM helpdesk.anotacoes a
JOIN helpdesk.chamados c ON c.id = a.chamado_id
WHERE a.data_anotacao >= '20261101'
  AND NOT EXISTS (SELECT 1 FROM helpdesk.chamado_responsavel_os o
                   WHERE o.chamado_id = a.chamado_id
                     AND o.data_os    = a.data_anotacao
                     AND o.cancelada  = 0)
  AND a.descricao NOT REGEXP '^[[:space:]]*(O (Estado|Responsavel|Cliente|Projeto|Tarefa) foi alterado[^<]*<br>[[:space:]]*)+$'
ORDER BY a.inserido_por, a.data_anotacao, a.hora_anotacao;
