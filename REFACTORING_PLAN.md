# Plano de Refatoração e Simplificação — Market Local / Wayfinder

Auditoria técnica completa do repositório realizada frente às diretrizes de **Simplicidade e Economia de Código** de [AGENTS.md](./AGENTS.md), `CODING_STANDARDS.md`, princípios KISS/YAGNI, ADRs e especificações do MVP.

> **Nota de escopo:** Este documento é exclusivamente um diagnóstico e plano de ação. Nenhum arquivo de código-fonte, teste ou configuração foi alterado nesta etapa. O objetivo é reduzir complexidade acidental, eliminar duplicação e corrigir desvios latentes **sem quebrar regras de negócio, controles de segurança ou contratos entre API, Flutter Web/Mobile e AR nativo** às vésperas da primeira entrega.

---

## 1. Diagnóstico Geral do Projeto

### 1.1 Panorama Quantitativo

| Camada / Área | Escopo Principal | Volume Auditado | Testes Atuais |
|---|---|---:|---:|
| **App Flutter (`apps/app/lib/` + `test/` + YAML)** | UI Comprador, Painel Admin, Editor 2D, Offline SQLite/Web, Ponte AR | `28.550` linhas (`15.826` lib / `6.505` test; inclui `4.565` lib + `1.621` test de `planta_core`) | `34` Flutter + `42` `planta_core` |
| **Backend API (`services/api/`)** | Fastify, Auth/RBAC, Multi-Rede, Planta, Catálogo, Alocações, Demandas, Sync Público | `13.437` linhas TS (`9.151` `src/` / `4.286` `tests/`), `51` rotas | `33` (`11` suítes Vitest) |
| **Núcleo AprilTag C99 (`packages/wayfinder_apriltag_core/`)** | Detector AprilTag 3 + `solvePnP` 6DoF | `797` linhas próprias (`675` C + `122` build) + `16.769` linhas vendored `.c` (`+ .h`) | `4` (C99) |
| **Adapter AR Android (`apps/app/android/`)** | ARCore, SceneView/Filament, JNI C++, Extractor YUV | `1.735+` linhas main (`1.580` Kotlin + `155` JNI C++ + `27` CMake) + `633` testes | `12` (JUnit4) |
| **Adapter AR iOS (`apps/app/ios/Runner/`)** | ARKit, RealityKit, Method/EventChannels | `717` linhas Swift/bridging (`692` em `WayfinderAr/`) | `0` úteis (`RunnerTests.swift` template) |
| **Portal Estático & Docs (`apps/portal-dsv/`, `docs/`, raiz)** | Portal DSV, ADRs, Guias de Agentes, Roteiro/Registro QA | `1.184` portal HTML + `631` docs/config | — |

- **Total de testes automatizados verificados no repositório:** **`125` testes** (`33` API + `42` `planta_core` + `4` C99 + `34` Flutter + `12` Android Kotlin).

### 1.2 Fontes de Requisitos Auditadas

- **GitHub:** `0` issues abertas/fechadas (`gh issue list`); `1` PR mesclado (`#1` — `ef3ebbf`, restrição de escuta da API em loopback).
- **Backlog local do MVP (`.scratch/market-local-mvp-impl/issues/`):** issues `#01` a `#12` concluídas e `#13` (`ready-for-human`, piloto presencial em loja).
- **Arquitetura e contratos:** `GLOSSARY.md`, `CODING_STANDARDS.md`, [ADR 0001](./docs/adr/0001-posicionamento-indoor-e-captura-planta.md) e [ADR 0002](./docs/adr/0002-stack-tecnologica-mvp.md).

### 1.3 Pontos Fortes a Preservar Integralmente

1. **Segurança e isolamento multi-tenant:** RBAC em 3 papéis (`admin_plataforma`, `admin_rede`, `operador_loja`) com isolamento por `rede_id` e `loja_ids`, JWT curto + refresh token rotativo com revogação de família, `HOST=127.0.0.1` no ambiente DSV/HML e banco/bucket isolados para testes (`market_local_test` / `market-local-media-test`).
2. **Arquitetura AR conforme ADR 0002:** zero plugins AR comunitários no `pubspec.yaml`; leitura de luminância/frame bruto integralmente no lado nativo; transporte leve via Platform Channels.
3. **Núcleo geométrico e offline-first funcionais:** `planta_core` sem dependências externas (puro Dart), cache SQLite/`drift` + driver em memória para Flutter Web `--wasm`, outbox idempotente e roteamento A*.
4. **Cobertura comportamental sólida:** os testes existentes testam contratos reais (HTTP/Postgres/S3 na API, `CustomPainter`/controllers no Flutter e state machine no Android) — quase não há testes puramente cosméticos.

### 1.4 Principais Focos de Dívida Técnica

1. **Código vendored morto em C99:** `10` arquivos `.c` e `9` `.h` da `third_party/apriltag/common/` (`6.275` linhas) compilados incondicionalmente em todas as builds Android (3 ABIs) e iOS sem nenhum símbolo alcançável.
2. **Silos copy-paste por feature no Flutter e na API:** `6` clientes HTTP e `6` classes `*ApiException` independentes (com bug de charset UTF-8 vs Latin-1), `6` cópias de `UuidSchema`, `6` helpers `send*Result`, `5` cópias idênticas de stubs de teste e blocos repetidos de `_disposed`/`_runBusy`.
3. **Duplicação cross-platform no AR nativo:** `5` funções matemáticas de pose 6DoF→Planta e seta 3D (`~195` linhas) e a máquina de estados VIO reimplementadas em Swift e Kotlin, gerando desvios reais no iOS (risco de `NaN`, flood de 60 Hz em eventos VIO e scan duplo desnecessário de famílias AprilTag).
4. **God files no Flutter:** `planta_editor_screen.dart` (`1.938` LOC), `store_local_repository.dart` (`1.049` LOC) e `admin_panel_screen.dart` (`963` LOC) acumulam formulários repetitivos, leak de `http.Client()` e N+1 de leitura/decode JSON na busca offline.
5. **Workaround nativo para acoplamento de UI:** `HeadlessArCoreRunner.kt` (`~345` linhas) existe para contornar o fato de `NavigationController.isArViewActive` só montar o `PlatformView` após a 1ª calibração — e descarta o `calibrationOffset` na transição.

---

## 2. Distinção entre Requisitos do MVP e Excessos (YAGNI)

| Artefato / Funcionalidade | Decisão | Justificativa Baseada nos Requisitos |
|---|---|---|
| **Controles AR simulados Web** (`Ler Ancora`, `Andar +2m`, `Desviar 3m`, `Perda VIO (3s)`) em `navigation_2d_screen.dart` | **MANTER** (em escopo) | Exigidos pelas issues `#09` e `#10` para validação de drift, recálculo A* e fallback em Web/emulador. |
| **`_WebMemoryStorageDriver`** em `store_local_repository.dart` | **MANTER** (em escopo) | Obrigatório para rodar o fluxo do Comprador em Flutter Web (`--wasm`), onde `dart:io`/SQLite nativo não existem (`#01`, `#03`, `#07`). |
| **Guarda de saída GPS (`> 100 m` por `> 30 s`)** em `navigation_engine.dart` | **MANTER** (em escopo) | Requisito explícito da issue `#10`. |
| **`wf_apriltag_estimate_pose_from_corners`** em `wayfinder_apriltag.h` | **MANTER** (em escopo) | Requisito explícito da issue `#11` para validação de `solvePnP` com cantos sintéticos nos testes C99. |
| **Suporte às duas famílias (`tagStandard41h12` e `tag36h11`)** | **MANTER** (em escopo) | Ambas são selecionáveis pelo usuário em `planta_editor_screen.dart:1588-1592` e previstas na ADR 0001. |
| **`GET /catalogo/produtos/:produtoId/foto/:variant`** e interface `ObjectStorage` | **MANTER** (em escopo) | Exigidos pelos critérios de aceite da issue `#05` (mesmo sem uso direto na UI admin). |
| **`jose` (JWT) e `@aws-sdk/client-s3` (S3/MinIO)** | **MANTER** na pré-entrega | Crypto JWT e assinatura SigV4 manuais aumentariam risco de segurança/regressão sem ganho funcional. |
| **`buyer-flush-outbox-btn`** em `buyer_search_screen.dart` | **MANTER** | Gatilho manual de reconexão exercitado por `buyer_fallback_outbox_test.dart:200` (`#08`). |
| **`apps/portal-dsv/index.html`** (`1.184` LOC) no repositório de código | **FORA DE ESCOPO / YAGNI** | Não consta em nenhuma issue `#01`–`#13`; `0` referências no build; métricas obsoletas (`27` API tests / `8c731ab`), alegação falsa de `ETag`, credenciais/IPs hardcoded e divergente do portal HML. |
| **`packages/wayfinder_apriltag_core/Package.swift`** (`41` LOC) | **FORA DE ESCOPO / ÓRFÃO** | Xcode (`project.pbxproj`) compila os `.c` diretamente e não referencia esse pacote; deployment target já divergiu (`iOS 15` vs `13`). |
| **4 endpoints REST sem chamador no Flutter** (`GET /auth/me`, `GET /lojas/:lojaId`, `GET /catalogo/produtos/:produtoId`, `GET /lojas/:lojaId/planta/versoes`) | **YAGNI** | Criados por simetria REST; o app Flutter nunca os chama (`login`/`refresh` já trazem `account`, `GET /planta` já traz `versoes`). |
| **Cards demo hardcoded da Issue #01** em `apps/app/lib/main.dart:67-70, 132-190` | **SCALING LEGADO** | Mostram loja/corredor fictícios (`Rede Horizonte`, `14,5 m`) na tela inicial do produto final. |
| **Formulário manual de coordenadas em pixels** em `_ReferenceCalibrationDialog` (`planta_editor_screen.dart:1780-1934`) | **YAGNI** | Issue `#03` exige calibração em 2 pontos no canvas (`ref-start-ruler-btn`); os 4 campos manuais (`X/Y px`) não são usados nem nos 3 testes de calibração. |
| **`HeadlessArCoreRunner.kt` + controle de epochs** (`~345` LOC) | **WORKAROUND (Pós-piloto)** | Não pedido na `#12`; existe só porque o Flutter oculta o `PlatformView` antes da 1ª calibração — e hoje zera o `calibrationOffset` ao trocar para a `ARSceneView`. |

