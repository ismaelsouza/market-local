# Roteiro de Testes do MVP — Wayfinder (Market Local)

Roteiro sequencial de validação ponta a ponta das funcionalidades entregues nas issues `#01` a `#12` e do piloto físico (`#13`).

- **Registro obrigatório de resultados:** preencha [registro-resultados-testes-mvp.md](./registro-resultados-testes-mvp.md) usando os IDs `CT-01` a `CT-18` deste documento e devolva o arquivo preenchido para triagem.
- **Ordem recomendada:** execute os blocos de **A** até **G** na ordem, porque cada bloco reaproveita a Rede, Loja, Planta, Âncoras e Produtos criados nos passos anteriores.

---

## Ambiente e Pré-requisitos

### URLs publicadas (DSV / HML)

- **Portal do Projeto:** `https://wayfinder-dsv.homologacao-app.com.br/`
- **App Wayfinder (Web WASM):** `https://wayfinder-dsv.homologacao-app.com.br/app/`
- **Healthcheck da API:** `https://wayfinder-dsv.homologacao-app.com.br/api/health`
- **APK Android (ARCore + NDK AprilTag 3):** `https://wayfinder-dsv.homologacao-app.com.br/downloads/wayfinder-android-debug.apk`

### Credencial Bootstrap (Admin da Plataforma)

- **E-mail:** `admin@marketlocal.dev`
- **Senha:** `ChangeMe#2026`

### O que preparar antes de começar

1. Navegador desktop atualizado (Chrome ou Edge recomendados para o Web WASM e simulação offline via DevTools).
2. Uma imagem ou PDF simples de planta baixa (opcional, para validar calibração em `CT-05`).
3. Smartphone Android compatível com **Google Play Services for AR (ARCore)** (para `CT-14` a `CT-17`).
4. Impressora A4 com papel **fosco** (evitar papel brilhante/fotográfico) e **trena ou régua milimetrada** (para `CT-15` a `CT-17`).
5. *(Opcional)* Mac com Xcode e iPhone com ARKit para validar `CT-18`.

---

## Bloco A — Infraestrutura e Portal (`#01`)

### CT-01 — Portal DSV, telemetria e links publicados

- **Objetivo:** confirmar que o portal, a API, o PostgreSQL, o MinIO S3 e o link do APK estão acessíveis por HTTPS.
- **Pré-condição:** acesso à internet.
- **Passo a passo:**
  1. Acesse `https://wayfinder-dsv.homologacao-app.com.br/`.
  2. Verifique o badge no topo e o bloco **Telemetria do Ambiente DSV**.
  3. Clique em **Atualizar status**.
  4. Clique em **GET /api/health** e depois em **GET /api/stores**.
  5. Teste o link **Baixar APK Android (169 MB)** (confirme início do download).
  6. Clique em **Abrir App Wayfinder** e confirme que a tela inicial carrega os botões **Buscar Produtos (Sem Login)** e **Painel Administrativo**.
- **Critério de aprovação:** telemetria mostra API `ONLINE (200)`, PostgreSQL `OK (healthy)` e MinIO `OK (bucket ativo)`; App Web WASM abre sem erro de console.

---

## Bloco B — Multi-Rede, RBAC e Lojas (`#02`)

### CT-02 — Provisionamento de Redes e Admin da Rede (`Admin da Plataforma`)

- **Objetivo:** validar criação de múltiplas Redes e de contas `Admin da Rede`.
- **Pré-condição:** `CT-01` aprovado.
- **Passo a passo:**
  1. No App, clique em **Painel Administrativo**.
  2. Faça login com `admin@marketlocal.dev` / `ChangeMe#2026` clicando em **Entrar no Painel**.
  3. Na seção **Provisionar Nova Rede**, crie duas Redes: `Rede Piloto Norte` e `Rede Teste Sul` (botão **Criar Rede**).
  4. Em **Cadastrar Admin da Rede**, crie um admin para a `Rede Piloto Norte` (ex.: `admin.norte@teste.local` + senha >= 8 caracteres) clicando em **Criar Admin da Rede**.
  5. Crie um segundo admin para a `Rede Teste Sul` (ex.: `admin.sul@teste.local`).
  6. Saia da sessão e faça login como `admin.norte@teste.local`.
