# Posicionamento indoor via VIO + Âncoras AprilTag 3 e criação da Planta por editor 2D web

Para o MVP da plataforma Market Local, adotamos **ARKit (iOS) e ARCore (Android) como motor VIO local recalibrado por `Âncora`s fiduciais offline `AprilTag 3` (`tagStandard41h12` ou `36h11`) com estimativa de pose 6DoF via `solvePnP`**, com QR Code opcional restrito à entrada da `Loja` para seleção rápida. Para criação da `Planta`, adotamos o **editor 2D web com calibração métrica em 2 pontos** como fluxo principal do MVP, deixando eventual captura assistida caminhando com celular para evolução pós-MVP após pesquisa complementar de viabilidade.

## Status

accepted

## Considered Options

- **ARKit `detectionImages` / ARCore `AugmentedImageDatabase`:** rejeitado para corredores porque o ARCore exige que a imagem ocupe ≥25% do quadro na detecção inicial e o ARKit recomenda até 100 imagens com no máximo 4 rastreadas simultaneamente.
- **ARCore Cloud Anchors / ARKit `ARWorldMap`:** rejeitados porque Cloud Anchors exige internet e é voltado a escala de sala (com cotas em nuvem e TTL de 24h sem OAuth2), enquanto `ARWorldMap` é proprietário da Apple e incompatível com Android.
- **ARCore Geospatial API / VPS open-source (`HLoc`, `Stella-VSLAM`):** rejeitados no MVP porque Geospatial não cobre ambientes internos privados, `HLoc` exige servidor GPU/mapas pesados e SLAM visual puro sofre aliasing perceptual em corredores repetitivos e exige reescaneamento quando gôndolas mudam.
- **Hardware eletrônico dedicado (BLE beacons, UWB, Wi-Fi RTT):** fora do escopo do MVP pelo custo de implantação/manutenção (e ausência de API pública Wi-Fi RTT no iOS).
- **Geração automática da `Planta` caminhando (GPS / VIO puro / Apple RoomPlan):** GPS falha indoor; RoomPlan exige LiDAR (iPhone/iPad Pro) e atinge `exceedSceneSizeLimit` em ~84 m²; VIO em trajetos de centenas de metros acumula drift que distorce corredores paralelos.

## Consequences

- **Operação 100% offline e custo zero em nuvem** para navegação indoor dentro da `Loja`, com o mesmo algoritmo geométrico em C/C++ compartilhado entre iOS e Android.
- **Padrão operacional de `Âncora`s:** a plataforma gera tags `AprilTag` prontos para impressão fosca (12 a 15 cm de lado útil + borda branca obrigatória, configurável por `Âncora`), com recomendação de fixação em cabeceiras/intersecções e a cada 10 a 15 m em corredores longos. No cadastro da `Planta`, o editor sugere automaticamente posições nas gôndolas (com aviso explícito de que são apenas sugestões opcionais para tornar as leituras mais precisas), e o minimapa da navegação com câmera aberta exibe os pontos das `Âncora`s para facilitar a calibração.
- **Degradação graciosa de drift:** após ~20–25 m sem leitura de `Âncora` ou breve perda de VIO, o app mantém a seta AR com aviso discreto para apontar à próxima placa e aplica suavização na correção de pose ao ler nova `Âncora`, recorrendo ao fallback 2D apenas em falha total do VIO.
- **Manutenção física simples vs. impacto visual:** exige colar etiquetas foscas visíveis nas cabeceiras/corredores da `Loja`, mas dispensa baterias, cabeamento e reescaneamento 3D quando o estoque muda.