---

## 3. Catálogo Detalhado de Achados (`RF-01` a `RF-22`)

### 3.1 Baixo Risco de Regressão

#### RF-01 — Remoção de código morto vendored e manifests órfãos em C99/NDK/Xcode
- **Categoria:** Código morto / Dependências elimináveis / Duplicação de build
- **Localização:**
  - `packages/wayfinder_apriltag_core/third_party/apriltag/common/`: `10` arquivos `.c` mortos (`3.991` LOC: `getopt.c`, `image_u8x4.c`, `pam.c`, `pjpeg-idct.c`, `pjpeg.c`, `pthreads_cross.c`, `string_util.c`, `unionfind.c`, `zarray.c`, `zhash.c`) + `9` headers `.h` nunca incluídos (`2.284` LOC: `doubles.h`, `doubles_floats_impl.h`, `floats.h`, `getopt.h`, `image_u8x4.h`, `pam.h`, `pjpeg.h`, `string_util.h`, `zhash.h`). *(Confirmado por fechamento `nm -g` a partir de `wayfinder_apriltag.c.o` no build `x86_64` NDK; manter `unionfind.h`, `zarray.h`, `pthreads_cross.h`, `image_u8x3.c` e `pnm.c` pois são referenciados por `apriltag.c` / `apriltag_quad_thresh.c`.)*
  - `packages/wayfinder_apriltag_core/CMakeLists.txt:7-9` (`file(GLOB ... common/*.c)`).
  - `packages/wayfinder_apriltag_core/Makefile:2, 11-31` (`-Ithird_party/apriltag/common` não utilizado + 10 `.c` mortos).
  - `packages/wayfinder_apriltag_core/Package.swift:1-41` (órfão).
  - `apps/app/ios/Runner.xcodeproj/project.pbxproj:30,35,37-39,41-42,45,47-48` (+ `HEADER_SEARCH_PATHS` `:531,720,752`).
  - `apps/app/android/app/src/main/cpp/CMakeLists.txt:25-26` (`log` nunca usada; `m` redundante com `PUBLIC m` em `packages/wayfinder_apriltag_core/CMakeLists.txt:31`) e `apps/app/android/app/build.gradle.kts:33` (`-std=c++17` redundante com `CXX_STANDARD 17`).
- **Justificativa técnica:** Todos os builds Android (3 ABIs) e iOS estão compilando e empacotando 10 módulos CLI/JPEG/PAM da biblioteca upstream sem nenhum chamador.
- **Proposta de simplificação:** Excluir os 19 arquivos não alcançáveis de `third_party/apriltag/common/`, substituir `file(GLOB)` por lista explícita dos 11 `.c` necessários em `CMakeLists.txt`/`Makefile`/`project.pbxproj`, apagar `Package.swift`, remover `log` e `m` extras no CMake JNI e `-std=c++17` duplicado no Gradle.
- **Prioridade:** `P1 — Pré-entrega`
- **Risco de regressão:** **Baixo**
- **Estimativa de redução:** **~6.360 linhas** (`6.275` vendored + `~85` build/pbxproj/Package.swift) e compilação NDK/Xcode mais rápida.
- **Estratégia de validação:** `make native-test` (`4/4` testes C99) e `./gradlew :app:testDebugUnitTest :app:assembleDebug` dentro do container `flutter` verificando geração de `libwayfinder_apriltag_jni.so` para `arm64-v8a`, `armeabi-v7a` e `x86_64`.

#### RF-02 — Limpeza de campos write-only, micro-abstrações e duplicação interna no AR nativo
- **Categoria:** Código morto / Abstrações desnecessárias / Duplicação / Complexidade
- **Localização:**
  - `packages/wayfinder_apriltag_core/include/wayfinder_apriltag.h:43-44,47` & `src/wayfinder_apriltag.c:87-91,124`: `wf_tag_pose_result_t.{tag_size_meters, corners_px, pose_error}` nunca lidos.
  - `apps/app/android/app/src/main/cpp/wayfinder_apriltag_jni.cpp:12,95-96,101,127,141-142` + `WayfinderAprilTagBridge.kt:73-74,119` + `WayfinderArModels.kt:60-84`: variável morta `is_copy`; `std::vector` no heap para `<= 16` itens; campos `poseError` e `obliqueAngleDeg` serializados no stride 17 e ignorados; `equals`/`hashCode` manuais de 22 linhas sem uso.
  - `WayfinderArModels.swift:6,24` & `WayfinderArModels.kt:18,36,42`: campo `WayfinderAnchorPlacement.codigo` parseado e nunca lido.
  - `WayfinderRealityKitView.swift:31,41`: `sessionManager` armazenado e nunca lido.
  - `WayfinderArSessionManager.swift:123,128`: atribuição redundante `cfg.min_consistent_frames = 2` (já é default em `wayfinder_apriltag.c:178`).
  - `WayfinderArModels.kt:124-127` & `WayfinderArSessionControllerTest.kt:63-71`: singleton `ArCoreAvailabilityMapper` (1 linha) + teste tautológico de igualdade de enum; `StubDetectorBackend.{resetCalls, closed}` (`:17,20,34,38`) nunca asseridos.
  - `WayfinderArSessionController.kt:3-9,72-116,216-220,303-308,317-377`: 2 `fun interface` de método único substituíveis por lambdas/aliases; duplicação do bloco de reset em `start()`/`onPlatformViewReattached()`; 3× recálculo inline de `updateLookAhead`; branches idênticos `PAUSED`/`STOPPED` em `evaluateTrackingState()`.
  - `WayfinderArPlatformView.kt:56-61` vs `HeadlessArCoreRunner.kt:203-208`: bloco `Config` ARCore duplicado.
  - `LuminanceExtractor.kt:22-54`: 3 tipos (`CameraPlaneSource`, `CameraImageSource`, `AndroidCameraImageSource`) alocando 2 objetos por frame apenas para testes JVM.
  - `apps/app/ios/RunnerTests/RunnerTests.swift:1-12`: teste template vazio sem asserções.
- **Justificativa técnica:** Elimina cerimônia e alocações por frame (`std::vector` JNI e wrappers de `Image`) sem alterar qualquer comportamento observável nem o contrato Platform Channel.
- **Proposta de simplificação:** Remover campos/métodos mortos (reduzindo JNI `kResultStride` de `17` para `15` com arrays fixos em stack), trocar `ArCoreAvailabilityMapper` por comparação direta e remover o teste tautológico, substituir as `fun interface` por lambdas, extrair função pura `extractYPlane(ByteBuffer, ...)` em `LuminanceExtractor.kt`, e consolidar reset/look-ahead/`PAUSED|STOPPED` em `WayfinderArSessionController.kt`.
- **Prioridade:** `P1 — Pré-entrega`
- **Risco de regressão:** **Baixo**
- **Estimativa de redução:** **~180–210 linhas** + eliminação de alocações JNI/Kotlin por frame.
- **Estratégia de validação:** `make native-test`, `testDebugUnitTest` (`WayfinderArSessionControllerTest`, `LuminanceExtractorTest`), `assembleDebug` e inspeção Swift.