- **Critério de aprovação:** o `Admin da Plataforma` enxerga ambas as Redes; ao logar como `admin.norte@teste.local`, o painel exibe apenas a `Rede Piloto Norte`, sem acesso à `Rede Teste Sul`.

### CT-03 — Lojas, Operadores da Loja e isolamento entre Redes/Lojas (`Admin da Rede` e `Operador`)

- **Objetivo:** validar cadastro de Lojas, vínculo múltiplo de Operadores e isolamento RBAC por Rede e Loja.
- **Pré-condição:** logado como `admin.norte@teste.local`.
- **Passo a passo:**
  1. Em **Cadastrar Nova Loja**, cadastre duas Lojas na `Rede Piloto Norte`: `Loja Centro` (com latitude/longitude preenchidas, ex.: `-23.5505` / `-46.6333`) e `Loja Bairro` (ex.: `-23.5600` / `-46.6400`).
  2. Em **Vincular Operador da Loja**, crie o usuário `op.centro@teste.local` vinculado inicialmente apenas à `Loja Centro` (**Criar Operador da Loja**).
  3. Na lista **Operadores da Loja**, clique em **Editar Lojas** para `op.centro@teste.local`, marque também `Loja Bairro`, clique em **Salvar**, depois edite novamente removendo `Loja Bairro`.
  4. Saia, faça login com `op.centro@teste.local` e confirme a lista **Lojas Atribuidas**.
  5. Volte para o usuário `admin.norte@teste.local` antes de iniciar o Bloco C.
- **Critério de aprovação:** o operador vê somente as Lojas atribuídas no momento (com os botões **Editor de Planta**, **Alocacoes e CSV**, **Demandas sem localizacao** e **Modo Campo (Celular)**) e a `Rede Teste Sul` permanece invisível para toda a equipe da `Rede Piloto Norte`.

---

## Bloco C — Editor de Planta 2D, Âncoras e PDFs A4 (`#03`, `#04`)

### CT-04 — Assistente de Corredores, grade 0,25 m e validação topológica

- **Objetivo:** gerar uma Planta métrica válida, testar rotação/rascunho e confirmar bloqueio de publicação sem pré-requisitos.
- **Pré-condição:** na `Loja Centro`, clique em **Editor de Planta**.
- **Passo a passo:**
  1. No canvas vazio, tente observar o banner de validação e confirme que **Publicar** está desabilitado quando não há estrutura válida.
  2. Clique em **Assistente Corredores** no topo.
  3. Configure no diálogo (ex.: `2` corredores paralelos, comprimento `8` m, largura de gôndola `1,0` m, largura de corredor `2,0` m) e clique em **Gerar Grade Metrica**.
  4. Selecione uma gôndola no mapa, clique em **Rotacionar +90°** (depois retorne à orientação original ou ajuste) e clique em **Salvar Rascunho**.
  5. Verifique se a validação topológica exige ao menos `1` Entrada, gôndolas, `Posicoes` e `Âncora` ativa acessível antes de liberar **Publicar**.
- **Critério de aprovação:** grade métrica de `0,25 m` é gerada com gôndolas e corredores paralelos; **Publicar** fica bloqueado e exibe motivos claros enquanto faltar elemento obrigatório.

### CT-05 — Camada de referência (Imagem/PDF) e calibração em dois pontos

