enum AdminRole {
  adminPlataforma('admin_plataforma', 'Admin da Plataforma'),
  adminRede('admin_rede', 'Admin da Rede'),
  operadorLoja('operador_loja', 'Operador da Loja');

  const AdminRole(this.wireName, this.label);

  final String wireName;
  final String label;

  static AdminRole fromWire(String raw) {
    return AdminRole.values.firstWhere(
      (role) => role.wireName == raw,
      orElse: () => throw FormatException('Papel desconhecido: $raw'),
    );
  }
}

class AdminAccount {
  const AdminAccount({
    required this.id,
    required this.email,
    required this.role,
    this.redeId,
    this.lojaIds = const [],
  });

  final String id;
  final String email;
  final AdminRole role;
  final String? redeId;
  final List<String> lojaIds;

  factory AdminAccount.fromJson(Map<String, dynamic> json) {
    final rawLojas = json['loja_ids'] as List<dynamic>? ?? const [];
    return AdminAccount(
      id: json['id'] as String,
      email: json['email'] as String,
      role: AdminRole.fromWire(json['role'] as String),
      redeId: json['rede_id'] as String?,
      lojaIds: rawLojas.map((e) => e as String).toList(),
    );
  }
}

class AuthSession {
  const AuthSession({
    required this.accessToken,
    required this.refreshToken,
    required this.account,
  });

  final String accessToken;
  final String refreshToken;
  final AdminAccount account;

  factory AuthSession.fromJson(Map<String, dynamic> json) {
    return AuthSession(
      accessToken: json['access_token'] as String,
      refreshToken: json['refresh_token'] as String,
      account: AdminAccount.fromJson(json['account'] as Map<String, dynamic>),
    );
  }
}

class RedeSummary {
  const RedeSummary({
    required this.id,
    required this.nome,
    required this.slug,
  });

  final String id;
  final String nome;
  final String slug;

  factory RedeSummary.fromJson(Map<String, dynamic> json) {
    return RedeSummary(
      id: json['id'] as String,
      nome: json['nome'] as String,
      slug: json['slug'] as String,
    );
  }
}

class LojaSummary {
  const LojaSummary({
    required this.id,
    required this.redeId,
    required this.codigo,
    required this.nome,
    this.latitude,
    this.longitude,
  });

  final String id;
  final String redeId;
  final String codigo;
  final String nome;
  final double? latitude;
  final double? longitude;

  factory LojaSummary.fromJson(Map<String, dynamic> json) {
    final lat = json['latitude'];
    final lon = json['longitude'];
    return LojaSummary(
      id: json['id'] as String,
      redeId: json['rede_id'] as String,
      codigo: json['codigo'] as String,
      nome: json['nome'] as String,
      latitude: lat is num ? lat.toDouble() : null,
      longitude: lon is num ? lon.toDouble() : null,
    );
  }
}

class AdminApiException implements Exception {
  const AdminApiException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => 'AdminApiException($statusCode): $message';
}