#### RF-03 — Remoção de código morto em `packages/planta_core/` e `apps/app/lib/`
- **Categoria:** Código morto / Abstrações desnecessárias
- **Localização:**
  - `packages/planta_core/lib/src/domain_vocabulary.dart:16-21, 30-49` (`ConfiancaIndoor` duplicado de `TrackingConfidence`; `PlantaVersionRef` sem uso em produção — remover junto com as linhas `:41-46` de `planta_core_test.dart` que só testam esses 2 símbolos mortos).
  - `packages/planta_core/lib/src/planta_engine.dart:151-165` (`pixelToMetric` sem chamadores em produção; verificar `planta_validator_test.dart:101`) e `:713-746` (`buildWalkableGraph`, `findRoute`, `georefToLocalMetric`, `findNearestActiveAnchor` delegando 1-linha para `PlantaRouter` já exportado).
  - `packages/planta_core/lib/src/spatial_tracker.dart:73,76` (`_running` / `isRunning` write-only).
  - `packages/planta_core/lib/src/planta_models.dart:852-861` (`GeneratedPosicao.toJson`), `planta_validator.dart:44-52,66-70` (`ValidationIssue.toJson`, `ValidationReport.toJson`), `buyer_models.dart:121-134,287-297,325-331,357-368` (`*.toJson`, `primaryAlocacao`).
  - `packages/planta_core/lib/src/navigation_engine.dart:62,89` (`NavigationSnapshot.targetBearingRad` gravado 10× e nunca lido).
  - `packages/planta_core/lib/src/planta_routing.dart:47,54,70-71,128,201,205-207,211,407-435` (`traveledMeters`, `distanceTo`, `obstacleRects`, `openingNodes`/`posicaoNodes`/`anchorNodes` computados no grafo sem leitura em produção — conferir asserções em `planta_routing_test.dart:84-91`).
  - `apps/app/lib/design_system/wayfinder_tokens.dart:29` (`statusOkDark`); `alocacoes_api_client.dart:53-59,236-253` (`updateAlocacao` morto na interface, impl e 3 test stubs); `catalogo_models.dart:96-128,136,149-151,159` (`CsvPreviewRowItem`/`previewRows` nunca exibidos); `planta_canvas.dart:61,83,183,459,478,933` (`referenceContentType` nunca lido em `paint`); `planta_editor_screen.dart:852` (parâmetro `report` morto em `_buildRightInspector`); getters mortos em controllers (`catalogo_controller.dart:30,32`, `alocacoes_controller.dart:40,42-43`, `buyer_store_controller.dart:31,124-128`, `buyer_search_controller.dart:34,39`, `navigation_controller.dart:54`, `planta_editor_controller.dart:82,85`); e 6 campos DTO nunca lidos (`demandas_models.dart:20,22`, `planta_api_client.dart:93-94,200`, `alocacoes_models.dart:163-164`, `catalogo_models.dart:177`, `buyer_models.dart:525`).
- **Justificativa técnica:** Símbolos especulativos e restos de refatorações anteriores aumentam o custo cognitivo e poluem interfaces/stubs de teste sem entrega de valor.
- **Proposta de simplificação:** Remover os símbolos, métodos `toJson()` sem uso e campos mortos; se `PlantaRouter` for o ponto público ou interno, evitar manter duas superfícies idênticas (`PlantaEngine` vs `PlantaRouter`).
- **Prioridade:** `P1 — Pré-entrega`
- **Risco de regressão:** **Baixo**
- **Estimativa de redução:** **~310 linhas** em `planta_core` e `apps/app`.
- **Estratégia de validação:** `make planta-test` (`dart analyze` + `42/42`) e `make app-test` (`flutter analyze` + `34/34`).

#### RF-04 — Limpeza de exports internos, interface única e arquivos ultra-finos na API
- **Categoria:** Código morto / Abstrações desnecessárias / Duplicação pontual
- **Localização:**
  - `71` exports em `services/api/src/` com `0` importadores externos: `infra/database.ts:4-7` (`DatabaseHealthChecker`), `domain/planta-engine.ts` (`19` exports internos `:3..318`), e `51` tipos internos em `app.ts`, `auth-service.ts`, `rbac.ts`, `env.ts`, `admin-service.ts`, `alocacoes-service.ts`, `catalogo-service.ts`, `csv-parser.ts`, `demandas-service.ts`, `loja-access.ts`, `planta-service.ts`, `public-store-service.ts`, `object-storage.ts`.
  - `services/api/src/domain/catalogo-service.ts:122-128` redeclara `isPgUniqueViolation` já exportada em `infra/database.ts:20-27`.
  - `services/api/src/domain/planta-service.ts:909-917` vs `:1025`: assinatura do retorno de `rollbackToVersion` omite `retired_anchor_codes` já devolvido em runtime.
  - `services/api/src/domain/alocacoes-service.ts`: `if (!auth.success) return err(auth.error);` reembrulha o `Result` `10` vezes (`:419..859`) em vez de `return auth;`.
  - `services/api/src/http/cors.ts` (`19` LOC, 1 chamador em `app.ts:63`) e `services/api/src/auth/password.ts` (`14` LOC, 2 wrappers 1-linha de `bcryptjs`).
  - `services/api/pnpm-workspace.yaml:4-8`: chave legada `onlyBuiltDependencies` duplicando `allowBuilds`.
- **Justificativa técnica:** Reduz superfície pública artificial, remove helper duplicado e corrige inconsistência de tipagem sem mudar comportamento HTTP ou SQL.
- **Proposta de simplificação:** Remover `export` dos símbolos internos, excluir `DatabaseHealthChecker` incorporando `ping`/`close` em `DatabaseClient`, reutilizar `isPgUniqueViolation` de `database.ts`, corrigir o tipo de retorno de `rollbackToVersion`, retornar `auth` diretamente e inline/simplificar `cors.ts` e `onlyBuiltDependencies`.
- **Prioridade:** `P1 — Pré-entrega`
- **Risco de regressão:** **Baixo**
- **Estimativa de redução:** **~70 linhas** + forte redução de superfície exportada.
- **Estratégia de validação:** `make api-test` (`tsc --noEmit` + `33/33` testes).

#### RF-05 — Consolidação de schemas Valibot, validação de `lojaId` e tratamento de erro HTTP na API
- **Categoria:** Duplicação / Abstrações desnecessárias / Complexidade excessiva
- **Localização:**
  - Schemas repetidos em `services/api/src/routes/`: `UuidSchema` (`6×`: `admin-routes.ts:7`, `alocacoes-routes.ts:10`, `catalogo-routes.ts:10`, `demandas-routes.ts:6`, `planta-routes.ts:14`, `public-store-routes.ts:11`); `NonEmptyTextSchema`/`NonEmptyIdSchema` (`5×`); `PositiveIntParamSchema` (`2×`: `alocacoes-routes.ts:12-18`, `planta-routes.ts:16-22`); `FotoVariantSchema` (`2×`); `CsvContentBodySchema` (`2×`); `List*QuerySchema` (`2×`).
  - Parse repetido `v.safeParse(UuidSchema, request.params.lojaId)` + `400` + `setTraceContext`: `28` ocorrências em 5 arquivos de rotas.
  - `6` helpers `send*Result` (`admin-routes.ts`, `catalogo-routes.ts`, `alocacoes-routes.ts`, `planta-routes.ts`, `public-store-routes.ts`, além de `send` inline em `demandas-routes.ts`) + `9` tipos de erro equivalentes (`DomainError`, `CatalogoDomainError`, `AlocacoesDomainError`, `PlantaDomainError`, `DemandasDomainError`, `PublicStoreError`, `LojaAccessError`, `AuthFailure`, `AuthError`).
  - `services/api/src/app.ts:61-98,118-131`: `WeakMap<object, RequestTraceMeta>` e injeção manual de `setTraceContext` em 7 módulos de rotas.
- **Justificativa técnica:** Cada arquivo de rotas reimplementa o mesmo encanamento HTTP, inflando funções (`registerPlantaRoutes` com `308` LOC, `registerAlocacoesRoutes` com `285` LOC, `registerCatalogoRoutes` com `207` LOC).
- **Proposta de simplificação:** Criar um módulo enxuto `src/http/route-helpers.ts` com schemas comuns (`UuidSchema`, `CsvContentBodySchema`, `PositiveIntParamSchema`, `FotoVariantSchema`), um helper `parseLojaId(request, reply)` / `sendResult(reply, result)` e um tipo `HttpError` unificado; usar `app.decorateRequest` do Fastify para o trace context (`rede_id`, `loja_id`).
- **Prioridade:** `P2 — Curto prazo`
- **Risco de regressão:** **Baixo** (preserva exatamente os mesmos payloads JSON e status HTTP testados pelas 11 suítes).
- **Estimativa de redução:** **~300–350 linhas**.
- **Estratégia de validação:** `make api-test` (todas as 33 suítes cobrindo 400/401/403/404/409/422/502).