- **Objetivo:** validar upload de referência visual e definição da escala métrica por dois pontos.
- **Pré-condição:** dentro de **Editor de Planta** da `Loja Centro`.
- **Passo a passo:**
  1. Clique em **Fundo Imagem/PDF**.
  2. Selecione uma imagem PNG/JPG ou PDF de planta baixa e clique em **Enviar e Calibrar**.
  3. Marque os dois pontos de referência sobre o fundo e informe a distância real em metros entre eles.
  4. Clique em **Confirmar Calibracao**.
- **Critério de aprovação:** a imagem/PDF aparece alinhada atrás da grade como referência de desenho e não substitui a estrutura vetorial nem vaza para o modo do comprador.

### CT-06 — Âncoras AprilTag, desativação sem reuso, publicação e PDFs A4

- **Objetivo:** validar sugestões assistidas de Âncoras, bloqueio de reuso de código desativado, publicação/rollback e geração de PDFs A4 1:1.
- **Pré-condição:** no **Editor de Planta** da `Loja Centro` com corredores gerados.
- **Passo a passo:**
  1. Certifique-se de haver uma **Entrada** posicionada na Planta e pelo menos `2` **Posicoes** nas gôndolas (ex.: `C1-A` e `C2-B`).
  2. Observe as sugestões de Âncoras (círculos roxos tracejados no canvas): toque em `2` ou `3` sugestões (incluindo próximo à entrada e no meio dos corredores) para convertê-las em **Âncoras ativas** (família `36h11` padrão, `12–15 cm`).
  3. Toque em uma das Âncoras criadas para abrir seu detalhe e clique em **Desativar Ancora**; confirme que seu código fica marcado como histórico/desativado e crie uma nova Âncora para confirmar que o sistema gera um **novo código** (nunca reutiliza o código desativado).
  4. Clique em **Salvar Rascunho** e em seguida clique em **Publicar** (gerando `versao_planta 1`).
  5. Faça uma pequena alteração, publique a `v2` e teste **Reverter v1** no histórico de versões (verifique que a planta volta ao estado da `v1` publicada em nova versão/estado íntegro).
  6. Clique em **PDF Ancoras A4** e em **Cartaz Entrada A4** e verifique os PDFs baixados.
- **Critério de aprovação:** PDF de Âncoras contém régua de calibração `10,0 cm`, margem/borda branca da AprilTag, família/código/posição e instruções de papel fosco; Cartaz de Entrada traz o QR Code com o link/código da `Loja Centro`.

---

## Bloco D — Catálogo, Fotos S3, CSV, Alocações e Modo Campo (`#05`, `#06`)

### CT-07 — Catálogo de Produtos da Rede, fotos S3 e importação CSV

- **Objetivo:** cadastrar produtos manuais e via CSV na `Rede Piloto Norte`, validando fotos no MinIO e erros linha a linha.
- **Pré-condição:** no painel da `Rede Piloto Norte`, clique em **Catalogo de Produtos**.
- **Passo a passo:**
  1. Cadastre manualmente 3 produtos (use nomes reais de supermercado para facilitar os testes seguintes):
     - **Produto A:** `Café Torrado Piloto 500g`, categoria `Mercearia`, sinônimo `cafe forte`, EAN `7891000100101` + envie uma **foto**.
     - **Produto B:** `Café Descafeinado Solúvel 200g`, categoria `Mercearia`, EAN `7891000100202` *(ficará sem alocação para testar similaridade no CT-11)*.
     - **Produto C:** `Detergente Neutro Piloto 500ml`, categoria `Limpeza`, EAN `7891000100303` *(ficará sem alocação e sem similar na mesma seção para testar demanda no CT-11)*.
  2. Prepare um CSV pequeno contendo 2 linhas válidas e 1 linha inválida (ex.: nome vazio ou EAN inválido).
  3. Clique em **Selecionar CSV**, depois em **Pre-visualizar Validacao** e confira o relatório com contagem de erros por linha.
  4. Corrija (ou importe outro CSV válido) e clique em **Confirmar Importacao**.
