import 'package:flutter/material.dart';
import '../design_system/wayfinder_theme.dart';
import '../design_system/wayfinder_tokens.dart';
import '../alocacoes/alocacoes_api_client.dart';
import '../alocacoes/alocacoes_loja_screen.dart';
import '../campo/barcode_scanner.dart';
import '../campo/modo_campo_screen.dart';
import '../catalogo/catalogo_api_client.dart';
import '../catalogo/catalogo_produtos_screen.dart';
import '../demandas/demandas_api_client.dart';
import '../demandas/demandas_loja_screen.dart';
import '../planta_editor/file_downloader.dart';
import '../planta_editor/planta_api_client.dart';
import '../planta_editor/planta_editor_screen.dart';
import '../planta_editor/reference_file_picker.dart';
import 'admin_models.dart';
import 'admin_session_controller.dart';

class AdminPanelScreen extends StatefulWidget {
  const AdminPanelScreen({
    super.key,
    required this.controller,
    this.plantaApiClient,
    this.catalogoApiClient,
    this.alocacoesApiClient,
    this.demandasApiClient,
    this.referenceFilePicker,
    this.acceptedFilePicker,
    this.fileDownloader,
    this.barcodeScanner,
  });

  final AdminSessionController controller;
  final PlantaApiClient? plantaApiClient;
  final CatalogoApiClient? catalogoApiClient;
  final AlocacoesApiClient? alocacoesApiClient;
  final DemandasApiClient? demandasApiClient;
  final ReferenceFilePicker? referenceFilePicker;
  final AcceptedFilePicker? acceptedFilePicker;
  final FileDownloader? fileDownloader;
  final BarcodeScanner? barcodeScanner;

  @override
  State<AdminPanelScreen> createState() => _AdminPanelScreenState();
}

class _AdminPanelScreenState extends State<AdminPanelScreen> {
  final _loginEmailCtrl = TextEditingController();
  final _loginPasswordCtrl = TextEditingController();

  final _redeNomeCtrl = TextEditingController();
  final _redeSlugCtrl = TextEditingController();
  final _redeAdminEmailCtrl = TextEditingController();
  final _redeAdminPassCtrl = TextEditingController();
  String? _selectedRedeId;

  final _lojaCodigoCtrl = TextEditingController();
  final _lojaNomeCtrl = TextEditingController();
  final _lojaLatCtrl = TextEditingController();
  final _lojaLonCtrl = TextEditingController();
  String? _localValidationError;

  final _operadorEmailCtrl = TextEditingController();
  final _operadorPassCtrl = TextEditingController();
  final Set<String> _selectedOperadorLojaIds = {};
  String? _lastAccountId;