#### RF-06 — Decomposição e remoção de duplicação SQL/CSV nos services da API
- **Categoria:** Duplicação / Complexidade excessiva (>500 LOC por arquivo, >100 LOC por função)
- **Localização:**
  - `services/api/src/domain/alocacoes-service.ts` (`1.313` LOC): contém mapeador redundante `buildAlocacaoRecord`/`mapAlocacaoRow` (`:239-278`, snake→camel→snake), pruning de 5 versões (`:1123-1134`) duplicado com `planta-service.ts:364-380`, e parser CSV (`:983-1022`) duplicado com `catalogo-service.ts:533-573`.
  - `services/api/src/domain/planta-service.ts` (`1.253` LOC): lista de 14 colunas `PlantaRow` repetida `11×` (`:473..1163`); pipeline de versão duplicado entre `publishPlanta` (`:837-879`) e `rollbackToVersion` (`:974-1026`); `saveDraft` (`154` LOC); `syncAnchorCodes` (`129` LOC); `deactivateAnchor` (`104` LOC); `getAnchorsPdf` e `getEntryPosterPdf` (`:1145-1160, 1225-1242`) refazem `JOIN lojas` mesmo já tendo os dados de `authorizeLojaAccess`.
  - `services/api/src/domain/catalogo-service.ts` (`783` LOC): lista de 14 colunas `ProdutoSqlRow` repetida `6×`; catch `DUPLICATE_CODIGO_INTERNO` duplicado (`:306-315` e `:371-380`); `previewCsv` (`114` LOC) e `uploadFoto` (`101` LOC).
  - `services/api/src/domain/public-store-service.ts` (`562` LOC): `sanitizePublishedDocument` (`:146-150`) e montagem de `georreferenciamento` (`:302-311`) duplicam `stripReferenceForSnapshot` e `rowToGeoref` de `planta-service.ts`.
  - `services/api/src/domain/planta-engine.ts` (`1.011` LOC): `validatePlantaDocument` com `207` LOC (`:805-1011`).
- **Justificativa técnica:** Arquivos acima de 1.000 linhas misturam persistência SQL, regras de versionamento, parser CSV e montagem de snapshot, dificultando manutenção e revisão de blast radius.
- **Proposta de simplificação:** Extrair helpers SQL/CSV locais compartilhados (colunas `PLANTA_COLUMNS` / `PRODUTO_COLUMNS`, `pruneLastVersions`, `readCsvTable`, `commitPlantaVersion`, `rowToGeoref`), quebrar `validatePlantaDocument` em 5 validadores coesos e separar módulos CSV quando o arquivo exceder ~600 linhas.
- **Prioridade:** `P2 — Curto prazo`
- **Risco de regressão:** **Baixo**
- **Estimativa de redução:** **~220–280 linhas** líquidas + redução de tamanho médio de funções para <60 LOC.
- **Estratégia de validação:** `make api-test` (especialmente `planta.test.ts`, `ancoras-pdf.test.ts`, `catalogo.test.ts`, `alocacoes.test.ts`, `public-stores.test.ts`).

#### RF-07 — Remoção de dependências triviais no Flutter e devDependency no Node 24
- **Categoria:** Dependências elimináveis
- **Localização:**
  - `apps/app/pubspec.yaml:12`: `cupertino_icons: ^1.0.8` (`0` referências em `lib/` e `test/`).
  - `apps/app/pubspec.yaml:15`: `path: ^1.9.1` (1 único uso em `apps/app/lib/offline/store_local_executor_io.dart:5,16`, já com `dart:io`).
  - `apps/app/pubspec.yaml:18`: `sqlite3: ^2.7.5` (0 imports diretos; resolvida transitivamente via `drift` — conferir `flutter test` em ambiente Linux/Docker).
  - `services/api/package.json:9,28`: `tsx` (usado apenas em `"dev": "tsx watch src/server.ts"`), substituível por `node --watch src/server.ts` no Node `v24.22.3` após converter ~19 constructor parameter properties para campos explícitos.
- **Justificativa técnica:** Reduz peso do bundle Web/APK (`CupertinoIcons.ttf`), número de dependências diretas e elimina `tsx` + `esbuild` + `pnpm-workspace.yaml` no backend.
- **Proposta de simplificação:** Remover `cupertino_icons` e `path` imediatamente (Onda 1); validar remoção da entrada direta `sqlite3` e troca de `tsx` por `node --watch` na sequência.
- **Prioridade:** `P1 — Pré-entrega` (`cupertino_icons`/`path`) · `P2 — Curto prazo` (`sqlite3`/`tsx`)
- **Risco de regressão:** **Baixo**
- **Estimativa de redução:** `3` dependências no `pubspec.yaml` + `tsx`/`esbuild` no backend (`pnpm-workspace.yaml` zerado).
- **Estratégia de validação:** `make verify-all` + `pnpm --dir services/api run dev` (teste manual de boot com `node --watch`).

#### RF-08 — Deduplicação de DTOs, controllers e infraestrutura interna no Flutter
- **Categoria:** Duplicação / Abstrações desnecessárias
- **Localização:**
  - Classes idênticas repetidas: `*DownloadedFile` (`catalogo_models.dart:182-190`, `alocacoes_models.dart:403-411`, `planta_api_client.dart:203-211`), `CsvLineError` (`catalogo_models.dart:79-94` vs `alocacoes_models.dart:332-347`), e `AnchorDeactivateResult`/`PlantaDraftSaveResult` idênticos dentro de `planta_api_client.dart:123-159`.
  - `String.fromEnvironment('API_BASE_URL', ...)` repetido `6×` (`main.dart:18-21` e `admin_panel_screen.dart:510,762,787,809,835`) com alocação de novo `Http*ApiClient` + `http.Client()` não fechado a cada clique de navegação.
  - Boilerplate `_disposed` / `_safeNotifyListeners` / `_runBusy` repetido em `7–8` controllers (`admin`, `catalogo`, `alocacoes`, `campo`, `planta_editor`, `buyer_store`, `buyer_search`, `navigation`).
  - `sealed class PlantaBlock` (`packages/planta_core/lib/src/planta_models.dart:244-340`) sem getters `double get x; double get y;`, forçando switches de 6 ramos em `planta_engine.dart:614-637`, `planta_canvas.dart:324-333`, `modo_campo_screen.dart:275-282` e `planta_editor_screen.dart:1077-1120`.
  - `NavigationSnapshot` em `navigation_engine.dart:172-622` sem `copyWith` (`10` construtores de 25 campos).
  - `PlatformSpatialTracker` (`navigation/platform_spatial_tracker.dart:73-127`): 4 blocos `try/catch (PlatformException/MissingPluginException)` idênticos.
  - `apps/app/lib/planta_editor/reference_file_picker*.dart` e `file_downloader*.dart`: usados por 4 módulos diferentes e declarando duas interfaces quase idênticas (`ReferenceFilePicker` e `AcceptedFilePicker` em `reference_file_picker.dart:19-28`), duplicando argumentos em `AdminPanelScreen`.
- **Justificativa técnica:** Elimina leaks de socket HTTP na navegação do painel admin e corta centenas de linhas repetitivas de boilerplate em Dart/Flutter.
- **Proposta de simplificação:** Unificar `DownloadedFile`, `CsvLineError` e `PlantaMutationResult`; centralizar `appApiBaseUrl` + `http.Client` compartilhado; criar mixin `SafeChangeNotifier` (com `runBusy`); expor `x`/`y` em `PlantaBlock`; adicionar `NavigationSnapshot.copyWith`; extrair `_invokeIgnorePlatformErrors` em `PlatformSpatialTracker`; unificar `AcceptedFilePicker` em local compartilhado.
- **Prioridade:** `P2 — Curto prazo`
- **Risco de regressão:** **Baixo**
- **Estimativa de redução:** **~430–490 linhas** + correção de leak de `http.Client()`.
- **Estratégia de validação:** `make planta-test` + `make app-test`.

#### RF-09 — Simplificação de telas extensas (`planta_editor_screen.dart` e irmãs)
- **Categoria:** Complexidade excessiva / YAGNI / Duplicação de UI
- **Localização:**
  - `apps/app/lib/planta_editor/planta_editor_screen.dart` (`1.938` LOC): formulário YAGNI de 4 campos de pixels manuais (`Ponto A X/Y`, `Ponto B X/Y` + `ref-apply-btn`) em `_ReferenceCalibrationDialog` (`:1780-1934`); bloco `_clearDecodedImage` copiado `4×` (`:98-187`); largura/altura repetida `3×` e campo Label `3×` em `_BlockInspectorForm` (`:1329-1550`).
  - `apps/app/lib/planta_editor/planta_editor_controller.dart:631-702`: lógica de confirmação HTTP `409` duplicada entre `saveDraft` e `publish`.
  - `apps/app/lib/planta_editor/planta_canvas.dart:943`: `Paint()` repetido por tipo de bloco (`_drawFilledStrokedRect`).
  - `apps/app/lib/navigation/navigation_2d_screen.dart` (`700` LOC): constrói `ArTopHudOverlay`, `ArMinimapOverlay` e `ArrivalCardOverlay` duplicados em 2–3 lugares (`:284-344,392-403`), omite `siglaRede: manifest.siglaRede` no `RedeLojaBadge` (`:177-181`, deixando `'RH'` hardcoded) e duplica matemática de bounding-box/projeção com `_MinimapPainter` (`ar_camera_widgets.dart:478-508`).
  - `apps/app/lib/buyer/buyer_search_screen.dart` (`838` LOC): duplica carregamento assíncrono de foto e subtítulo entre `_BuyerProductCard`, `_BuyerProductDetailSheet` e `_BuyerProductThumbnail`.
  - `apps/app/lib/catalogo/catalogo_produtos_screen.dart:534-624` & `catalogo_controller.dart:154-224` vs `alocacoes_loja_screen.dart:508-589` & `alocacoes_controller.dart:198-275`: card e estado de importação CSV praticamente idênticos.
  - Cartões/banners de erro e status repetidos em 6 telas administrativas.