- **Critério de aprovação:** Produto A exibe miniatura gerada no S3; pré-visualização CSV aponta exatamente a linha inválida antes de gravar; importação válida cria os produtos na Rede.

### CT-08 — Alocações por Loja, disponibilidade, CSV e rollback de catálogo

- **Objetivo:** alocar Produto A em posição principal e secundária, configurar disponibilidade e validar versionamento de alocações.
- **Pré-condição:** planta da `Loja Centro` publicada no `CT-06` e produtos criados no `CT-07`. No painel da `Loja Centro`, clique em **Alocacoes e CSV**.
- **Passo a passo:**
  1. Busque `Café Torrado Piloto` (**Buscar**).
  2. Adicione alocação **Principal** em uma `Posicao` (ex.: `C1-A`) com dica (ex.: `Prateleira do meio`) e salve (**Salvar Alocacao**).
  3. Adicione também uma alocação **Secundária** para o mesmo Produto A em outra `Posicao` (ex.: `C2-B` - ponta de gôndola) e salve.
  4. Busque outro produto do catálogo (ou crie um `Produto D` temporário), teste desmarcar **Produto disponivel nesta Loja**, salve e confirme que o estado persiste.
  5. Teste **Baixar Planilha Modelo**, preencha `1` alocação no CSV, clique em **Selecionar CSV** → **Pre-visualizar Validacao** → **Confirmar Importacao**.
  6. No histórico de versões no final da tela, confira os números `versao_catalogo` e teste o botão **Reverter cat v...** em uma versão anterior (garanta ao final que o **Produto A** continue com suas duas alocações ativas e **Produtos B e C** permaneçam **sem alocação**).
- **Critério de aprovação:** Produto A possui `2` alocações (principal + secundária), Produto B e C não possuem alocação na `Loja Centro`, e o rollback restaura o snapshot de alocações corretamente.

### CT-09 — Modo Campo (Celular): camadas, ajuste fino 0,25 m e bipagem EAN

- **Objetivo:** validar edição rápida em corredor e alocação por código EAN no **Modo Campo (Celular)**.
- **Pré-condição:** no painel da `Loja Centro`, abra **Modo Campo (Celular)**.
- **Passo a passo:**
  1. Alterne as camadas **Gondolas**, **Posicoes**, **Ancoras** e **Sugestoes** (`ON`/`OFF`).
  2. Selecione uma gôndola/posição, aplique **+0,25 m X** e depois **-0,25 m X** (ou **Girar 90°** retornando à posição) e clique em **Salvar Planta**.
  3. Escolha um produto importado via CSV no `CT-07` (não use Produto B nem C para não interferir no CT-11) ou bipe seu EAN clicando em **Bipar Codigo EAN pela Camera** (ou digitando o EAN caso esteja no desktop sem câmera), selecione uma `Posicao` e clique em **Confirmar Alocacao nesta Posicao**.
- **Critério de aprovação:** camadas ligam/desligam visualmente, deslocamentos respeitam múltiplos exatos de `0,25 m` e a alocação é salva no histórico da loja.

---

## Bloco E — Comprador, Sync Offline, Fallback e Demandas (`#07`, `#08`)

### CT-10 — Seleção de Loja sem login, QR Code, busca offline e cache

