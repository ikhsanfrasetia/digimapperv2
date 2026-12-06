import 'dart:convert';

/// Authenticated user identity returned by Central Backend API (`/api/v1/auth/*`).
class AuthUser {
  final String id;
  final String email;
  final String displayName;
  final String accountType; // 'PERSONAL' | 'ENTERPRISE'
  final bool emailVerified;
  final String? organizationId;
  final String role;
  final List<String> permissions;

  const AuthUser({
    required this.id,
    required this.email,
    this.displayName = '',
    this.accountType = 'PERSONAL',
    this.emailVerified = true,
    this.organizationId,
    this.role = 'USER',
    this.permissions = const [],
  });

  /// Alias used by `UserStorage` workspace isolation.
  String get uid => id;

  bool get hasOrganization =>
      organizationId != null && organizationId!.trim().isNotEmpty;

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    final rawPerms = json['permissions'];
    final perms = <String>[];
    if (rawPerms is List) {
      for (final p in rawPerms) {
        if (p != null) perms.add(p.toString());
      }
    }

    final rawVerified = json['email_verified'] ?? json['emailVerified'];
    final isVerified = rawVerified is bool
        ? rawVerified
        : (rawVerified == null ? true : rawVerified.toString() == 'true');

    return AuthUser(
      id: (json['id'] ?? json['user_id'] ?? json['userId'] ?? json['sub'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      displayName: (json['display_name'] ?? json['displayName'] ?? json['name'] ?? '').toString(),
      accountType: (json['account_type'] ?? json['accountType'] ?? 'PERSONAL')
          .toString()
          .toUpperCase(),
      emailVerified: isVerified,
      organizationId: (json['organization_id'] ?? json['organizationId'])?.toString(),
      role: (json['role'] ?? 'USER').toString(),
      permissions: perms,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'email': email,
      'display_name': displayName,
      'account_type': accountType,
      'email_verified': emailVerified,
      'organization_id': organizationId,
      'role': role,
      'permissions': permissions,
    };
  }

  AuthUser copyWith({
    String? id,
    String? email,
    String? displayName,
    String? accountType,
    bool? emailVerified,
    String? organizationId,
    String? role,
    List<String>? permissions,
  }) {
    return AuthUser(
      id: id ?? this.id,
      email: email ?? this.email,
      displayName: displayName ?? this.displayName,
      accountType: accountType ?? this.accountType,
      emailVerified: emailVerified ?? this.emailVerified,
      organizationId: organizationId ?? this.organizationId,
      role: role ?? this.role,
      permissions: permissions ?? this.permissions,
    );
  }
}

/// JWT session persisted in `FlutterSecureStorage`.
class AuthSession {
  final String accessToken;
  final String refreshToken;
  final AuthUser user;

  const AuthSession({
    required this.accessToken,
    required this.refreshToken,
    required this.user,
  });

  static Map<String, dynamic> _unwrapData(Map<String, dynamic> json) {
    final data = json['data'];
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    return json;
  }

  factory AuthSession.fromLoginPayload(
    Map<String, dynamic> json, {
    String fallbackEmail = '',
  }) {
    final root = _unwrapData(json);
    final accessToken =
        (root['access_token'] ?? root['accessToken'] ?? root['token'] ?? '')
            .toString();
    final refreshToken =
        (root['refresh_token'] ?? root['refreshToken'] ?? '').toString();

    final rawUser = root['user'];
    AuthUser user;
    if (rawUser is Map) {
      user = AuthUser.fromJson(Map<String, dynamic>.from(rawUser));
    } else {
      user = _userFromJwtClaims(accessToken, fallbackEmail: fallbackEmail);
    }

    if (user.id.isEmpty || user.organizationId == null) {
      final claims = _decodeJwtClaims(accessToken);
      if (claims != null) {
        user = user.copyWith(
          id: user.id.isNotEmpty
              ? user.id
              : (claims['sub'] ?? claims['userId'] ?? claims['id'] ?? '').toString(),
          email: user.email.isNotEmpty
              ? user.email
              : (claims['email'] ?? fallbackEmail).toString(),
          organizationId: user.organizationId ??
              (claims['organizationId'] ?? claims['organization_id'])?.toString(),
        );
      }
    }

    if (user.email.isEmpty && fallbackEmail.isNotEmpty) {
      user = user.copyWith(email: fallbackEmail);
    }

    return AuthSession(
      accessToken: accessToken,
      refreshToken: refreshToken,
      user: user,
    );
  }

  factory AuthSession.fromRefreshPayload(
    Map<String, dynamic> json, {
    required AuthSession fallback,
  }) {
    final root = _unwrapData(json);
    final accessToken =
        (root['access_token'] ?? root['accessToken'] ?? root['token'] ?? fallback.accessToken)
            .toString();
    final refreshToken =
        (root['refresh_token'] ?? root['refreshToken'] ?? fallback.refreshToken)
            .toString();

    AuthUser user = fallback.user;
    final rawUser = root['user'];
    if (rawUser is Map) {
      user = AuthUser.fromJson(Map<String, dynamic>.from(rawUser));
    } else {
      final claims = _decodeJwtClaims(accessToken);
      if (claims != null) {
        final perms = claims['permissions'] is List
            ? (claims['permissions'] as List).map((e) => e.toString()).toList()
            : user.permissions;
        user = user.copyWith(
          organizationId: (claims['organizationId'] ??
                  claims['organization_id'] ??
                  user.organizationId)
              ?.toString(),
          role: (claims['role'] ?? user.role).toString(),
          permissions: perms,
        );
      }
    }

    return AuthSession(
      accessToken: accessToken,
      refreshToken: refreshToken,
      user: user,
    );
  }

  factory AuthSession.fromStorageJson(Map<String, dynamic> json) {
    return AuthSession(
      accessToken: (json['access_token'] ?? '').toString(),
      refreshToken: (json['refresh_token'] ?? '').toString(),
      user: AuthUser.fromJson(
        Map<String, dynamic>.from(json['user'] as Map? ?? const {}),
      ),
    );
  }

  Map<String, dynamic> toStorageJson() {
    return {
      'access_token': accessToken,
      'refresh_token': refreshToken,
      'user': user.toJson(),
    };
  }

  static AuthUser _userFromJwtClaims(
    String jwt, {
    String fallbackEmail = '',
  }) {
    final claims = _decodeJwtClaims(jwt) ?? const <String, dynamic>{};
    return AuthUser.fromJson({
      ...claims,
      if (!claims.containsKey('email') && fallbackEmail.isNotEmpty)
        'email': fallbackEmail,
    });
  }

  static Map<String, dynamic>? _decodeJwtClaims(String jwt) {
    try {
      final parts = jwt.split('.');
      if (parts.length != 3) return null;
      final normalized = base64Url.normalize(parts[1]);
      final jsonStr = utf8.decode(base64Url.decode(normalized));
      final decoded = jsonDecode(jsonStr);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      return null;
    } catch (_) {
      return null;
    }
  }
}