- **Justificativa técnica:** Reduz o maior arquivo do projeto (`planta_editor_screen.dart`, 1.938 LOC) mantendo intactos os `Key(...)` usados por UI e testes, além de corrigir a omissão de `siglaRede` na tela de navegação 2D.
- **Proposta de simplificação:** Remover campos manuais de pixels em `_ReferenceCalibrationDialog` mantendo o fluxo 2-pontos no canvas; extrair `_clearDecodedImage()`, `_dimsRow()`, `_saveDraftInternal()`, `_drawFilledStrokedRect()`, helpers de overlay/projeção em `navigation_2d_screen.dart`, `CsvImportCard` compartilhado e componente de banner/card reutilizando `design_system/`.
- **Prioridade:** `P2 — Curto prazo`
- **Risco de regressão:** **Baixo**
- **Estimativa de redução:** **~580–650 linhas**.
- **Estratégia de validação:** `make app-test` (especialmente `planta_editor_test.dart`, `navigation_2d_test.dart`, `navigation_ar_flow_test.dart`, `catalogo_produtos_test.dart`, `alocacoes_loja_test.dart`).

#### RF-10 — Remoção de N+1 SQL/JSON na busca offline e limpeza de assinatura em `StoreLocalRepository`
- **Categoria:** Complexidade excessiva / Desempenho / Abstração inadequada
- **Localização:**
  - `apps/app/lib/buyer/buyer_search_controller.dart:211-225` + `apps/app/lib/offline/store_local_repository.dart:984-1026` (`findMatchingSection`).
  - `apps/app/lib/offline/store_local_repository.dart:24,167,228,611,788,848` (`bool Function()? testFailMidTransaction`).
- **Justificativa técnica:** Para cada produto sem alocação retornado na busca, `BuyerSearchController._runSearch()` consulta o SQLite e faz `jsonDecode` inteiro de `PlantaDocument` repetidamente — mesmo já tendo `store.planta.documento` carregado em memória. Além disso, um callback exclusivo de teste vaza na assinatura pública de `syncStore`.
- **Proposta de simplificação:** Mover a correspondência de seção para função pura sobre `PlantaDocument` já em memória no controller (eliminando N+1 queries e JSON decodes) e manter a simulação de falha transacional restrita à seam de driver interno de teste.
- **Prioridade:** `P2 — Curto prazo`
- **Risco de regressão:** **Baixo**
- **Estimativa de redução:** **~40–60 linhas** + ganho direto de latência na busca offline.
- **Estratégia de validação:** `make app-test` (`store_local_repository_test.dart`, `buyer_flow_test.dart`, `buyer_fallback_outbox_test.dart`).

#### RF-11 — Consolidação de stubs de teste duplicados no Flutter
- **Categoria:** Duplicação em testes (preservando 100% dos testes comportamentais)
- **Localização:**
  - `5` cópias idênticas de `AdminApiClient` stub (`69` LOC cada): `planta_editor_test.dart:29-98`, `catalogo_produtos_test.dart:15-83`, `alocacoes_loja_test.dart:15-83`, `modo_campo_test.dart:15-83`, `admin_demandas_test.dart:13-81`.
  - `6` stubs separados de `BuyerSyncApiClient`: `store_local_repository_test.dart:9`, `buyer_flow_test.dart:25`, `buyer_fallback_outbox_test.dart:12`, `navigation_2d_test.dart:13`, `navigation_ar_flow_test.dart:12`, `platform_spatial_tracker_test.dart:13`.
  - `3` stubs de `AlocacoesApiClient` e `2` de `PlantaApiClient`.
- **Justificativa técnica:** Qualquer alteração futura em um contrato de interface obriga editar até 6 stubs idênticos manualmente; centralizar fakes configuráveis em `apps/app/test/support/` respeita DRY sem remover ou enfraquecer nenhuma asserção comportamental. *(Observação do `AGENTS.md`: respeitar isolamento local se houver regra contrária — neste caso os stubs são idênticos dentro da mesma suíte `apps/app/test/`.)*
- **Proposta de simplificação:** Extrair `test/support/fake_admin_api_client.dart` e `test/support/fake_buyer_sync_api_client.dart` configuráveis por callbacks/dados.
- **Prioridade:** `P2 — Curto prazo`
- **Risco de regressão:** **Baixo**
- **Estimativa de redução:** **~725–875 linhas** em `apps/app/test/`.
- **Estratégia de validação:** `make app-test` (`34/34` passando sem alteração nas asserções).

#### RF-12 — Avaliação de 4 endpoints REST especulativos sem consumidor
- **Categoria:** Funcionalidades além dos requisitos (YAGNI)
- **Localização:**
  - `GET /auth/me` (`auth-routes.ts:91-99`, `auth-service.ts:102-116`)
  - `GET /lojas/:lojaId` (`admin-routes.ts:143-159`, `admin-service.ts:298-307`)
  - `GET /catalogo/produtos/:produtoId` (`catalogo-routes.ts:80-95`, `catalogo-service.ts:253-266`)
  - `GET /lojas/:lojaId/planta/versoes` (`planta-routes.ts:225-241`, `planta-service.ts:883-902`)
- **Justificativa técnica:** Nenhum desses 4 endpoints tem chamador em `apps/app/lib/` ou consta como requisito explícito nas issues `#01`–`#08` (existem apenas por simetria REST e são exercitados somente em testes da própria API).
- **Proposta de simplificação:** Remover se não houver previsão de integrador externo no MVP; caso haja cliente/integração externa futura prevista, manter como exceção documentada.
- **Prioridade:** `P2 — Curto prazo` *(depende de confirmação do usuário)*
- **Risco de regressão:** **Baixo** (desde que confirmado que não há cliente externo fora do app Flutter).
- **Estimativa de redução:** **~110–140 linhas** entre rotas, services e testes correspondentes.
- **Estratégia de validação:** `grep` de clientes + `make api-test`.

#### RF-13 — Limpeza de arquivos fora de escopo, comentários enganosos e higiene documental
- **Categoria:** Arquivos, comentários e documentação redundantes ou incorretos
- **Localização:**
  - **Comentário factualmente falso:** `apps/app/ios/Runner/WayfinderAr/WayfinderRealityKitView.swift:90` declara contorno escuro `#111315`, mas iOS cria apenas geometria `#D4FF00` (diferente do Android).
  - **Comentário matematicamente incorreto:** `apps/app/ios/Runner/WayfinderAr/WayfinderArModels.swift:59` chama `r[2], r[5], r[8]` de 3ª coluna de `R_tag_cam`, quando é a 3ª coluna de `R_cam_tag` (= 3ª linha de `R_tag_cam`). *(Conferir sinal/orientação em aparelho físico no piloto `#13`!)*
  - **Comentários óbvios / TODOs de template:** `platform_spatial_tracker.dart:79..126` (`8` linhas `// Ignora ...`), `navigation_2d_screen.dart:527-660` (`11` rótulos óbvios), `services/api/src/domain/pdf-generator.ts` (`9` comentários óbvios), `WayfinderArSessionManager.kt:214`, `WayfinderArPlatformView.kt:48`, `WayfinderArSessionManager.swift:253`, `apps/app/android/app/build.gradle.kts:18,20-21,47-48` (`TODO: Specify your own unique Application ID`), e `packages/planta_core/lib/src/planta_routing.dart:394-395`.
  - **Docs & portal fora de uso:** `apps/portal-dsv/index.html` (`1.184` LOC com `0` referências no repo, credenciais/IPs hardcoded, contagem defasada e menção falsa a `ETag`); `docs/agents/triage-labels.md:5,15` (texto de template upstream); `docs/qa/registro-resultados-testes-mvp.md:16-17` & `roteiro-testes-mvp.md` (mistura referência `dsv` + `release` e repete senha em texto claro).
- **Justificativa técnica:** Comentários errados induzem bug em manutenção AR; manter `apps/portal-dsv/index.html` no repo gera deriva com o portal servido em `/var/www/html/{dsv,hml}/wayfinder/` e expõe IPs/credenciais de DSV.
- **Proposta de simplificação:** Corrigir/remover comentários enganosos e redundantes; mover `apps/portal-dsv/index.html` para fora do repositório (ou removê-lo deixando os portais gerenciados pelo deploy); limpar texto template de `triage-labels.md` e alinhar metadados DSV vs HML nos docs de QA.
- **Prioridade:** `P1 — Pré-entrega` (comentários AR e limpeza leve) · `P2 — Curto prazo` (decisão sobre `portal-dsv`)
- **Risco de regressão:** **Baixo**
- **Estimativa de redução:** `~50` linhas de comentários + `1.184` linhas se `apps/portal-dsv/index.html` for retirado do repo.
- **Estratégia de validação:** `make verify-all` + revisão de diff documental.

