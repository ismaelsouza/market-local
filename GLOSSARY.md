# Market Local

Plataforma multi-tenant de localização indoor de produtos em supermercados, composta por aplicativo mobile de navegação por câmera e painel administrativo de mapeamento de lojas.

## Language

### Estrutura organizacional e espaço

**Rede**:
Empresa cliente da plataforma que agrupa uma ou mais Lojas e mantém um catálogo compartilhado de Produtos.
_Avoid_: Tenant, empresa, cliente, organização

**Loja**:
Unidade física de uma Rede onde Compradores buscam Produtos e Operadores mantêm o mapeamento espacial.
_Avoid_: Supermercado, mercado, filial, estabelecimento

**Planta**:
Representação 2D em escala métrica de uma Loja, contendo áreas caminháveis, obstáculos, Âncoras e Posições.
_Avoid_: Mapa, layout, floorplan, croqui

**Âncora**:
Ponto físico calibrado na Loja usado para determinar e recalibrar a localização e orientação do celular na Planta.
_Avoid_: Marcador, QR Code, beacon, ponto de referência

**Posição**:
Localização mapeada na Planta em nível de gôndola/módulo (como corredor, lado e seção) onde Produtos ficam expostos.
_Avoid_: Prateleira, local, ponto, endereço

**Produto**:
Item comercializável no catálogo de uma Rede, que pode ser vinculado a uma ou mais Posições em cada Loja.
_Avoid_: Item, mercadoria, SKU

**Alocação**:
Vínculo que indica em qual Posição de uma Loja um Produto está exposto (principal ou secundária), com dica textual opcional de localização na gôndola.
_Avoid_: Vínculo, exposição, mapeamento de produto, endereço do item

### Papéis

**Comprador**:
Pessoa que utiliza o aplicativo mobile dentro de uma Loja para encontrar um Produto.
_Avoid_: Usuário, consumidor, cliente

**Operador da Loja**:
Pessoa autorizada a editar a Planta, calibrar Âncoras e vincular Produtos a Posições em uma ou mais Lojas atribuídas.
_Avoid_: Gerente, editor, funcionário

**Admin da Rede**:
Pessoa responsável por gerenciar Lojas, catálogo base de Produtos e acessos de Operadores dentro de sua Rede.
_Avoid_: Gestor, administrador de cliente

**Admin da Plataforma**:
Pessoa responsável por provisionar Redes e administrar a operação global da plataforma.
_Avoid_: Superadmin, root