  @override
  void initState() {
    super.initState();
    _lastAccountId = widget.controller.session?.account.id;
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant AdminPanelScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      _lastAccountId = widget.controller.session?.account.id;
      widget.controller.addListener(_onControllerChanged);
    }
  }

  void _onControllerChanged() {
    final currentAccountId = widget.controller.session?.account.id;
    final availableLojaIds =
        widget.controller.lojas.map((loja) => loja.id).toSet();

    if (currentAccountId != _lastAccountId) {
      _lastAccountId = currentAccountId;
      _selectedRedeId = null;
      _selectedOperadorLojaIds.clear();
      _localValidationError = null;
    } else {
      _selectedOperadorLojaIds.retainAll(availableLojaIds);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _loginEmailCtrl.dispose();
    _loginPasswordCtrl.dispose();
    _redeNomeCtrl.dispose();
    _redeSlugCtrl.dispose();
    _redeAdminEmailCtrl.dispose();
    _redeAdminPassCtrl.dispose();
    _lojaCodigoCtrl.dispose();
    _lojaNomeCtrl.dispose();
    _lojaLatCtrl.dispose();
    _lojaLonCtrl.dispose();
    _operadorEmailCtrl.dispose();
    _operadorPassCtrl.dispose();
    super.dispose();
  }

  void _clearLocalValidation() {
    if (_localValidationError != null) {
      setState(() => _localValidationError = null);
    }
  }

  void _submitCreateLoja() {
    final latText = _lojaLatCtrl.text.trim();
    final lonText = _lojaLonCtrl.text.trim();
    double? lat;
    double? lon;

    if (latText.isNotEmpty || lonText.isNotEmpty) {
      final parsedLat = double.tryParse(latText);
      final parsedLon = double.tryParse(lonText);
      if (parsedLat == null ||
          parsedLon == null ||
          parsedLat < -90 ||
          parsedLat > 90 ||
          parsedLon < -180 ||
          parsedLon > 180) {
        setState(() {
          _localValidationError =
              'Coordenadas invalidas: informe latitude (-90 a 90) e longitude (-180 a 180) juntas.';
        });
        return;
      }
      lat = parsedLat;
      lon = parsedLon;
    }

    _clearLocalValidation();
    widget.controller.createLoja(
      codigo: _lojaCodigoCtrl.text,
      nome: _lojaNomeCtrl.text,
      latitude: lat,
      longitude: lon,
    );
  }

  Future<void> _openReassignDialog(AdminAccount operador) async {
    _clearLocalValidation();
    final selected = Set<String>.from(operador.lojaIds);
    final lojas = widget.controller.lojas;
    final confirmed = await showDialog<List<String>>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text('Lojas de ${operador.email}'),
              content: _LojaSelectionChecklist(
                lojas: lojas,
                selectedIds: selected,
                keyPrefix: 'reassign-loja-check',
                onToggle: (lojaId, checked) {
                  setDialogState(() {
                    if (checked) {
                      selected.add(lojaId);
                    } else {
                      selected.remove(lojaId);
                    }
                  });
                },
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancelar'),
                ),
                ElevatedButton(
                  key: const Key('save-reassign-lojas-btn'),
                  onPressed: selected.isEmpty
                      ? null
                      : () => Navigator.of(dialogContext).pop(selected.toList()),
                  child: const Text('Salvar'),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmed != null) {
      await widget.controller.reassignOperadorLojas(
        accountId: operador.id,
        lojaIds: confirmed,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final session = widget.controller.session;
        final errorToShow =
            _localValidationError ?? widget.controller.errorMessage;
        return Scaffold(
          appBar: AppBar(
            backgroundColor: WayfinderTokens.ink950,
            foregroundColor: WayfinderTokens.paper0,
            title: Text(
              'WAYFINDER ADMIN',
              style: WayfinderTypography.display(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: WayfinderTokens.paper0,
              ),
            ),
            actions: session == null
                ? null
                : [
                    TextButton(
                      onPressed: widget.controller.isBusy
                          ? null
                          : () {
                              _clearLocalValidation();
                              widget.controller.reloadWorkspaceData();
                            },
                      child: Text(
                        'Atualizar',
                        style: WayfinderTypography.body(
                          color: WayfinderTokens.signalVolt,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton(
                      key: const Key('logout-btn'),
                      onPressed: () {
                        _clearLocalValidation();
                        widget.controller.logout();
                      },
                      child: Text(
                        'Sair',
                        style: WayfinderTypography.body(
                          color: WayfinderTokens.paper0,
                        ),
                      ),
                    ),
                  ],
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 880),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (errorToShow != null)
                      _BannerBox(
                        message: errorToShow,
                        background: WayfinderTokens.statusErrorTint,
                        border: WayfinderTokens.statusError,
                        textColor: WayfinderTokens.statusError,
                      ),
                    if (widget.controller.statusMessage != null)
                      _BannerBox(
                        message: widget.controller.statusMessage!,
                        background: WayfinderTokens.statusOkTint,
                        border: WayfinderTokens.statusOk,
                        textColor: WayfinderTokens.statusOk,
                      ),
                    if (session == null)
                      _buildLoginCard()
                    else ...[
                      _buildSessionHeader(session.account),
                      const SizedBox(height: 16),
                      if (session.account.role == AdminRole.adminPlataforma)
                        _buildPlatformAdminView()
                      else if (session.account.role == AdminRole.adminRede)
                        _buildRedeAdminView()
                      else
                        _buildOperadorView(),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildLoginCard() {
    return _SectionCard(
      title: 'Acesso Administrativo',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('login-email-field'),
            controller: _loginEmailCtrl,
            decoration: const InputDecoration(labelText: 'E-mail'),
            keyboardType: TextInputType.emailAddress,
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('login-password-field'),
            controller: _loginPasswordCtrl,
            decoration: const InputDecoration(labelText: 'Senha'),
            obscureText: true,
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            key: const Key('login-submit-btn'),
            onPressed: widget.controller.isBusy
                ? null
                : () {
                    _clearLocalValidation();
                    widget.controller.login(
                      email: _loginEmailCtrl.text,
                      password: _loginPasswordCtrl.text,
                    );
                  },
            child: const Text('Entrar no Painel'),
          ),
        ],
      ),
    );
  }

  Widget _buildSessionHeader(AdminAccount account) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: WayfinderTokens.paper0,
        border: Border.all(color: WayfinderTokens.ink950, width: 1.5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: WayfinderTokens.ink950,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              account.role.label,
              style: WayfinderTypography.telemetry(
                fontSize: 12,
                color: WayfinderTokens.signalVolt,
              ),
            ),
          ),
          Text(account.email, style: WayfinderTypography.body()),
        ],
      ),
    );
  }

  Widget _buildPlatformAdminView() {
    final redes = widget.controller.redes;
    final activeRedeId =
        _selectedRedeId ?? (redes.isNotEmpty ? redes.first.id : null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionCard(
          title: 'Redes Cadastradas (${redes.length})',
          child: redes.isEmpty
              ? const Text('Nenhuma Rede cadastrada.')
              : Column(
                  children: redes
                      .map(
                        (r) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            r.nome,
                            style: WayfinderTypography.display(fontSize: 15),
                          ),
                          subtitle: Text(
                            r.slug,
                            style: WayfinderTypography.telemetry(fontSize: 12),
                          ),
                        ),
                      )
                      .toList(),
                ),
        ),
        const SizedBox(height: 16),
        _SectionCard(
          title: 'Provisionar Nova Rede',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('rede-nome-field'),
                controller: _redeNomeCtrl,
                decoration: const InputDecoration(labelText: 'Nome da Rede'),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('rede-slug-field'),
                controller: _redeSlugCtrl,
                decoration: const InputDecoration(labelText: 'Slug (ex: rede-sul)'),
              ),
              const SizedBox(height: 12),
              ElevatedButton(
                key: const Key('create-rede-btn'),
                onPressed: widget.controller.isBusy
                    ? null
                    : () => widget.controller.createRede(
                          nome: _redeNomeCtrl.text,
                          slug: _redeSlugCtrl.text,
                        ),
                child: const Text('Criar Rede'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _SectionCard(
          title: 'Cadastrar Admin da Rede',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (redes.isNotEmpty)
                DropdownButtonFormField<String>(
                  initialValue: activeRedeId,
                  items: redes
                      .map(
                        (r) => DropdownMenuItem(
                          value: r.id,
                          child: Text(r.nome),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setState(() => _selectedRedeId = value),
                  decoration: const InputDecoration(labelText: 'Rede'),
                ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('rede-admin-email-field'),
                controller: _redeAdminEmailCtrl,
                decoration: const InputDecoration(
                  labelText: 'E-mail do Admin da Rede',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('rede-admin-password-field'),
                controller: _redeAdminPassCtrl,
                decoration: const InputDecoration(labelText: 'Senha inicial'),
                obscureText: true,
              ),
              const SizedBox(height: 12),
              ElevatedButton(
                key: const Key('create-rede-admin-btn'),
                onPressed: widget.controller.isBusy || activeRedeId == null
                    ? null
                    : () => widget.controller.createRedeAdmin(
                          redeId: activeRedeId,
                          email: _redeAdminEmailCtrl.text,
                          password: _redeAdminPassCtrl.text,
                        ),
                child: const Text('Criar Admin da Rede'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCatalogoShortcutCard() {
    return _SectionCard(
      title: 'Catalogo Base de Produtos da Rede',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Mantenha Produtos com codigo_interno, 0..N EANs, sinonimos, fotos S3 e importacao CSV.',
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: ElevatedButton(
              key: const Key('open-catalogo-btn'),
              onPressed: () {
                final client = widget.catalogoApiClient ??
                    HttpCatalogoApiClient(
                      baseUrl: const String.fromEnvironment(
                        'API_BASE_URL',
                        defaultValue: 'http://127.0.0.1:3333',
                      ),
                    );
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => CatalogoProdutosScreen(
                      apiClient: client,
                      sessionController: widget.controller,
                      acceptedFilePicker: widget.acceptedFilePicker,
                      fileDownloader: widget.fileDownloader,
                    ),
                  ),
                );
              },
              child: const Text('Catalogo de Produtos'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRedeAdminView() {
    final lojas = widget.controller.lojas;
    final operadores = widget.controller.operadores;
    final validSelectedLojaIds = _selectedOperadorLojaIds
        .where((id) => lojas.any((loja) => loja.id == id))
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildCatalogoShortcutCard(),
        const SizedBox(height: 16),
        _SectionCard(
          title: 'Lojas da Rede (${lojas.length})',
          child: _buildLojaList(lojas),
        ),
        const SizedBox(height: 16),
        _SectionCard(
          title: 'Cadastrar Nova Loja',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('loja-codigo-field'),
                controller: _lojaCodigoCtrl,
                decoration: const InputDecoration(labelText: 'Codigo da Loja'),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('loja-nome-field'),
                controller: _lojaNomeCtrl,
                decoration: const InputDecoration(labelText: 'Nome da Loja'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('loja-lat-field'),
                      controller: _lojaLatCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Latitude (opcional)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      key: const Key('loja-lon-field'),
                      controller: _lojaLonCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Longitude (opcional)',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ElevatedButton(
                key: const Key('create-loja-btn'),
                onPressed: widget.controller.isBusy ? null : _submitCreateLoja,
                child: const Text('Cadastrar Loja'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _SectionCard(
          title: 'Operadores da Loja (${operadores.length})',
          child: operadores.isEmpty
              ? const Text('Nenhum Operador da Loja cadastrado.')
              : Column(
                  children: operadores
                      .map(
                        (op) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(op.email, style: WayfinderTypography.body()),
                          subtitle: Text(
                            '${op.lojaIds.length} Loja(s) atribuida(s)',
                            style: WayfinderTypography.telemetry(fontSize: 12),
                          ),
                          trailing: TextButton(
                            key: Key('edit-operador-lojas-${op.id}'),
                            onPressed: () => _openReassignDialog(op),
                            child: const Text('Editar Lojas'),
                          ),
                        ),
                      )
                      .toList(),
                ),
        ),
        const SizedBox(height: 16),
        _SectionCard(
          title: 'Vincular Operador da Loja',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('operador-email-field'),
                controller: _operadorEmailCtrl,
                decoration: const InputDecoration(
                  labelText: 'E-mail do Operador da Loja',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('operador-password-field'),
                controller: _operadorPassCtrl,
                decoration: const InputDecoration(labelText: 'Senha inicial'),
                obscureText: true,
              ),
              const SizedBox(height: 10),
              _LojaSelectionChecklist(
                lojas: lojas,
                selectedIds: _selectedOperadorLojaIds,
                keyPrefix: 'op-loja-check',
                onToggle: (lojaId, checked) {
                  setState(() {
                    if (checked) {
                      _selectedOperadorLojaIds.add(lojaId);
                    } else {
                      _selectedOperadorLojaIds.remove(lojaId);
                    }
                  });
                },
              ),
              const SizedBox(height: 12),
              ElevatedButton(
                key: const Key('create-operador-btn'),
                onPressed: widget.controller.isBusy || validSelectedLojaIds.isEmpty
                    ? null
                    : () {
                        _clearLocalValidation();
                        widget.controller.createOperador(
                          email: _operadorEmailCtrl.text,
                          password: _operadorPassCtrl.text,
                          lojaIds: validSelectedLojaIds,
                        );
                      },
                child: const Text('Criar Operador da Loja'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildOperadorView() {
    final lojas = widget.controller.lojas;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildCatalogoShortcutCard(),
        const SizedBox(height: 16),
        _SectionCard(
          title: 'Lojas Atribuidas (${lojas.length})',
          child: _buildLojaList(lojas),
        ),
      ],
    );
  }

  Widget _buildLojaList(List<LojaSummary> lojas) {
    if (lojas.isEmpty) {
      return const Text('Nenhuma Loja disponivel.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: lojas
          .map(
            (loja) => Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: WayfinderTokens.paper50,
                border: Border.all(color: WayfinderTokens.ink950, width: 1.5),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: WayfinderTokens.ink950,
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          loja.codigo,
                          style: WayfinderTypography.telemetry(
                            fontSize: 12,
                            color: WayfinderTokens.paper0,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          loja.nome,
                          style: WayfinderTypography.display(fontSize: 15),
                        ),
                      ),
                      if (loja.latitude != null && loja.longitude != null)
                        Text(
                          '(${loja.latitude!.toStringAsFixed(4)}, ${loja.longitude!.toStringAsFixed(4)})',
                          style: WayfinderTypography.telemetry(
                            fontSize: 11,
                            color: WayfinderTokens.ink600,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton(
                        key: Key('open-planta-editor-${loja.id}'),
                        onPressed: () {
                          final client = widget.plantaApiClient ??
                              HttpPlantaApiClient(
                                baseUrl: const String.fromEnvironment(
                                  'API_BASE_URL',
                                  defaultValue: 'http://127.0.0.1:3333',
                                ),
                              );
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => PlantaEditorScreen(
                                loja: loja,
                                apiClient: client,
                                sessionController: widget.controller,
                                referenceFilePicker:
                                    widget.referenceFilePicker,
                                fileDownloader: widget.fileDownloader,
                              ),
                            ),
                          );
                        },
                        child: const Text('Editor de Planta'),
                      ),
                      OutlinedButton(
                        key: Key('open-alocacoes-${loja.id}'),
                        onPressed: () {
                          final client = widget.alocacoesApiClient ??
                              HttpAlocacoesApiClient(
                                baseUrl: const String.fromEnvironment(
                                  'API_BASE_URL',
                                  defaultValue: 'http://127.0.0.1:3333',
                                ),
                              );
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => AlocacoesLojaScreen(
                                loja: loja,
                                apiClient: client,
                                sessionController: widget.controller,
                                acceptedFilePicker: widget.acceptedFilePicker,
                                fileDownloader: widget.fileDownloader,
                              ),
                            ),
                          );
                        },
                        child: const Text('Alocacoes e CSV'),
                      ),
                      OutlinedButton(
                        key: Key('open-demandas-${loja.id}'),
                        onPressed: () {
                          const apiBase = String.fromEnvironment(
                            'API_BASE_URL',
                            defaultValue: 'http://127.0.0.1:3333',
                          );
                          final demClient = widget.demandasApiClient ??
                              HttpDemandasApiClient(baseUrl: apiBase);
                          final alocClient = widget.alocacoesApiClient ??
                              HttpAlocacoesApiClient(baseUrl: apiBase);
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => DemandasLojaScreen(
                                loja: loja,
                                demandasApiClient: demClient,
                                alocacoesApiClient: alocClient,
                                sessionController: widget.controller,
                                acceptedFilePicker: widget.acceptedFilePicker,
                                fileDownloader: widget.fileDownloader,
                              ),
                            ),
                          );
                        },
                        child: const Text('Demandas sem localizacao'),
                      ),
                      ElevatedButton(
                        key: Key('open-modo-campo-${loja.id}'),
                        onPressed: () {
                          const apiBase = String.fromEnvironment(
                            'API_BASE_URL',
                            defaultValue: 'http://127.0.0.1:3333',
                          );
                          final plantaClient = widget.plantaApiClient ??
                              HttpPlantaApiClient(baseUrl: apiBase);
                          final alocClient = widget.alocacoesApiClient ??
                              HttpAlocacoesApiClient(baseUrl: apiBase);
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => ModoCampoScreen(
                                loja: loja,
                                plantaApiClient: plantaClient,
                                alocacoesApiClient: alocClient,
                                sessionController: widget.controller,
                                barcodeScanner: widget.barcodeScanner,
                              ),
                            ),
                          );
                        },
                        child: const Text('Modo Campo (Celular)'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          )
          .toList(),
    );
  }
}

class _LojaSelectionChecklist extends StatelessWidget {
  const _LojaSelectionChecklist({
    required this.lojas,
    required this.selectedIds,
    required this.keyPrefix,
    required this.onToggle,
  });

  final List<LojaSummary> lojas;
  final Set<String> selectedIds;
  final String keyPrefix;
  final void Function(String lojaId, bool checked) onToggle;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: lojas
          .map(
            (loja) => CheckboxListTile(
              key: Key('$keyPrefix-${loja.id}'),
              value: selectedIds.contains(loja.id),
              title: Text('${loja.codigo} · ${loja.nome}'),
              onChanged: (checked) => onToggle(loja.id, checked == true),
            ),
          )
          .toList(),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.child,
  });

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: WayfinderTokens.paper0,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: WayfinderTokens.paper200, width: 1.5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: WayfinderTypography.display(fontSize: 17)),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _BannerBox extends StatelessWidget {
  const _BannerBox({
    required this.message,
    required this.background,
    required this.border,
    required this.textColor,
  });

  final String message;
  final Color background;
  final Color border;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: background,
        border: Border.all(color: border, width: 1.5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        message,
        style: WayfinderTypography.body(
          color: textColor,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