#### RF-14 — Otimização localizada em `LuminanceExtractor.kt`, `WayfinderArPlugin.swift` e `resolveDisplayRotation`
- **Categoria:** Complexidade / Oportunidade de simplificação sem alteração de comportamento
- **Localização:**
  - `apps/app/android/app/src/main/kotlin/br/com/marketlocal/wayfinder_app/ar/LuminanceExtractor.kt:105-190`: aloca 2 buffers `ByteArray(w * h)` por frame quando `rotationDegrees != 0`.
  - `apps/app/ios/Runner/WayfinderAr/WayfinderArPlugin.swift:38-44`: retenção manual via `objc_setAssociatedObject` no `registry`.
  - `apps/app/android/.../WayfinderArSessionManager.kt:333-349`: `resolveDisplayRotation()` usa `windowManager.defaultDisplay` depreciado e faz fallback para `appContext.display` (que lança `UnsupportedOperationException` em `Application` context na API 30+).
- **Justificativa técnica:** Reduz pressão de GC no loop da câmera Android, substitui hack Objective-C frágil por ciclo de vida padrão do `FlutterPlugin` e corrige leitura de rotação de display.
- **Proposta de simplificação:** Fundir cópia + rotação do plano Y em passagem única no `LuminanceExtractor.kt`; registrar/reter `WayfinderArPlugin` de forma idiomática no `AppDelegate`/FlutterPlugin; usar `DisplayManager` / `WindowManager.currentWindowMetrics` seguro no `resolveDisplayRotation`.
- **Prioridade:** `P2 — Curto prazo`
- **Risco de regressão:** **Baixo**
- **Estimativa de redução:** **~35 linhas** + corte de 50% de alocação por frame em `LuminanceExtractor`.
- **Estratégia de validação:** `LuminanceExtractorTest`, `./gradlew :app:testDebugUnitTest :app:assembleDebug` e teste em dispositivo físico no `#13`.

---

### 3.2 Médio Risco de Regressão

#### RF-15 — Transporte HTTP compartilhado e `ApiException` única no Flutter (corrige bug UTF-8)
- **Categoria:** Duplicação / Complexidade / Consistência de erros
- **Localização:**
  - `6` clientes HTTP independentes: `admin_api_client.dart`, `catalogo_api_client.dart`, `alocacoes_api_client.dart`, `demandas_api_client.dart`, `planta_api_client.dart`, `buyer_sync_api_client.dart`.
  - `6` classes `*ApiException` + `47` ocorrências de `isUnauthorized` (`24+` chamadas em `AdminSessionController.runAuthenticated`).
- **Justificativa técnica:** Hoje existe bug real de encoding por causa da duplicação: `Admin`, `Catalogo`, `Alocacoes` e `Planta` usam `response.body` (decodifica como Latin-1 se faltar `charset=utf-8` no header), enquanto `Demandas` e `BuyerSync` usam `utf8.decode(response.bodyBytes)`. Além disso, `runAuthenticated` exige um predicate manual de 401 em toda chamada.
- **Proposta de simplificação:** Criar um `ApiHttpClient` compacto em `apps/app/lib/offline/` ou `shared/` (sem criar camada pesada — apenas `sendJson`, `sendBytes` e parsing consistente em UTF-8) + uma única `ApiException(statusCode, message, {code, details})`, eliminando o parâmetro `isUnauthorized:` e mantendo as interfaces de seam por domínio para testes.
- **Prioridade:** `P2 — Curto prazo`
- **Risco de regressão:** **Médio** (toca todos os módulos HTTP e seus blocos `catch` nos controllers).
- **Estimativa de redução:** **~370–410 linhas**.
- **Estratégia de validação:** `make app-test` (`34/34`), `make app-build-web` e smoke test manual de login/cadastro/planta/catálogo no Web WASM em `http://localhost:8083/`.

#### RF-16 — Unificação da matemática de pose 6DoF e seta 3D em C99 + paridade iOS↔Android
- **Categoria:** Duplicação cross-platform / Correção de desvios comportamentais
- **Localização:**
  - `WayfinderArModels.swift:37-105`, `WayfinderArSessionManager.swift:190-229, 279-304, 354-364`, `WayfinderRealityKitView.swift:62-86`.
  - `WayfinderPoseMath.kt:17-114`, `WayfinderArModels.kt:38`, `WayfinderArSessionController.kt:268-273, 317-377`.
- **Justificativa técnica:** As `5` funções matemáticas de transformação espacial (~195 linhas) e a lógica de degradação VIO estão duplicadas entre Swift e Kotlin e já apresentam **4 divergências concretas**:
  1. `WayfinderRealityKitView.swift:67-71` chama `simd_normalize` sem checar `fwdLen > 1e-6`, podendo produzir `NaN` se o usuário apontar a câmera na vertical;
  2. `WayfinderArSessionManager.swift:190-229` emite evento `"vio"` a ~60 Hz (sem throttle de `500 ms` presente no Android);
  3. iOS roda ambos os detectores (`41h12` e `36h11`) em todo frame mesmo quando a loja só usa 1 família, e usa o `sizeMeters` da 1ª âncora para todas;
  4. `WayfinderArModels.swift:28` não protege contra `sizeMeters <= 0`.
- **Proposta de simplificação:** Mover as 5 funções puras de transformação métrica e cálculo da seta look-ahead para funções C99 puras em `packages/wayfinder_apriltag_core/` com testes unitários em `test_wayfinder_apriltag.c`; no iOS, filtrar famílias ativas, aplicar guarda `sizeMeters > 0` / `fwdLen > 1e-6` e adicionar throttle de `500 ms` no VIO.
- **Prioridade:** `P2 — Curto prazo` (antes ou junto ao piloto `#13` em iOS)
- **Risco de regressão:** **Médio** (requer atenção à convenção de sinal direita/esquerda e eixos ARKit vs ARCore em teste real).
- **Estimativa de redução:** **~120 linhas** líquidas + eliminação dos 4 desvios no iOS.
- **Estratégia de validação:** novos testes geométricos em `make native-test`, `testDebugUnitTest` e validação em dispositivos iOS/Android reais (`#13`).

#### RF-17 — Remoção da vitrine demo da Issue #01 em `apps/app/lib/main.dart`
- **Categoria:** Funcionalidades além dos requisitos / Scaffolding legado
- **Localização:** `apps/app/lib/main.dart:67-70, 132-190` e `apps/app/test/design_system_test.dart:70-87`.
- **Justificativa técnica:** A tela inicial em produção exibe permanentemente um card simulado com `Rede Horizonte · Loja Centro · Planta v4`, `C04 ESQ · CAFÉS`, `ANC-05 CALIBRADA · 14,5 m` e `PlantaEngine.snapPoint(MetricPoint(11.18, 6.44))` — código de verificação da issue `#01` que confunde usuários reais do MVP.
- **Proposta de simplificação:** Remover o card demo da home em `main.dart` (deixando apenas o cabeçalho Wayfinder e os 2 fluxos reais: **Buscar Produtos (Sem Login)** e **Painel Administrativo**) e ajustar `design_system_test.dart` para montar `RedeLojaBadge`, `PosicaoSignagePill` e `HudPlateSurface` diretamente.
- **Prioridade:** `P1 — Pré-entrega`
- **Risco de regressão:** **Médio** (exige atualizar asserções do `design_system_test.dart` acopladas à tela inicial antiga).
- **Estimativa de redução:** **~60 linhas** em `main.dart`.
- **Estratégia de validação:** `make app-test` + `make app-build-web` e inspeção visual no `/app/`.

#### RF-18 — Simplificação da captura de `Image` no Android e eliminação de detecção duplicada por `sizeMeters`
- **Categoria:** Abstrações desnecessárias / Complexidade acidental
- **Localização:**
  - `apps/app/android/.../WayfinderArSessionManager.kt:63-69, 113, 181-236, 285-307` (`PendingImageTask`, `isSupported` síncrono em `startSession()`).
  - `apps/app/android/.../WayfinderArSessionController.kt:268-273`.
- **Justificativa técnica:**
  1. Manter `android.media.Image` vivo entre threads obriga `PendingImageTask : Runnable, AutoCloseable` e varredura no `shutdownNow()` para evitar leak de `maxImages`; copiar os bytes do plano Y sincronamente no callback e fechar `Image` no mesmo frame (como faz o iOS) simplifica o ciclo de vida.
  2. `startSession()` chama `isSupported()` síncrono antes da espera de `UNKNOWN_CHECKING`, podendo falhar prematuramente em dispositivos lentos ao consultar o Google Play Services for AR.
  3. Rodar `apriltag_detector_detect` uma vez por `(family, sizeMeters)` distinto multiplica o custo de CPU quando uma loja mistura placas de `12 cm` e `15 cm`: a detecção de quads só depende da `family`; apenas o `estimate_tag_pose` posterior depende de `sizeMeters`.
