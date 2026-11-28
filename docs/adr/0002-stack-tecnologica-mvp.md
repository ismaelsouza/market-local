# Stack tecnológica do MVP: Flutter + módulo AR nativo fino, Node.js/TypeScript, PostgreSQL e Object Storage S3

Para o MVP da plataforma Market Local, adotamos **Flutter** (app mobile iOS/Android do `Comprador` e operação em campo, com SQLite offline via `drift`, renderização 2D via `InteractiveViewer` + `CustomPainter` e núcleo geométrico puro `planta_core` em Dart) conectado via **Platform Views + Platform Channels** a um **módulo AR nativo fino** (**Swift: ARKit + RealityKit**; **Kotlin: ARCore + SceneView/Filament**; detector `AprilTag 3` + `solvePnP` em C/C++ compartilhado). O painel administrativo Web e o editor padronizado da `Planta` reutilizam `planta_core` e o mesmo canvas em **Flutter Web (`--wasm`)**. O backend multi-tenant usa **Node.js + TypeScript**, **PostgreSQL** (isolamento por `rede_id` + `JSONB` para modelo paramétrico e snapshots de versão da `Planta`), **Object Storage S3-compatível** (Cloudflare R2 em produção / MinIO em dev) e autenticação própria enxuta (Argon2/bcrypt + JWT curto + refresh token rotativo + RBAC).

## Status

accepted

## Considered Options

- **Plugins AR comunitários em Flutter (`ar_flutter_plugin`, `arcore_flutter_plugin`):** rejeitados por abandono/fragmentação em forks e por não exporem o frame bruto da câmera (`CVPixelBuffer` / `YUV_420_888`) para detecção 6DoF de `Âncora`s.
- **React Native / Expo + ViroReact ou Expo Module nativo:** alternativa viável para times estritamente JS/TS, porém ViroReact não possui API JS estável para frames CPU durante sessão AR ativa (Issue #471), e Flutter oferece melhor reaproveitamento direto do canvas 2D (`CustomPainter`) entre mobile, tablet e web.
- **Apps nativos separados (Swift + Kotlin) ou Unity as a Library (UAAL):** nativo puro duplicaria toda a UI, SQLite offline e roteamento; UAAL retém 80–180 MB de RAM após unload, força tela cheia e não recarrega após `Application.Quit` no iOS.
- **Painel Web DOM-first separado (React/Vue + Konva.js):** rejeitado no MVP para evitar duplicar o editor de `Planta` ou manter ponte JS/Wasm adicional para o `planta_core`.
- **Java/Spring Boot ou Python/FastAPI no backend e provedores de identidade externos:** descartados no MVP para manter stack enxuta, baixo custo de hospedagem e menor sobrecarga operacional.

## Consequences

- **Zero duplicação do motor espacial (`planta_core`):** schema métrico da `Planta`, *snapping*, validação topológica, geração do grafo caminhável e cálculo de rota existem em uma única base Dart compartilhada entre app mobile, tablet e painel web.
- **Acesso limpo ao hardware AR sem conflito de câmera:** a leitura do frame bruto (`ARFrame.capturedImage` / `Frame.acquireCameraImage()`) e a detecção `AprilTag 3` + `solvePnP` rodam 100% no lado nativo, trafegando pela ponte apenas eventos leves (ID da `Âncora` e pose 6DoF).
- **Fronteira de competência técnica clara:** exige manter um módulo nativo pequeno e estável em Swift + Kotlin + C/C++ (encapsulado atrás de contrato de Platform Channel), enquanto ~85% do código de produto fica em Dart e TypeScript.
- **Portabilidade de infraestrutura:** PostgreSQL + S3-compatível + API Node/TS rodam em qualquer container/VPS ou nuvem sem vendor lock-in.