- **Objetivo:** validar acesso anônimo do comprador, tolerância a acentos/EAN, funcionamento sem internet e limpeza de cache.
- **Pré-condição:** voltar à tela inicial do App e clicar em **Buscar Produtos (Sem Login)**.
- **Passo a passo:**
  1. Confira a lista de lojas exibida: **apenas** `Loja Centro` (que tem Planta publicada) deve aparecer; `Loja Bairro` (sem Planta publicada) **não** deve ser listada.
  2. Teste também o fluxo **Ler QR Code da entrada** (apontando para o Cartaz Entrada A4 gerado no `CT-06` ou testando o parser/URL com o `loja_id`).
  3. Clique em **Entrar** na `Loja Centro` e aguarde o sync inicial concluir.
  4. Na barra de busca:
     - Digite `cafe` (sem acento) e confirme que encontra `Café Torrado Piloto 500g`.
     - Digite `cafe forte` (sinônimo) e confirme que encontra o mesmo produto.
     - Digite/bipe o EAN `7891000100101` (botão **EAN**) e confirme resultado exato.
     - Filtre pelos chips de categoria (`Mercearia`, `Limpeza`).
  5. Abra o DevTools do navegador → aba **Network** → marque **Offline** (ou coloque o celular em Modo Avião).
  6. Faça novas buscas offline no catálogo e abra o detalhe/foto em cache do Produto A.
  7. Abra o ícone **Configuracoes offline**, verifique quantidade de lojas em cache/eventos na fila e, **após finalizar o Bloco F**, teste **Limpar cache offline**. *(Deixe para limpar somente depois do CT-11 e Bloco F, ou sincronize a loja de novo após limpar.)*
- **Critério de aprovação:** buscas por nome sem acento, sinônimo e EAN funcionam instantaneamente com rede desligada; `Loja Bairro` sem planta publicada não aparece ao comprador.

### CT-11 — Fallback sem alocação, fila outbox offline e painel de Demandas

- **Objetivo:** validar atalho de seção/similares, envio offline com fila idempotente e criação direta de alocação a partir da demanda.
- **Pré-condição:** na busca do comprador dentro da `Loja Centro` (com rede ainda **Offline** no DevTools).
- **Passo a passo:**
  1. Busque `Café Descafeinado Solúvel` (**Produto B**, sem alocação, mesma categoria `Mercearia` do Produto A):
     - Confirme se aparece **Produtos similares ja mapeados:** apontando para o Produto A ou **Ir ate a secao ...**.
  2. Busque `Detergente Neutro Piloto` (**Produto C**, sem alocação e sem similar na categoria `Limpeza`):
     - Clique em **Avisar a loja para mapear**.
     - Confirme que o botão muda para **Aviso enviado para a loja** mesmo offline.
  3. Desative o modo **Offline** no navegador, abra **Configuracoes offline** e clique em **Sincronizar fila offline** (clique mais de uma vez se desejar testar idempotência).
  4. Acesse **Painel Administrativo** → `Loja Centro` → **Demandas sem localizacao** e clique em **Atualizar**.
  5. Verifique `Detergente Neutro Piloto 500ml` listado no ranking e clique em **Cadastrar Posicao** para atribuir uma posição no corredor a ele.
- **Critério de aprovação:** evento offline fica retido localmente e é enviado ao reconectar sem duplicar contagem na API; produto C aparece nas demandas da `Loja Centro` e **Cadastrar Posicao** resolve a demanda permitindo alocá-lo.

---

## Bloco F — Roteamento A*, Navegação 2D, AR Simulada e Chegada (`#09`, `#10`)

### CT-12 — Rota A*, multi-alocação e máquina de estado (Web/Simulado)

- **Objetivo:** validar cálculo de rota A* contornando gôndolas, seleção de alocação e transições de drift na navegação 2D.
- **Pré-condição:** na busca do comprador da `Loja Centro`, localize `Café Torrado Piloto 500g` (**Produto A**, com alocação principal e secundária) e clique em **Navegar 2D**.
- **Passo a passo:**
  1. Observe o mapa 2D: verifique que a rota A* começa na Entrada (ou âncora inicial) e contorna as gôndolas sem atravessar obstáculos até a posição principal.
  2. Clique em **Trocar alocacao** e selecione a alocação secundária; confirme o recálculo imediato da rota A*. Retorne à principal se desejar.
  3. Nos controles simulados da navegação Web:
     - Clique em **Ler Ancora** → confiança vai para **Alta** e a posição é ancorada.
     - Clique em **Andar +2m** algumas vezes → distância restante diminui e rota acompanha.
     - Clique em **Desviar 3m** → confirme o aviso/recálculo automático da rota A* a partir da nova posição.
     - Clique em **Perda VIO (3s)** → confiança vai para **Perdida** e orienta reescaneamento de âncora.