- **Proposta de simplificação:** Copiar o plano Y no callback da câmera em `finally { image.close() }` removendo `PendingImageTask`; usar `checkAvailability` assíncrono em `startSession()`; rodar `detector_detect` uma vez por `family` e resolver o `sizeMeters` por `tag_id` encontrado. *(Validar impacto de latência da cópia Y no thread GL da `ARSceneView` durante `#13`.)*
- **Prioridade:** `P2 — Curto prazo` (com validação Android real no `#13`)
- **Risco de regressão:** **Médio** (concorrência de câmera ARCore e ciclo de `maxImages`).
- **Estimativa de redução:** **~65–80 linhas** + menor uso de CPU em lojas com múltiplos tamanhos de tag.
- **Estratégia de validação:** `./gradlew :app:testDebugUnitTest :app:assembleDebug` + sessão contínua de `5+` minutos no dispositivo Android (`CT-16`).

#### RF-19 — Correção de inconsistências de persistência e contratos na API
- **Categoria:** Bugs latentes / Redundância de persistência
- **Localização:**
  - `services/api/src/domain/planta-service.ts:1088-1096` vs `:213-224` (`deactivateAnchor` calcula `COALESCE(MAX(tag_id)+1, 1)` sem respeitar limite `0..63` imposto por `syncAnchorCodes` — **potencial bug em lojas com muitas desativações**).
  - `services/api/src/domain/catalogo-service.ts:457` (retorna HTTP `400` em falha S3) vs `planta-service.ts:733` (`502`).
  - `services/api/src/domain/alocacoes-service.ts:103-109,472-478` (`EanLookupResult` duplica `disponivel_na_loja` e `alocacoes` na raiz e dentro de `produto`).
  - `services/api/src/infra/migrations.ts:26-27,67-71,89-92,127-140,150-153,183-187`: colunas `foto_url`/`miniatura_url` e `georref_*` redundantes com storage keys / JSONB, além de patches de transição pré-`#06`.
- **Justificativa técnica:** A falta da guarda `0..63` em `deactivateAnchor` pode gerar IDs inválidos para `36h11`/geração de PDF em lojas que rotacionam muitas placas; já remoção de colunas ou campos de resposta exige atenção ao contrato do Flutter e bancos já migrados.
- **Proposta de simplificação:** Aplicar imediatamente a correção do cap `0..63` compartilhando helper com `syncAnchorCodes` e alinhar erro S3 (`502`); deixar remoção de campos de resposta (`EanLookupResult`) ou colunas SQL (`migrations.ts`) somente após confirmar ausência de leitura no app/bancos vivos.
- **Prioridade:** `P1 — Pré-entrega` (bug `0..63`) · `P3 — Pós-piloto` (limpeza de schema/DTO)
- **Risco de regressão:** **Médio**
- **Estimativa de redução:** **~40–60 linhas** + prevenção de bug de `tag_id`.
- **Estratégia de validação:** `make api-test` + novo teste cobrindo desativação de âncoras no limite + verificação no app Flutter.

#### RF-20 — Avaliação de `bcryptjs` vs `node:crypto.argon2` (Node 24)
- **Categoria:** Dependências elimináveis
- **Localização:** `services/api/package.json:13` e `services/api/src/auth/password.ts` (`14` LOC).
- **Justificativa técnica:** Node `v24.22.3` possui `crypto.argon2` nativo (explicitamente aceito pela ADR 0002), porém bancos já provisionados em DSV (`market_local`) e HML (`market_local_hml`) possuem hashes `$2b$` do `bcryptjs`.
- **Proposta de simplificação:** **Manter `bcryptjs` até a 1ª entrega** (ou, se migrar futuramente, suportar verificação híbrida `$2*` → rehash para `$argon2id$` no login antes de remover `bcryptjs`). Recomenda-se **manter também `@aws-sdk/client-s3` e `jose`**.
- **Prioridade:** `P3 — Pós-piloto` (opcional)
- **Risco de regressão:** **Médio** (pode quebrar login de contas já existentes em DSV/HML se trocado sem fallback `$2*`).
- **Estimativa de redução:** `1` dependência (`bcryptjs`, 14 LOC).
- **Estratégia de validação:** testes de login com contas novas e legadas em `auth.test.ts` + verificação nos bancos DSV/HML.

---

### 3.3 Alto Risco de Regressão

#### RF-21 — Eliminação de `HeadlessArCoreRunner.kt` via ciclo de vida unificado no Flutter
- **Categoria:** Abstração pesada / Overengineering / Bug de transição pré-calibração
- **Localização:**
  - `apps/app/android/app/src/main/kotlin/br/com/marketlocal/wayfinder_app/ar/HeadlessArCoreRunner.kt` (`259` LOC).
  - `WayfinderArSessionManager.kt:123-129` (`onPlatformViewAttaching`) e `WayfinderArSessionController.kt:100-116` (`onPlatformViewReattached` + `sessionEpoch` / `inFlightSlotEpoch`, `~85` LOC).
  - `apps/app/lib/navigation/navigation_controller.dart:60-63` (`isArViewActive`).
- **Justificativa técnica:** Hoje existem dois donos de sessão ARCore no Android (`HeadlessArCoreRunner` com contexto EGL14 1×1 offscreen antes da 1ª placa, e `ARSceneView` depois). Quando o usuário lê a 1ª âncora e `ARSceneView` assume, `onPlatformViewReattached()` chama `resetStateLocked(resetCalibrated = true)`, **descartando `calibrationOffset` e escondendo a seta 3D até outra leitura**. Unificar a montagem do host AR eliminaria toda a máquina de EGL offscreen e epochs.
- **Proposta de simplificação:** **Não mexer antes da entrega/#13.** Pós-piloto, avaliar montar o `PlatformView` (`ARSceneView` / `ARKitView`) desde o início do fluxo AR (exibindo sobreposição 2D/guia até a 1ª calibração, sem recriar `ARSession`), removendo `HeadlessArCoreRunner.kt` por completo.
- **Prioridade:** `P3 — Pós-piloto #13`
- **Risco de regressão:** **Alto** (atravessa máquina de estados Flutter `NavigationController`, `NativeArCameraView` e ciclo de câmera ARCore/ARKit).
- **Estimativa de redução:** **~345 linhas** de código complexo de concorrência/EGL.
- **Estratégia de validação:** `make app-test`, `testDebugUnitTest`, revalidação presencial completa dos `CT-14`, `CT-16` e `CT-17` em Android e iOS físicos.

#### RF-22 — Alinhamento entre `services/api/src/domain/planta-engine.ts` (`1.011` LOC) e `ADR 0002`
- **Categoria:** Duplicação arquitetural cross-language
- **Localização:** `services/api/src/domain/planta-engine.ts` (`1.011` LOC) vs `packages/planta_core/` (`~2.400` LOC em models/engine/validator/routing).
- **Justificativa técnica:** A ADR 0002 afirma *"Zero duplicação do motor espacial (`planta_core`)"*, mas o servidor TS reimplementa toda a geometria, snapping, folga e BFS para validar publicações no backend (`POST /publicar`). Embora ter validação no servidor seja importante para integridade da API, hoje qualquer nova regra geométrica exige alterar duas implementações em linguagens diferentes.
- **Proposta de simplificação:**
  - **Pré-entrega (recomendada):** **não remover** `planta-engine.ts`; registrar apenas um adendo curto na ADR 0002 (quando o usuário autorizar editar `docs/`) esclarecendo que o servidor mantém validação topológica autoritativa em `POST /publicar`.
  - **Pós-MVP:** escolher entre reduzir `planta-engine.ts` a invariantes mínimos de schema/contrato (confiando no editor autenticado) ou compilar `planta_core` via `dart compile js`/`wasm`/CLI como validador único.
- **Prioridade:** `P3 — Pós-piloto #13`
- **Risco de regressão:** **Alto** (afeta a integridade de publicação da Planta e dezenas de testes em `planta.test.ts`).
- **Estimativa de redução:** **0 LOC pré-entrega** (decisão arquitetural) · até **~500–800 LOC** se simplificado pós-MVP.
- **Estratégia de validação:** `make api-test` + `make planta-test` + testes de paridade de payload entre editor Web e API.

---

## 4. Padrões de Overengineering de IA Identificados

A auditoria revelou sete padrões recorrentes típicos de geração incremental por agentes de IA por issue:

