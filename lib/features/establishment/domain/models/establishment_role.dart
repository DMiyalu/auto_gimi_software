/// Rôle d'un utilisateur à l'intérieur d'un établissement.
enum EstablishmentRole {
  owner,
  manager,
  agent;

  String get firestoreValue => switch (this) {
    owner => 'owner',
    manager => 'manager',
    agent => 'agent',
  };

  String get label => switch (this) {
    owner => 'Propriétaire',
    manager => 'Gérant',
    agent => 'Agent',
  };

  bool get canInviteMembers => this == owner || this == manager;
  bool get canManageCatalog => this == owner || this == manager;
  bool get canConfigureEstablishment => this == owner || this == manager;
  bool get canCreateActivities => true;

  /// Gestion : valide les envois (lignes commande) saisis par les agents.
  /// Les envois d'un gérant/propriétaire sont validés automatiquement.
  bool get canValidateOrderLines => this == owner || this == manager;

  /// Gestion : réduire/supprimer un produit validé ou annuler une commande.
  bool get canReduceOrCancelOrder => this == owner || this == manager;

  /// Gestion : encaisser l'argent d'une commande.
  bool get canCollectPayment => this == owner || this == manager;

  /// Gestion : suivre et clôturer la caisse.
  bool get canManageCaisse => this == owner || this == manager;

  /// Opérationnel : l'agent ne voit que ses propres activités (commandes
  /// dont il est le serveur), y compris dans ses rapports. La gestion voit
  /// toutes les opérations de l'établissement.
  bool get seesOnlyOwnActivities => this == agent;

  /// Pilotage : tableau de bord d'administration.
  bool get canAccessPilotage => this == owner;

  /// Niveau fonctionnel affiché (opérationnel / gestion / pilotage).
  String get levelLabel => switch (this) {
    owner => 'Pilotage',
    manager => 'Gestion',
    agent => 'Opérationnel',
  };

  /// Rôles qu'un membre avec ce rôle peut attribuer lors d'une invitation.
  List<EstablishmentRole> get invitableRoles => switch (this) {
    owner => const [agent, manager, owner],
    manager => const [agent, manager],
    agent => const [],
  };

  bool canInviteAs(EstablishmentRole role) => invitableRoles.contains(role);

  static EstablishmentRole fromFirestore(String? value) {
    return EstablishmentRole.values.firstWhere(
      (role) => role.firestoreValue == value,
      orElse: () => EstablishmentRole.agent,
    );
  }
}