- **Critério de aprovação:** trajetória nunca corta gôndolas, troca de alocação recalcula a rota, desvio > 2,5 m dispara recálculo e simulação de perda VIO reflete o estado **Perdida**.

### CT-13 — Câmera AR simulada, minimapa, troca AR↔2D e card de chegada

- **Objetivo:** validar alternância AR↔2D, HUD fosco legível, minimapa recolhível e card de chegada.
- **Pré-condição:** na tela de navegação do Produto A (se estiver na Web, verificar se o botão **Camera AR** aparece no topo; no Android/simulador AR habilitado, alternar entre **Camera AR** e **Modo 2D**).
- **Passo a passo:**
  1. Clique em **Camera AR** na barra superior.
  2. Confirme que o HUD superior exibe o corredor/posição em placa fosca (alto contraste), distância restante e confiança.
  3. Toque no **minimapa** no canto inferior para expandir/recolher.
  4. Clique em **Ler Ancora** (se disponível no modo simulado) e avance com **Andar +2m** até ficar a `<= 2,0 m` do destino.
  5. Observe o **card de chegada** e clique em **Buscar outro produto**.
- **Critério de aprovação:** alternância **Camera AR** ↔ **Modo 2D** preserva o progresso da rota, HUD permanece legível sem efeitos pesados/blur, card de chegada aparece ao atingir o raio alvo e **Buscar outro produto** volta à busca limpa.

---

## Bloco G — Android Nativo (ARCore + NDK) e Piloto Físico (`#11`, `#12`, `#13`)

### CT-14 — Instalação Android, permissão de câmera e degradação segura para 2D

- **Objetivo:** validar o app nativo Android (`libwayfinder_apriltag_jni.so`), permissão de câmera e fallback sem crash.
- **Pré-condição:** baixar e instalar `https://wayfinder-dsv.homologacao-app.com.br/downloads/wayfinder-android-debug.apk` no aparelho Android.
- **Passo a passo:**
  1. Abra o app **Wayfinder** no Android e entre em `Loja Centro` via **Buscar Produtos (Sem Login)**.
  2. Selecione o Produto A e toque em **Navegar 2D** (note que o botão **Camera AR** deve estar visível ou a tela entra em **Modo 2D** aguardando a primeira calibração de âncora).
  3. **Teste de recusa de permissão:** na primeira solicitação de câmera, toque em **Não permitir**. Confirme que o app continua navegando em 2D sem travar.
  4. Conceda a permissão de câmera nas configurações do Android (ou reinstale/limpe dados e toque em **Durante o uso do app**) e reabra a navegação.
- **Critério de aprovação:** aplicativo conecta normalmente na API HTTPS, não fecha/trava ao negar câmera ou em aparelho sem ARCore (degradando para 2D), e abre a sessão ARCore ao conceder permissão.

### CT-15 — Impressão e conferência métrica das Âncoras A4 (`#13`)

- **Objetivo:** garantir escala física real 1:1 das placas AprilTag antes da colagem em loja.
- **Pré-condição:** PDFs gerados no `CT-06` (`PDF Ancoras A4`).
- **Passo a passo:**
  1. Imprima o PDF das Âncoras em **papel fosco**, com configuração da impressora em **Tamanho real / Escala 100%** (desative "Ajustar à página").
  2. Meça com trena/régua a barra de referência de `10,0 cm` impressa no rodapé de cada folha.
  3. Confirme que o código AprilTag mede `12 a 15 cm` úteis e mantém toda a borda branca intacta ao redor do quadrado preto.
  4. Fixe as placas na loja/ambiente piloto (na altura dos olhos/ombros ou cabeceiras conforme definido na Planta, a cada `10–15 m`).