1. **Silos copy-paste por issue (`#02`→`#08`):** cada módulo criado no Flutter e na API clonou o cliente HTTP, classe de exceção, parser CSV, modelos de download/erro, controle de `busy`/`disposed` e stub de teste da issue anterior em vez de extrair utilitários compartilhados mínimos.
2. **Vendoring integral com `file(GLOB)`:** copiar `third_party/apriltag/common/` inteiro e usar `GLOB` compilou decodificadores JPEG/PAM, CLI `getopt` e shims Windows dentro do binário mobile.
3. **Micro-abstrações cerimoniais + teste tautológico:** `ArCoreAvailabilityMapper` (1 comparação com teste de enum), `DatabaseHealthChecker` (sem uso), `fun interface` de método único, wrappers 1-linha de `PlantaRouter` em `PlantaEngine`, e `equals`/`hashCode` manuais de 22 linhas para suprimir warning de `data class`.
4. **Serializadores e endpoints especulativos:** `toJson()` nunca chamados, `71` exports internos na API, `4` endpoints GET não consumidos pelo app e `Package.swift` órfão.
5. **Interfaces com implementação única e gancho de teste na API pública:** `testFailMidTransaction` na assinatura pública de `StoreLocalRepository` e `WeakMap` manual para replicar `decorateRequest` nativo do Fastify.
6. **Workaround nativo para decisão simples de UI:** `HeadlessArCoreRunner` (EGL offscreen + epochs) em vez de montar o host AR na tela já no início da sessão.
7. **Artefato estático paralelo fora do backlog:** `apps/portal-dsv/index.html` (`1.184` LOC) versionado com IPs, senha de bootstrap e contadores que ficaram obsoletos logo nos commits seguintes.

---

## 5. Quadro Resumo de Estimativas e Priorização

| Camada | Redução Estimada | Risco Predominante | Benefício Além de LOC |
|---|---|---|---|
| **C99 vendored + manifests (`RF-01`, `RF-02`)** | **~6.540–6.570 LOC** | Baixo | Binários Android/iOS menores, builds NDK/Xcode mais rápidas, 0 heap alloc JNI |
| **API TypeScript (`RF-04`, `RF-05`, `RF-06`, `RF-12`, `RF-19`)** | **~740–900 LOC** *(+ ~40 `RF-19`)* | Baixo a Médio | Elimina 71 exports mortos, corrige bug `tag_id 0..63` em `deactivateAnchor`, funções <60 LOC |
| **Flutter + `planta_core` produção (`RF-03`, `RF-08`, `RF-09`, `RF-10`, `RF-15`, `RF-17`)** | **~1.790–1.980 LOC** | Baixo a Médio | Corrige bug UTF-8 vs Latin-1, elimina leak de `http.Client()`, elimina N+1 SQL na busca offline, corrige `siglaRede` |
| **AR Nativo consolidação Swift/Kotlin (`RF-14`, `RF-16`, `RF-18`)** | **~220–235 LOC** | Baixo a Médio | Corrige `NaN` no iOS, corta flood 60 Hz de VIO no iOS, reduz 50% do custo AprilTag/GC |
| **Stubs de teste Flutter (`RF-11`)** | **~725–875 LOC** | Baixo | Mantém 100% da cobertura comportamental; 1 único lugar para atualizar mocks de interface |
| **Portal / Docs / Comments (`RF-13`)** | **~50–1.234 LOC** | Baixo | Remove comentários matematicamente/factualmente falsos no iOS e credenciais/IPs estáticos do repo |
| **Pós-piloto Alto Risco (`RF-21`, `RF-22`)** | **~345 LOC** *(+ `RF-22` se optar)* | Alto | Unifica ciclo de vida ARCore sem perda de `calibrationOffset` |
| **Total (Ondas 1–3 · Baixo + Médio Risco)** | **~3.500–4.050 LOC próprios** + **~6.275 vendored** *(+ ~1.184 portal se removido)* | — | Código enxuto, sem regressões de contrato e múltiplos bugs latentes corrigidos |

---

## 6. Estratégia de Validação

Cada onda incremental deve passar por todos os portões aplicáveis **antes** de avançar para a onda seguinte ou mesclar em `release`:

1. **Suíte unificada do repositório (`make verify-all`):**
   - `services/api`: `tsc --noEmit` + `vitest run` (`33+` testes rodando isolados em `market_local_test` e `market-local-media-test`, garantindo que `market_local` DSV/HML não seja afetado).
   - `packages/planta_core`: `dart analyze` + `dart test` (`42` testes).
   - `packages/wayfinder_apriltag_core`: `make -C packages/wayfinder_apriltag_core test` (`4` testes C99).
   - `apps/app`: `flutter analyze` (`0` issues) + `flutter test` (`34+` testes) + `flutter build web --wasm`.
2. **Build nativo Android + NDK (via container `flutter` + NDK/CMake):**
   - `./gradlew :app:testDebugUnitTest :app:assembleDebug` (`12+` testes Kotlin + compilação JNI das ABIs `arm64-v8a`, `armeabi-v7a`, `x86_64`).
3. **Integridade de contratos:**
   - Conferir que nenhum endpoint consumido pelo Flutter foi alterado em URL, método, status code ou schema JSON (`GET /health`, `/stores*`, `/auth/*`, `/redes*`, `/lojas*`, `/catalogo*`, `/planta*`, `/alocacoes*`, `/demandas*`).
   - Conferir integridade dos nomes de canal e payload de `wayfinder/ar_session`, `wayfinder/ar_events` e `wayfinder/ar_camera_view`.
4. **Gate de campo (`#13`):**
   - Qualquer alteração em AR nativo (`RF-16`, `RF-18`, `RF-21`) exige execução dos casos `CT-14` a `CT-18` de [roteiro-testes-mvp.md](./docs/qa/roteiro-testes-mvp.md) em dispositivo físico.

---

## 7. Plano de Execução Incremental

### Onda 1 — Quick Wins Seguros (Baixo risco · Pré-entrega imediata)
- **Itens:** `RF-01`, `RF-02` (campos/abstrações mortas e testes sem valor), `RF-03`, `RF-04`, `RF-07` (`cupertino_icons` + `path`), `RF-13` (comentários errados/óbvios e limpeza `triage-labels.md`), mais correção pontual do bug `0..63` em `deactivateAnchor` (`RF-19`).
- **Efeito:** Remove `~6.360` linhas vendored mortas + `~600` linhas próprias mortas, acelera builds NDK/Xcode/Web, reduz tamanho de assets e elimina comentário errado + bug de `tag_id` sem tocar em contratos externos nem na arquitetura.
- **Validação:** `make verify-all` + build Gradle Android NDK (`testDebugUnitTest` + `assembleDebug`).
- **Rollback:** Reversão direta por commit pequeno e isolado por subcamada (C99 / API / Flutter).

### Onda 2 — Consolidação Interna sem Mudança de Contrato (Baixo risco · Pré ou pós-piloto)
- **Itens:** `RF-05`, `RF-06`, `RF-07` (`sqlite3` / `tsx` opcional), `RF-08`, `RF-09`, `RF-10`, `RF-11`, `RF-14`, e decisão do usuário sobre `RF-12` (4 endpoints REST sem chamador) e destino de `apps/portal-dsv/index.html`.
- **Efeito:** Reduz `~2.100–2.450` linhas duplicadas (incluindo stubs de teste), elimina leak de `http.Client()`, resolve N+1 SQL na busca offline, reduz pela metade alocações de frame em `LuminanceExtractor` e encolhe os god files (`planta_editor_screen.dart`, `alocacoes-service.ts`, `planta-service.ts`).
- **Validação:** `make verify-all` + build Gradle Android + teste de carga/smoke no Web App (`http://localhost:8083/`).
- **Rollback:** Dividir em 3 PRs/commits independentes (1: API routes/services; 2: Flutter models/controllers/UI; 3: stubs de teste + Android extractor).

### Onda 3 — Unificação de Transporte e Paridade AR iOS↔Android (Médio risco)
- **Itens:** `RF-15` (transporte HTTP único + UTF-8 no Flutter), `RF-16` (matemática 6DoF/look-ahead em C99 + correção de `NaN`/throttle 500 ms/famílias no iOS), `RF-17` (limpeza demo em `main.dart`), `RF-18` (eliminação de `PendingImageTask` + detecção 1× por `family`), restante seguro de `RF-19` (`EanLookupResult` / HTTP `502` S3). *(Manter `RF-20` `bcryptjs`, `@aws-sdk/client-s3` e `jose` inalterados para a entrega.)*
- **Efeito:** Elimina bugs reais em produção (encoding UTF-8, `NaN` no ARKit, flood 60 Hz de VIO no iOS, perda de `home` limpa e sobrecarga de detecção em múltiplos `sizeMeters`).
- **Validação:** `make verify-all` + build Gradle + testes nativos C99 expandidos + validação em campo (`CT-14` a `CT-18`).

### Onda 4 — Refatorações Estruturais (Alto risco · Somente após aprovação do piloto `#13`)
- **Itens:** `RF-21` (unificação do ciclo de vida AR no Flutter eliminando `HeadlessArCoreRunner.kt`) e decisão sobre `RF-22` (`planta-engine.ts` vs ADR 0002).
- **Efeito:** Remove o único grande workaround estrutural restante (`~345` LOC no Android) e resolve a tensão documental com a ADR 0002.
- **Validação:** Ciclo completo `make verify-all` + reexecução integral do piloto físico iOS e Android (`#13`).
