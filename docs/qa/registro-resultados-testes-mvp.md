# Registro de Resultados de Testes — Wayfinder MVP

Preencha este arquivo durante ou após a execução do [roteiro-testes-mvp.md](./roteiro-testes-mvp.md).
Quando enviar este documento de volta no chat, os blocos estruturados abaixo permitem leitura direta e triagem imediata dos achados.

- **Valores aceitos em `Status`:** `PENDENTE` | `PASSOU` | `FALHOU` | `BLOQUEADO` | `NA`
- **Valores aceitos em `Severidade`:** `-` | `CRITICA` | `ALTA` | `MEDIA` | `BAIXA`
- **Convenção:** sempre que marcar `FALHOU` ou `BLOQUEADO` na tabela, preencha o `Bug ID` (ex.: `BUG-01`) e adicione um bloco correspondente na seção `4. Registro de Bugs e Achados`.

---

## 1. Metadados da Execucao

- data_execucao: YYYY-MM-DD
- testador: ""
- ambiente_url: https://wayfinder-dsv.homologacao-app.com.br/ (DSV) | https://wayfinder-hml.homologacao-app.com.br/ (HML)
- branch_ou_commit: develop (DSV) | release (HML)
- navegador_desktop: ""
- dispositivo_android: ""
- versao_android_apk: wayfinder-android-debug.apk
- dispositivo_ios: ""

---

## 2. Resumo dos Casos de Teste

| ID | Bloco | Caso | Plataforma | Status | Severidade | Bug ID | Observacao |
| --- | --- | --- | --- | --- | --- | --- | --- |
| CT-01 | A | Portal DSV, telemetria e links publicados | Web | PENDENTE | - | - | - |
| CT-02 | B | Provisionamento de Redes e Admin da Rede | Web | PENDENTE | - | - | - |
| CT-03 | B | Lojas, Operadores da Loja e isolamento RBAC | Web | PENDENTE | - | - | - |
| CT-04 | C | Assistente de Corredores, grade 0,25 m e validacao | Web | PENDENTE | - | - | - |
| CT-05 | C | Fundo Imagem/PDF e calibracao em dois pontos | Web | PENDENTE | - | - | - |
| CT-06 | C | Ancoras, desativacao sem reuso, publicacao e PDFs A4 | Web | PENDENTE | - | - | - |
| CT-07 | D | Catalogo da Rede, fotos S3 e importacao CSV | Web | PENDENTE | - | - | - |
| CT-08 | D | Alocacoes, disponibilidade, CSV e rollback | Web | PENDENTE | - | - | - |
| CT-09 | D | Modo Campo: camadas, ajuste 0,25 m e bipagem EAN | Web / Mobile | PENDENTE | - | - | - |
| CT-10 | E | Selecao de Loja sem login, QR, busca offline e cache | Web / Mobile | PENDENTE | - | - | - |
| CT-11 | E | Fallback sem alocacao, fila outbox e Demandas | Web / Mobile | PENDENTE | - | - | - |
| CT-12 | F | Rota A*, multi-alocacao e controles 2D simulados | Web | PENDENTE | - | - | - |
| CT-13 | F | Camera AR simulada, minimapa, troca AR/2D e chegada | Web | PENDENTE | - | - | - |
| CT-14 | G | Instalacao APK Android, permissao camera e fallback 2D | Android | PENDENTE | - | - | - |
| CT-15 | G | Impressao A4 papel fosco e trena na regua 10,0 cm | Campo | PENDENTE | - | - | - |
| CT-16 | G | Leitura AprilTag NDK, seta 3D ARCore e sessao 5+ min | Android | PENDENTE | - | - | - |
| CT-17 | G | Fallback automatico AR para 2D com lente coberta >= 3 s | Android | PENDENTE | - | - | - |
| CT-18 | G | Piloto iOS ARKit + RealityKit (opcional) | iOS | PENDENTE | - | - | - |

---

## 3. Metricas de Campo (CT-15 a CT-18)

- regua_10cm_medida_cm: ""
- papel_fosco_e_borda_branca_intacta: ""
- distancia_leitura_ancora_m: ""
- tempo_leitura_ancora_s: ""
- duracao_sessao_continua_min: ""
- suavizacao_seta_ao_relocalizar_ok: ""
- erro_chegada_estimado_m: ""
- tempo_fallback_2d_camera_coberta_s: ""
- erro_max_images_travamento_ou_crash: ""

---

## 4. Registro de Bugs e Achados

*(Copie o bloco abaixo para cada bug encontrado e incremente `BUG-01`, `BUG-02`, ...; se não houver bugs, deixe vazio ou marque `status_bug: SEM_OCORRENCIA`.)*

### BUG-01
- status_bug: TEMPLATE
- ct_relacionado: CT-00
- severidade: MEDIA
- plataforma: Web | Android | iOS | API
- tela_ou_endpoint: ""
- passos_reproducao:
  1. ""
  2. ""
- resultado_esperado: ""
- resultado_obtido: ""
- evidencia_ou_log: ""

### BUG-02
- status_bug: TEMPLATE
- ct_relacionado: CT-00
- severidade: MEDIA
- plataforma: Web | Android | iOS | API
- tela_ou_endpoint: ""
- passos_reproducao:
  1. ""
  2. ""
- resultado_esperado: ""
- resultado_obtido: ""
- evidencia_ou_log: ""

---

## 5. Veredito Final

- aprovado_para_prd: PENDENTE
- bloqueios_abertos: 0
- resumo_geral: ""
- proximas_acoes_solicitadas: ""