- **Critério de aprovação:** régua mede `10,0 cm` (tolerância `± 0,2 cm`), borda branca sem cortes/dobras e sem película reflexiva.

### CT-16 — Leitura AprilTag 3 (NDK), seta 3D ARCore e sessão contínua 5+ min (`#12`, `#13`)

- **Objetivo:** validar detecção em tempo real via C99/JNI, suavização da seta 3D (`~0,4 s`), precisão de chegada (`1–2 m`) e ausência de vazamento `maxImages` em uso prolongado.
- **Pré-condição:** `CT-15` concluído e Android conectado ao ambiente `Loja Centro`.
- **Passo a passo:**
  1. Inicie a navegação até o Produto A no Android e aponte a câmera para a 1ª Âncora impressa enquanto caminha em ritmo normal de compra.
  2. Registre aproximadamente a distância (em metros) e o tempo (em segundos) até reconhecer a placa e abrir/ativar a **seta 3D `#D4FF00`** em realidade aumentada.
  3. Percorra `15 a 25 m` pelo corredor, enquadre a 2ª Âncora e observe a transição visual da seta 3D.
  4. Continue caminhando até o destino do Produto A e meça visualmente a distância até a prateleira quando o card de chegada disparar.
  5. Mantenha o app navegando em sessão AR contínua por **pelo menos `5` minutos**, alternando visadas em várias Âncoras.
- **Critério de aprovação:**
  - Âncora reconhecida caminhando em velocidade normal sem precisar parar colado na placa.
  - Ao relocalizar em uma nova âncora, seta 3D ajusta suavemente (`~0,4 s`) sem salto brusco.
  - Chegada ocorre dentro de `1 a 2 m` da posição cadastrada.
  - Sessão >= `5 min` mantém FPS fluido, sem congelar a imagem da câmera e sem erros de `maxImages` / crash.

### CT-17 — Fallback automático para 2D por obstrução da lente (`>= 3 s`) (`#12`, `#13`)

- **Objetivo:** validar degradação automática AR → 2D quando o rastreamento VIO falha por câmera coberta ou piso muito reflexivo.
- **Pré-condição:** sessão AR ativa no Android (`CT-16`).
- **Passo a passo:**
  1. Com a câmera AR ativa, cubra completamente a lente com a mão por `4` segundos (cronometrando a partir do início da obstrução).
  2. Observe a transição na tela.
  3. Descubra a lente e caminhe em direção a uma Âncora impressa (ou toque em **Camera AR**) para validar a recuperação.
  4. *(Se houver piso altamente reflexivo no local)* Caminhe olhando para o reflexo e observe se degrada sem travar ou se recupera ao apontar para gôndola/placa.
- **Critério de aprovação:** após `>= 3 s` sem tracking VIO, o app degrada automaticamente para o **Modo 2D** orientando o comprador e permite retomar o AR normalmente após reescaneamento.

### CT-18 — *(Opcional no macOS)* Validação iOS (ARKit + RealityKit) (`#11`, `#13`)

- **Objetivo:** validar o adapter nativo iOS em iPhone físico.
- **Pré-condição:** Mac com Xcode, repositório na branch `release` (ou `develop`) e iPhone físico com ARKit.
- **Passo a passo:**
  1. No Mac, compile o app apontando para o backend publicado:
     `cd apps/app && flutter run --release --dart-define=API_BASE_URL=https://wayfinder-dsv.homologacao-app.com.br/api`
  2. Repita no iPhone os cenários dos testes `CT-14`, `CT-16` e `CT-17` (permissão de câmera, leitura das placas AprilTag impressas, seta 3D RealityKit e fallback 2D após `>= 3 s` com lente coberta).
- **Critério de aprovação:** mesmos critérios de precisão (`1–2 m`), suavização (`~0,4 s`), fluidez e fallback 2D verificados no Android.
