// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class AppLocalizationsFr extends AppLocalizations {
  AppLocalizationsFr([String locale = 'fr']) : super(locale);

  @override
  String get appTitle => 'ATACK PLUS';

  @override
  String get close => 'Fermer';

  @override
  String get languageMenuLabel => 'Langue';

  @override
  String get languagePickerTitle => 'Langue de l\'interface';

  @override
  String get languageOptionSystem => 'Suivre la langue de l\'appareil';

  @override
  String get languageOptionFrench => 'Français';

  @override
  String get languageOptionArabic => 'العربية';

  @override
  String get languageChangeConfirmed => 'Langue de l\'interface modifiée.';

  @override
  String get languageSaveError =>
      'Impossible d\'enregistrer le choix de la langue. Réessayez.';

  @override
  String get syncCompleted => 'Synchronisation terminée';

  @override
  String get syncSessionExpired =>
      'Session expirée ou appareil. Connectez-vous à nouveau et demandez au propriétaire de relier';

  @override
  String get syncServerFailed =>
      'La synchronisation a échoué côté serveur. Les opérations locales sont conservées pour réessayer.';

  @override
  String get syncNoConnection =>
      'Aucune connexion. Les opérations locales en attente.';

  @override
  String get syncTimeout => 'Délai dépassé. Les opérations locales en attente.';

  @override
  String get syncUnexpectedError =>
      'Erreur inattendue lors de la synchronisation. Vérifiez le journal de diagnostic.';

  @override
  String get sellerAccountTitle => 'Compte vendeur';

  @override
  String get logout => 'Déconnexion';

  @override
  String get deviceCredentialReadError =>
      'Impossible de lire les identifiants sécurisés de l\'appareil.';

  @override
  String get sellerDeviceNotApproved =>
      'L\'appareil n\'est pas approuvé pour la synchronisation.';

  @override
  String get sellerDeviceApproved =>
      'Appareil approuvé pour la synchronisation.';

  @override
  String get sellerDeviceApprovalHint =>
      'Demandez au propriétaire d\'approuver cet appareil, puis actualisez l\'état.';

  @override
  String greetingName(String name) {
    return 'Bonjour, $name';
  }

  @override
  String get syncing => 'Synchronisation en cours...';

  @override
  String get syncNow => 'Synchroniser maintenant';

  @override
  String get salesReturnsTitle => 'Ventes et retours';

  @override
  String sellerSyncSummary(int synced, int conflicts, int pending, int pulled) {
    return 'Envoyées : $synced · Conflits : $conflicts · En attente : $pending · Événements reçus : $pulled';
  }

  @override
  String get configErrorInvalidUrl => 'L\'URL Supabase n\'est pas valide.';

  @override
  String get configErrorMissingKey => 'La clé Supabase est manquante.';

  @override
  String get configErrorMissingAuth =>
      'Le service d\'authentification n\'est pas configuré.';

  @override
  String get configErrorMissingDatabase =>
      'La base de données locale n\'est pas configurée.';

  @override
  String get configRequiredTitle => 'Configuration requise';

  @override
  String get configRequiredHint =>
      'Définissez les variables d\'environnement SUPABASE_URL et SUPABASE_PUBLISHABLE_KEY puis redémarrez.';

  @override
  String get sessionCheckError => 'Impossible de vérifier la session.';

  @override
  String get retry => 'Réessayer';

  @override
  String get loginTitleOwner => 'Connexion propriétaire';

  @override
  String get loginTitleSeller => 'Connexion vendeur';

  @override
  String get loginSegmentSeller => 'Vendeur';

  @override
  String get loginSegmentOwner => 'Propriétaire';

  @override
  String get loginEmailLabel => 'E-mail';

  @override
  String get loginEmailHint => 'name@example.com';

  @override
  String get loginEmailInvalid => 'Saisissez une adresse e-mail valide';

  @override
  String get loginPhoneLabel => 'Téléphone';

  @override
  String get loginPhoneHint => 'Ex. : 0550123456';

  @override
  String get loginPhoneInvalid => 'Vérifiez le format du numéro de téléphone';

  @override
  String get loginPasswordLabel => 'Mot de passe';

  @override
  String get loginPasswordHint => 'Saisissez le mot de passe';

  @override
  String get loginPasswordRequired => 'Saisissez le mot de passe';

  @override
  String get loginPasswordShow => 'Afficher le mot de passe';

  @override
  String get loginPasswordHide => 'Masquer le mot de passe';

  @override
  String get loginSubmit => 'Se connecter';

  @override
  String get loginFooter =>
      'L\'accès est réservé au propriétaire créé par administration et aux comptes vendeurs créés par le propriétaire.';

  @override
  String get loginConnectionError =>
      'Impossible de contacter le service des comptes. Vérifiez la connexion puis réessayez.';

  @override
  String get brandSubtitle =>
      'Gestion du commerce de gros et des produits ménagers';

  @override
  String get brandPanelText =>
      'Une plateforme unique pour gérer la vente en gros, le stock et les ventes.';

  @override
  String get syncCompletedNoPendingNoConflict =>
      'Terminée sans opérations en attente ni conflits.';

  @override
  String get syncError1Conflict =>
      'Terminée avec 1 opération refusée à corriger.';

  @override
  String get syncError2Conflicts => 'Terminée avec 2 conflits à examiner.';

  @override
  String get syncPending3 => 'Terminée, il reste 3 opérations en attente.';

  @override
  String get syncDiagnostics => 'Diagnostic des phases de synchronisation';

  @override
  String get syncSyncedOperations => 'Opérations envoyées:';

  @override
  String get syncConflicts => 'Conflits';

  @override
  String get syncPending => 'Bientôt';

  @override
  String get completed => 'Terminées';

  @override
  String get completed_with_attention => 'Terminées avec éléments à suivre';

  @override
  String get failed => 'Échouées';

  @override
  String get skipped => 'Ignorées';

  @override
  String get pending => 'En attente';

  @override
  String get syncedOperations => 'Opérations envoyées:';

  @override
  String get conflictedOperations => 'Conflits';

  @override
  String get pendingOperations => 'En attente';

  @override
  String get pulledEvents => 'Événements reçus:';

  @override
  String get settingsNotAvailable =>
      'Aucune configuration générale disponible pour linstant';

  @override
  String get backupNotAvailable => 'Sauvegarde non disponible pour le moment.';

  @override
  String get noSettings => 'Aucune configuration générale disponible.';

  @override
  String get deviceNotApproved =>
      'Appareil non approuvé pour la synchronisation';

  @override
  String get deviceApproved => 'Appareil approuvé pour la synchronisation';

  @override
  String helloName(String name) {
    return 'Bonjour, $name';
  }

  @override
  String get ownerDashboard => 'Tableau de bord';

  @override
  String ownerDashboardName(String name) {
    return 'Tableau de bord du propriétaire · $name';
  }

  @override
  String get menuSales => 'Ventes';

  @override
  String get menuProducts => 'Produits';

  @override
  String get menuInventory => 'Stock';

  @override
  String get menuCustomers => 'Clients';

  @override
  String get menuPurchases => 'Achats';

  @override
  String get menuFinance => 'Finance';

  @override
  String get menuReports => 'Rapports';

  @override
  String get menuSellers => 'Gestion des vendeurs';

  @override
  String get sectionLabel => 'Sections';

  @override
  String get reportsTitle => 'Rapports comptables';

  @override
  String get appVersion => 'Version 1.0.0 (1)';

  @override
  String get appDescription =>
      'Gestion des ventes, du stock et de la comptabilité.';

  @override
  String get ownerSectionSales => 'Ventes et factures';

  @override
  String get ownerSectionProducts => 'Produits';

  @override
  String get ownerSectionInventory => 'Stock et entrepôts';

  @override
  String get ownerSectionCustomers => 'Clients et dettes';

  @override
  String get ownerSectionPurchases => 'Achats et fournisseurs';

  @override
  String get ownerSectionFinance => 'Dépenses et revenus';

  @override
  String get ownerSectionReports => 'Rapports comptables';

  @override
  String get ownerSectionSellers => 'Gestion des vendeurs et appareils';

  @override
  String get menuLanguage => 'Langue';

  @override
  String get menuAppInfo => 'Infos de l\'application';

  @override
  String get menuBackup => 'Sauvegarde';

  @override
  String get menuSettings => 'Paramètres';

  @override
  String get syncStatusCompleted => 'Terminées';

  @override
  String get syncStatusFailed => 'Échouées';

  @override
  String get syncStatusSkipped => 'Ignorées';

  @override
  String get syncStatusPending => 'En attente';

  @override
  String get syncStatusCompletedAttention => 'Terminées avec éléments à suivre';

  @override
  String syncErrorOperationsRefused(int count) {
    return 'Terminé avec $count opérations refusées à corriger.';
  }

  @override
  String syncErrorConflicts(int count) {
    return 'Terminé avec $count conflits à examiner.';
  }

  @override
  String syncPendingOperations(int count) {
    return 'Cycle terminé, $count opérations en attente.';
  }

  @override
  String get syncInProgress => 'Synchronisation en cours';

  @override
  String get ownerDashboardTitle => 'Tableau de bord du propriétaire';

  @override
  String get actionSync => 'Synchroniser maintenant';

  @override
  String get actionLogout => 'Déconnexion';

  @override
  String get actionClose => 'Fermer';

  @override
  String get actionRetry => 'Réessayer';

  @override
  String get actionConfirm => 'Confirmer';

  @override
  String get actionCancel => 'Annuler';

  @override
  String get dialogTitleConfirmSettlement =>
      'Confirmation du règlement du retour';

  @override
  String dialogContentSettlement(String amount, String number) {
    return 'Un montant de $amount sera payé en espèces pour le retour $number. Cet engagement ne peut être payé qu\'une fois.';
  }

  @override
  String get dialogTitleSyncError => 'Échec de la synchronisation';

  @override
  String get dialogContentSyncError =>
      'Impossible de communiquer avec le serveur. Les opérations locales sont conservées pour réessayer';

  @override
  String get menuDevicesSync => 'Gestion des appareils et synchronisation';

  @override
  String get menuSellersPermissions => 'Gestion des vendeurs et permissions';

  @override
  String get workingNow => 'En fonctionnement';

  @override
  String get deferredNotAvailable => 'Différé — pas encore disponible';

  @override
  String get sellerManagementTitle => 'Gestion des vendeurs';

  @override
  String get sellerManagementSubtitle =>
      'Création de comptes vendeurs et liaison d\'appareils. Ne envoyez pas les mots de passe temporaires par SMS.';

  @override
  String get sellerNameLabel => 'Nom du vendeur';

  @override
  String get sellerPhoneLabel => 'Téléphone du vendeur';

  @override
  String get sellerPhoneFormatHint => '0550123456 ou +213...';

  @override
  String get sellerNameLength => 'Entrez un nom de 2 à 160 caractères.';

  @override
  String get sellerSavePassword =>
      'Enregistrez-la et remettez-la au vendeur en toute sécurité. Ne l\'envoyez pas par SMS.';

  @override
  String get sellerPasswordRecovery => 'Récupération du mot de passe';

  @override
  String get sellerCreateAccount => 'Créer un compte';

  @override
  String get sellerCreateAccountBtn => 'Créer un compte vendeur';

  @override
  String get sellerRetryRequest => 'Réessayer la récupération de la demande';

  @override
  String get sellerCancel => 'Annuler';

  @override
  String get sellerUnknownError =>
      'Impossible de créer le compte depuis le serveur. Vérifiez la connexion et réessayez.';

  @override
  String get sellerPersistError =>
      'Impossible de créer le compte. Conservez les données et réessayez.';

  @override
  String get sellerLoadRequestError =>
      'Impossible de récupérer la demande de création précédente. Aucune nouvelle demande ne sera démarrée avant lecture sécurisée.';

  @override
  String get sellerPhoneVerifyError =>
      'Impossible de vérifier l\'identité du téléphone; le compte existant n\'a pas été modifié.';

  @override
  String get sellerLoadReturnsError =>
      'Impossible de charger les engagements de retour. Vérifiez la connexion et les autorisations.';

  @override
  String get sellerLoadSellersError =>
      'Impossible de charger la liste des vendeurs. Vérifiez la connexion et les autorisations.';

  @override
  String get sellerDeleteRecordError =>
      'Impossible de supprimer l\'enregistrement sécurisé; il restera récupérable pour le même propriétaire.';

  @override
  String get sellerSaveLoadError =>
      'Impossible d\'enregistrer ou de récupérer la demande de création du vendeur de manière sécurisée. Aucune nouvelle demande ne sera démarrée sans sauvegarde.';

  @override
  String get sellerSyncError =>
      'Impossible de relier l\'appareil. Vérifiez l\'autorisation sync.manage et la connexion.';

  @override
  String sellerRefundError(Object message) {
    return 'Impossible de payer le retour: $message';
  }

  @override
  String get sellerConfirmSettlement => 'Confirmation du paiement';

  @override
  String get sellerRefundNoPending => 'Aucun engagement de retour en attente.';

  @override
  String get sellerRefundNoSellers => 'Aucun compte vendeur pour le moment.';

  @override
  String get sellerRefundCannotReimburse =>
      'Cet engagement ne peut pas être remboursé à nouveau.';

  @override
  String get sellerServerDidNotConfirm =>
      'Le serveur n\'a pas confirmé le paiement; vérifiez l\'état avant de réessayer.';

  @override
  String get sellerSyncPending =>
      'Demande en cours non terminée. Une nouvelle tentative du même demande sera faite pour récupérer le résultat; les données ne peuvent pas être modifiées pour le moment.';

  @override
  String get sellerCreationInProgress => 'Création en cours...';

  @override
  String get sellerRefundInProgress => 'Paiement en cours...';

  @override
  String get sellerOwner => 'Propriétaire';

  @override
  String get sellerActive => 'Actif';

  @override
  String get sellerInactive => 'Désactivé';

  @override
  String get sellerThisDeviceOwner =>
      'Cet appareil est enregistré sur le compte du propriétaire.';

  @override
  String get sellerOnlyOwner =>
      'Cette opération n\'est disponible que pour le propriétaire du magasin.';

  @override
  String sellerAccountHello(Object name) {
    return 'Bonjour $name';
  }

  @override
  String get sellerDeviceOwner => 'Appareil du propriétaire';

  @override
  String get sellerLinkDevice => 'Lier cet appareil au vendeur';

  @override
  String get sellerSellerAccounts => 'Comptes vendeurs';

  @override
  String get sellerSavedPassword => 'Mot de passe enregistré en sécurité';

  @override
  String get sellerTemporaryPassword => 'Mot de passe temporaire :';

  @override
  String get sellerNoPendingReturns =>
      'Aucuns engagements de retour en attente.';

  @override
  String get sellerNoSellers => 'Aucun compte vendeur pour le moment.';

  @override
  String get sellerReturnAmount => 'Montant:';

  @override
  String sellerReturnNumber(Object returnNumber) {
    return '\$$returnNumber';
  }

  @override
  String get sellerUnknownReturn => 'Retour inconnu';

  @override
  String get sellerRefundCash => 'Paiement en espèces';

  @override
  String get sellerConfirmRefund => 'Confirmation du paiement';

  @override
  String get sellerCannotRefundTwice =>
      'Cet engagement ne peut pas être remboursé deux fois';

  @override
  String get sellerRefundAmountText =>
      'Le montant \$amount sera versé en espèces pour le retour \$returnNumber.';

  @override
  String get salesManagementTitle => 'Gestion des ventes et factures';

  @override
  String get salesManagementSubtitle =>
      'Vue d\'ensemble des ventes enregistrées sur cet appareil.';

  @override
  String get salesRetry => 'Réessayer';

  @override
  String get salesClose => 'Fermer';

  @override
  String get salesItems => 'Articles';

  @override
  String get salesTotal => 'Total';

  @override
  String get salesSeller => 'Vendeur';

  @override
  String get salesStatus => 'Statut';

  @override
  String get salesCustomer => 'Client';

  @override
  String get salesInvoice => 'Facture';

  @override
  String get salesQuantity => 'Quantité';

  @override
  String get salesUnitPrice => 'Prix unitaire';

  @override
  String get salesRemaining => 'Restant';

  @override
  String get salesPaid => 'Payé';

  @override
  String get salesOwner => 'Propriétaire';

  @override
  String get salesUnknownSeller => 'Vendeur inconnu';

  @override
  String get salesUnknownProduct => 'Produit inconnu';

  @override
  String get salesSearchPlaceholder => 'Facture, client ou vendeur';

  @override
  String get salesFilterBySeller => 'Filtrer par vendeur';

  @override
  String get salesAllSellers => 'Tous les vendeurs';

  @override
  String get salesUpdateLocalData => 'Mettre à jour les données locales';

  @override
  String get salesLoadSellersError =>
      'Impossible de charger les noms des vendeurs; leurs identifiants seront affichés jusqu\'à la connexion.';

  @override
  String get salesReadSalesError => 'Impossible de lire les ventes locales.';

  @override
  String get salesNoMatchingInvoices =>
      'Aucune facture correspondante dans les données locales.';

  @override
  String get salesNoItems => 'Aucun détail d\'article local.';

  @override
  String get salesNoReturns =>
      'Aucun retour enregistré localement pour cette facture.';

  @override
  String get salesRelatedReturns => 'Retours associés';

  @override
  String get salesSummaryByUser => 'Résumé des ventes par utilisateur';

  @override
  String get salesInvoicesCount => 'Nombre de factures affichées';

  @override
  String get salesTotalValue => 'Valeur totale des factures affichées';

  @override
  String get salesInvoices => 'Factures de vente';

  @override
  String get salesBeforeDiscount => 'Avant déduction des retours';

  @override
  String get salesCount => 'Nombre de factures';

  @override
  String get salesTotalLabel => 'Total';

  @override
  String get salesRemainingLabel => 'Restant';

  @override
  String get salesPaidLabel => 'Payé';

  @override
  String get sellerBusinessTitle => 'Ventes et retours';

  @override
  String get sellerNewSale => 'Nouvelle vente';

  @override
  String get sellerNewInvoice => 'Nouvelle facture de vente';

  @override
  String get sellerOfflineInvoice => 'Créer une facture de vente hors ligne';

  @override
  String get sellerSearchProduct => 'Produit ou code-barres';

  @override
  String get sellerAddByBarcode => 'Ajouter par code-barres';

  @override
  String get sellerAddItem => 'Ajouter l\'article';

  @override
  String get sellerScanBarcode =>
      'Scannez ou saisissez d\'abord le code-barres du produit.';

  @override
  String get sellerBarcodeNotFound =>
      'Le code-barres n\'est pas présent dans les données locales du magasin.';

  @override
  String get sellerBarcodeDuplicate =>
      'Le code-barres est dupliqué dans les données locales; mettez à jour la liste des produits.';

  @override
  String get sellerNoCatalog =>
      'Aucun catalogue local. Connectez-vous à Internet et synchronisez d\'abord.';

  @override
  String get sellerNoStock =>
      'Aucun stock local pour cet article dans l\'entrepôt sélectionné. Synchronisez d\'abord.';

  @override
  String get sellerNoWarehouse =>
      'Aucun entrepôt actif disponible localement. Synchronisez d\'abord.';

  @override
  String get sellerCatalogUnavailable =>
      'L\'article n\'est pas disponible dans le catalogue local. Synchronisez d\'abord.';

  @override
  String get sellerUnitUnavailable =>
      'L\'unité ou le prix de base n\'est pas disponible localement.';

  @override
  String get sellerUnitNotConfigured =>
      'L\'unité de vente n\'est pas configurée localement pour cet article.';

  @override
  String get sellerItemUnavailable =>
      'Les données du produit ne sont pas disponibles localement.';

  @override
  String get sellerStockInsufficient =>
      'Le stock local disponible est insuffisant pour cet article. Synchronisez avant d\'enregistrer la vente.';

  @override
  String get sellerCash => 'Vente au comptant';

  @override
  String get sellerCredit => 'Vente à crédit';

  @override
  String get sellerSelectCustomer =>
      'Sélectionnez un client pour la vente à crédit.';

  @override
  String get sellerTotal => 'Total';

  @override
  String get sellerPaidAmount => 'Montant reçu';

  @override
  String get sellerPaidRange =>
      'Le montant payé doit être compris entre zéro et le total.';

  @override
  String get sellerQuantity => 'Quantité';

  @override
  String get sellerQuantityPositive =>
      'La quantité doit être supérieure à zéro.';

  @override
  String get sellerQuantityDecimal =>
      'Saisissez une quantité décimale valide (4 décimales max).';

  @override
  String get sellerAmountDecimal =>
      'Saisissez un montant décimal valide jusqu\'à quatre décimales.';

  @override
  String get sellerAmountRange =>
      'Valeur du montant hors de la plage autorisée.';

  @override
  String get sellerQuantityRange =>
      'Valeur de la quantité hors de la plage autorisée.';

  @override
  String get sellerAtLeastOneItem => 'Ajoutez au moins un article.';

  @override
  String get sellerCartEmptyHint =>
      'Le produit sélectionné n\'est pas ajouté automatiquement. Utilisez + pour l\'ajouter au panier.';

  @override
  String get sellerCartTotalLabel => 'Total du panier';

  @override
  String get sellerSaveLocal => 'Enregistrer localement';

  @override
  String get sellerSaveInvoiceSuccess =>
      'La facture a été enregistrée localement et sera envoyée lors de la synchronisation.';

  @override
  String get sellerSaveInvoiceError =>
      'Impossible d\'enregistrer la facture localement. Vérifiez les données et réessayez.';

  @override
  String get sellerUpdateLocalData => 'Mettre à jour les données locales';

  @override
  String get sellerReadCatalogError => 'Impossible de lire le catalogue local.';

  @override
  String get sellerReadInvoicesError =>
      'Impossible de lire l\'historique local des factures.';

  @override
  String get sellerMatchInvoiceLineError =>
      'Impossible de faire correspondre la ligne de facture.';

  @override
  String get sellerReturnSelect =>
      'Sélectionnez la facture et l\'article, puis saisissez le motif du retour.';

  @override
  String get sellerReturnSelectItem =>
      'Sélectionnez un article et une unité de vente.';

  @override
  String get sellerReturnQty => 'Quantité retournée';

  @override
  String get sellerReturnQtyExceeds =>
      'La quantité dépasse le reste non retourné.';

  @override
  String get sellerReturnReason => 'Motif du retour';

  @override
  String get sellerReturnCondition => 'État de la marchandise';

  @override
  String get sellerReturnGood => 'Bon pour la vente';

  @override
  String get sellerReturnDefective => 'Défectueuse';

  @override
  String get sellerReturnOwnerSettlement =>
      'Engagement sur le magasin — réglé en espèces une fois par le propriétaire';

  @override
  String get sellerReturnStoreCredit =>
      'Déduire la dette puis payer le reste en espèces';

  @override
  String get sellerReturnDeductDebt =>
      'Le retour est d\'abord déduit de la dette, le reste est enregistré comme crédit client.';

  @override
  String get sellerReturnDeductThenCash =>
      'Le retour est d\'abord déduit de la dette en cours, le reste est payé en espèces.';

  @override
  String get sellerReturnStoreCommitment =>
      'Le montant est enregistré comme engagement sur le magasin, et n\'est payé qu\'une seule fois par le propriétaire.';

  @override
  String get sellerReturnSuccess =>
      'Le retour a été enregistré localement et sera envoyé lors de la synchronisation.';

  @override
  String get sellerReturnProcess => 'Retour de vente';

  @override
  String get sellerReturnSettle => 'Régler le retour';

  @override
  String get sellerNoInvoices =>
      'Aucune facture locale. Synchronisez d\'abord.';

  @override
  String get sellerNoStockAvailable =>
      'Aucun stock local pour cet article dans l\'entrepôt sélectionné. Synchronisez d\'abord.';

  @override
  String get sellerProduct => 'Produit';

  @override
  String get sellerSalesReturns => 'Ventes et retours';

  @override
  String get sellerCreditCustomer => 'Crédit client';

  @override
  String get sellerUnitPrice => 'Prix de vente approuvé';

  @override
  String get sellerReturnTitle => 'Retour de vente';

  @override
  String get businessModulesTitle => 'Gestion des unités de vente et d\'achat';

  @override
  String get businessProducts => 'Produits';

  @override
  String get businessCustomers => 'Clients';

  @override
  String get businessSuppliers => 'Fournisseurs';

  @override
  String get businessPurchases => 'Achats';

  @override
  String get businessFinance => 'Dépenses et revenus';

  @override
  String get businessReports => 'Rapports comptables';

  @override
  String get businessInventory => 'Stock et entrepôts';

  @override
  String get businessCustomersDebts => 'Clients et dettes';

  @override
  String get businessSuppliersPurchases => 'Achats et fournisseurs';

  @override
  String get businessExpensesRevenue => 'Dépenses et revenus';

  @override
  String get businessAccountingReports => 'Rapports comptables';

  @override
  String get businessRetry => 'Réessayer';

  @override
  String get businessClose => 'Fermer';

  @override
  String get businessCancel => 'Annuler';

  @override
  String get businessSave => 'Enregistrer localement';

  @override
  String get businessSaving => 'Enregistrement...';

  @override
  String get businessAddUnit => 'Ajouter une unité';

  @override
  String get businessAddProduct => 'Ajouter un produit hors ligne';

  @override
  String get businessAddCustomer => 'Ajouter un client hors ligne';

  @override
  String get businessAddSupplier => 'Ajouter un fournisseur hors ligne';

  @override
  String get businessCreateTransfer => 'Créer un transfert de stock';

  @override
  String get businessNewRevenue => 'Nouveau revenu';

  @override
  String get businessOtherRevenue => 'Autres revenus';

  @override
  String get businessNewExpense => 'Nouvelle dépense';

  @override
  String get businessExpenses => 'Dépenses';

  @override
  String get businessNewProduct => 'Nouveau produit';

  @override
  String get businessNewCustomer => 'Nouveau client';

  @override
  String get businessNewSupplier => 'Nouveau fournisseur';

  @override
  String get businessNewPurchase => 'Nouvel achat';

  @override
  String get businessStartInventory => 'Démarrer l\'inventaire';

  @override
  String get businessFullInventory => 'Inventaire complet';

  @override
  String get businessPartialInventory =>
      'Sélectionnez les produits inclus dans l\'inventaire partiel';

  @override
  String get businessStockAdjustment => 'Ajustement de stock';

  @override
  String get businessStockAdjustmentOffline => 'Ajustement de stock hors ligne';

  @override
  String get businessRecordPayment =>
      'Enregistrer un paiement client hors ligne';

  @override
  String get businessRecordSupplierPayment =>
      'Enregistrer un paiement fournisseur';

  @override
  String get businessRecordExpense => 'Enregistrer une dépense hors ligne';

  @override
  String get businessRecordRevenue => 'Enregistrer un autre revenu hors ligne';

  @override
  String get businessRecordPurchase => 'Enregistrer un achat hors ligne';

  @override
  String get businessReceive => 'Réception';

  @override
  String get businessPartialReceive => 'Réception partielle d\'achat';

  @override
  String get businessReceiveTransfer => 'Réception partielle de transfert';

  @override
  String get businessApprove => 'Approbation';

  @override
  String get businessSend => 'Envoyer';

  @override
  String get businessSendForReview => 'Envoyer pour révision';

  @override
  String get businessCancelTransfer => 'Annuler le reste';

  @override
  String get businessCancelInventory => 'Annuler l\'inventaire';

  @override
  String get businessName => 'Nom';

  @override
  String get businessBarcode => 'Code-barres';

  @override
  String get businessCategory => 'Catégorie';

  @override
  String get businessPrice => 'Prix';

  @override
  String get businessQuantity => 'Quantité';

  @override
  String get businessUnit => 'Unité';

  @override
  String get businessBaseUnit => 'Unité de base';

  @override
  String get businessUnitPrice => 'Prix unitaire';

  @override
  String get businessBasePrice => 'Prix de vente de base';

  @override
  String get businessSupplier => 'Fournisseur';

  @override
  String get businessCustomer => 'Client';

  @override
  String get businessWarehouse => 'Entrepôt';

  @override
  String get businessSourceWarehouse => 'Entrepôt source';

  @override
  String get businessDestWarehouse => 'Entrepôt de destination';

  @override
  String get businessReceivingWarehouse => 'Entrepôt de réception';

  @override
  String get businessAddress => 'Adresse';

  @override
  String get businessCity => 'Ville';

  @override
  String get businessPhone => 'Téléphone';

  @override
  String get businessTaxNumber => 'Numéro fiscal';

  @override
  String get businessDescription => 'Description';

  @override
  String get businessReason => 'Motif';

  @override
  String get businessReasonForDiff => 'Motif en cas de différence';

  @override
  String get businessPersonResponsible => 'Personne responsable';

  @override
  String get businessPaymentMethod => 'Méthode de paiement';

  @override
  String get businessPaymentTerms => 'Conditions de paiement';

  @override
  String get businessReceiptNumber => 'Numéro de reçu (optionnel)';

  @override
  String get businessRevenueAccount => 'Compte de revenu';

  @override
  String get businessExpenseAccount => 'Compte de dépense';

  @override
  String get businessCollectionAccount => 'Compte de recouvrement';

  @override
  String get businessPaymentAccount => 'Compte de paiement';

  @override
  String get businessCash => 'Espèces';

  @override
  String get businessBankTransfer => 'Virement bancaire';

  @override
  String get businessIncrease => 'Augmentation';

  @override
  String get businessDecrease => 'Diminution';

  @override
  String get businessUnitFactor =>
      'Combien d\'unités de base dans cette unité ?';

  @override
  String get businessSalePrice =>
      'Prix de vente (laisser vide pour calculer à partir du prix de base)';

  @override
  String get businessOptionalPurchasePrice => 'Prix d\'achat optionnel';

  @override
  String get businessSelectAtLeastOne =>
      'Sélectionnez au moins un produit pour l\'inventaire partiel.';

  @override
  String get businessSelectValidUnit => 'Sélectionnez une unité valide.';

  @override
  String get businessSelectProductWarehouse =>
      'Synchronisez d\'abord un produit et un entrepôt actifs.';

  @override
  String get businessSelectSupplierProductWarehouse =>
      'Synchronisez d\'abord un fournisseur, un produit et un entrepôt actifs.';

  @override
  String get businessSelectCustomer => 'Synchronisez d\'abord un client actif.';

  @override
  String get businessSelectWarehouse =>
      'Synchronisez d\'abord un entrepôt actif.';

  @override
  String get businessSelectProduct =>
      'Synchronisez d\'abord un produit actif et deux entrepôts actifs.';

  @override
  String get businessSelectActiveProduct =>
      'Synchronisez au moins un produit actif pour démarrer l\'inventaire.';

  @override
  String get businessSelectUnreceivedPurchase =>
      'Synchronisez d\'abord un achat non reçu et un entrepôt actif.';

  @override
  String get businessSelectSupplier =>
      'Synchronisez d\'abord un fournisseur actif.';

  @override
  String get businessSelectTransfer =>
      'Sélectionnez l\'achat, l\'article et l\'entrepôt.';

  @override
  String get businessNoData => 'Impossible de lire les données locales.';

  @override
  String get businessNoChanges => 'Aucune modification à enregistrer.';

  @override
  String get businessNoReceivableItems =>
      'Aucun article à recevoir pour ce transfert.';

  @override
  String get businessNoPurchaseDetails =>
      'Aucun détail d\'article local pour cet achat.';

  @override
  String get businessNoLocalRecords =>
      'Aucune donnée enregistrée. Synchronisez pour mettre à jour.';

  @override
  String get businessNoAccountMovements =>
      'Aucun mouvement de compte local pour cette partie.';

  @override
  String get businessNoUnits => 'Aucune unité supplémentaire pour ce produit.';

  @override
  String get businessNoWriteOperation =>
      'Les rapports sont disponibles en lecture seule.';

  @override
  String get businessSyncFirst =>
      'Synchronisez le plan comptable; un compte de revenu actif et un compte de caisse ou de banque actif sont requis.';

  @override
  String get businessSyncExpenseFirst =>
      'Synchronisez le plan comptable; un compte de dépense actif et un compte de caisse ou de banque actif sont requis.';

  @override
  String get businessInvalidData => 'Données invalides.';

  @override
  String get businessIncompleteTransfer => 'Données de transfert incomplètes.';

  @override
  String get businessIncompleteProductWarehouse =>
      'Données du produit ou de l\'entrepôt incomplètes.';

  @override
  String get businessIncompleteSupplierProduct =>
      'Données du fournisseur ou du produit incomplètes.';

  @override
  String get businessPriceOutOfRange =>
      'Le prix et l\'unité de base sont hors de la plage de modification actuellement disponible.';

  @override
  String get businessInvalidAmount => 'Valeur invalide.';

  @override
  String get businessSavedLocally =>
      'Enregistré localement; en attente de décision du serveur';

  @override
  String get businessPendingSync =>
      'Opérations en attente de synchronisation ou à réviser';

  @override
  String get businessLocalSummary =>
      'Ces données sont enregistrées sur cet appareil.';

  @override
  String get businessNotApproved => 'Non approuvé et non résolu';

  @override
  String get businessLocalReport =>
      'Ceci est un résumé local des enregistrements synchronisés, et non un substitut aux rapports comptables approuvés ou au calcul du bénéfice net.';

  @override
  String get businessServerApproval =>
      'Ne s\'applique pas automatiquement aux opérations de vente ou de stock.';

  @override
  String get businessConflictHandling =>
      'La détection de conflit signifie que le RPC a rejeté l\'opération ou a signalé un conflit; ';

  @override
  String get businessPriceChangePending =>
      'Les modifications d\'unités et de prix restent en attente localement jusqu\'à ce que le serveur les accepte.';

  @override
  String get businessUnitPricePending =>
      'Le prix de vente de base est enregistré comme opération indépendante après la création du produit; ';

  @override
  String get businessUnitPriceNote =>
      'Et les prix des unités de vente personnalisées ne changent pas.';

  @override
  String get businessPriceChangeNote =>
      'Traité par une nouvelle opération de correction de portée.';

  @override
  String get businessPriceNote =>
      'Les prix des unités personnalisées ne changent pas. Le prix dépend de l\'acceptation du serveur.';

  @override
  String get businessTransferSynced =>
      'L\'envoi du transfert a été ajouté à la file de synchronisation.';

  @override
  String get businessTransferCancelled =>
      'L\'annulation du transfert a été ajoutée à la file de synchronisation.';

  @override
  String get businessInventorySynced =>
      'L\'envoi de l\'inventaire a été ajouté à la file de synchronisation.';

  @override
  String get businessInventoryCancelled =>
      'L\'annulation de la session d\'inventaire a été ajoutée à la file de synchronisation.';

  @override
  String get businessInventoryApproved =>
      'L\'approbation de l\'inventaire a été ajoutée; le serveur appliquera les différences de stock après vérification.';

  @override
  String get businessMetadataUpdated =>
      'La modification des métadonnées a été ajoutée en attente de synchronisation.';

  @override
  String get businessSavedLocally2 =>
      'Données enregistrées localement; dépendent de l\'acceptation du serveur.';

  @override
  String get businessTransferSaved =>
      'Transfert enregistré localement; le stock ne changera pas avant l\'envoi et l\'acceptation du transfert.';

  @override
  String get businessReceiveSaved =>
      'Réception enregistrée localement en attente de synchronisation.';

  @override
  String get businessReceiveNoStock =>
      'Réception enregistrée localement; le stock ne changera pas avant l\'acceptation du serveur.';

  @override
  String get businessPurchaseSaved =>
      'Achat enregistré localement en attente de synchronisation.';

  @override
  String get businessInventorySaved =>
      'Session d\'inventaire enregistrée localement en attente de synchronisation.';

  @override
  String get businessCountSaved =>
      'Résultat du comptage enregistré localement en attente de synchronisation.';

  @override
  String get businessAdjustmentSaved =>
      'Ajustement enregistré localement en attente de synchronisation.';

  @override
  String get businessPaymentSaved =>
      'Paiement enregistré localement en attente de synchronisation.';

  @override
  String get businessExpenseSaved =>
      'Dépense enregistrée localement; sera reportée après vérification et équilibrage par le serveur.';

  @override
  String get businessRevenueSaved =>
      'Revenu enregistré localement; le serveur le reportera vers les deux comptes sélectionnés avec une écriture équilibrée.';

  @override
  String get businessProductSaved =>
      'Produit et prix enregistrés localement; en attente d\'acceptation de synchronisation.';

  @override
  String get businessPriceSaved =>
      'Modification de prix enregistrée localement; appliquée après vérification par le serveur.';

  @override
  String get businessUnitSaved =>
      'Modification d\'unité enregistrée localement en attente de confirmation du serveur.';

  @override
  String get businessMetadataSaved =>
      'Données enregistrées localement; dépendent de l\'acceptation du serveur.';

  @override
  String get businessCustomerSaved =>
      'Modification des métadonnées enregistrée en attente de synchronisation.';

  @override
  String get businessGenericSaved =>
      'Enregistré localement; en attente de décision du serveur · ';

  @override
  String get businessSuppliersBalances => 'Soldes des fournisseurs';

  @override
  String get businessItemsWithBalance => 'Articles avec solde';

  @override
  String get businessActiveCustomers => 'Clients actifs';

  @override
  String get businessActiveProducts => 'Produits actifs';

  @override
  String get businessActiveSuppliers => 'Fournisseurs actifs';

  @override
  String get businessUnreceivedPurchases => 'Achats non supprimés';

  @override
  String get businessPendingOperations =>
      'Opérations en attente de synchronisation ou à réviser';

  @override
  String get businessStockAlerts => 'Alertes de stock';

  @override
  String get businessAlertsRequireAttention => 'Alertes nécessitant un suivi';

  @override
  String get businessInventorySessions => 'Sessions d\'inventaire';

  @override
  String get businessStockMovements => 'Mouvements de stock';

  @override
  String get businessTransfers => 'Transferts de stock';

  @override
  String get businessSupplierPayments => 'Paiements fournisseurs';

  @override
  String get businessPaymentsRecorded => 'Paiements enregistrés';

  @override
  String get businessCustomerStatement => 'Relevé de compte client';

  @override
  String get businessSupplierStatement => 'Relevé de compte fournisseur';

  @override
  String get businessAccounting => 'Écritures du grand livre';

  @override
  String get businessActiveAccounting =>
      'Comptabilité approuvée ou calcul du bénéfice net.';

  @override
  String get businessLocalRecords =>
      'Ces données sont enregistrées sur cet appareil.';

  @override
  String get sellerRefundRegistered =>
      'Le remboursement du retour a été enregistré et équilibré comptablement.';

  @override
  String get sellerAccountCreated => 'Compte vendeur créé';

  @override
  String get sellerNameColon => 'Nom :';

  @override
  String get sellerPhoneColon => 'Téléphone :';

  @override
  String get sellerContinueLater => 'Continuer plus tard';

  @override
  String get sellerPasswordInstruction =>
      'Conservez-la et remettez-la au vendeur en toute sécurité. Ne l\'envoyez pas par SMS. Si vous choisissez de continuer plus tard, vous pourrez récupérer le résultat depuis cet appareil.';

  @override
  String get sellerNameLengthError => 'Entrez un nom de 2 à 160 caractères.';

  @override
  String get sellerRefreshListError =>
      'Le compte a été créé et le mot de passe temporaire remis, mais la liste des vendeurs n\'a pas pu être mise à jour.';

  @override
  String get sellerNoServerResponse =>
      'Aucune réponse du serveur. La demande a été enregistrée; réessayez avec les mêmes données pour récupérer le résultat.';

  @override
  String get sellerServerTimeout =>
      'Délai d\'attente du serveur dépassé. La demande a été enregistrée; réessayez avec les mêmes données pour récupérer le résultat.';

  @override
  String get sellerAccountCreateError =>
      'Impossible de créer le compte depuis le serveur. Réessayez après vérification de la connexion.';

  @override
  String get sellerPersistRequestError =>
      'Impossible d\'enregistrer ou de récupérer la demande de création de vendeur en toute sécurité. Aucune nouvelle demande n\'a été lancée sans enregistrement.';

  @override
  String get sellerClearRequestError =>
      'Impossible de supprimer l\'enregistrement de la demande sécurisée; il restera récupérable par le même propriétaire.';

  @override
  String get sellerPhoneInUse =>
      'Le numéro de téléphone est déjà associé à un compte ATACK PLUS.';

  @override
  String get sellerRequestChanged =>
      'Les données de la demande ont changé. Vérifiez les données et réessayez.';

  @override
  String get sellerOwnerOnly =>
      'Cette opération est réservée au propriétaire du magasin.';

  @override
  String get sellerAccountCreateGenericError =>
      'Impossible de créer le compte. Conservez les données et réessayez.';

  @override
  String get sellerDeviceOwnerMessage =>
      'Cet appareil est enregistré pour le compte du propriétaire.';

  @override
  String sellerDeviceLinked(String user) {
    return 'Cet appareil a été lié à $user. Déconnectez le propriétaire puis connectez-vous avec le compte vendeur.';
  }

  @override
  String get sellerDeviceLinkError =>
      'Impossible de lier l\'appareil. Vérifiez la permission sync.manage et la connexion.';

  @override
  String get sellerLoadRequestError2 =>
      'Impossible de récupérer une demande de création précédente. Aucune nouvelle demande ne sera lancée tant que la demande n\'est pas lue en toute sécurité.';

  @override
  String get sellerRetryLoadRequest =>
      'Réessayer la récupération de la demande';

  @override
  String get sellerPendingRequestNote =>
      'Une demande précédente est incomplète. La même demande sera réessayée pour récupérer le résultat; ses données ne peuvent pas être modifiées maintenant.';

  @override
  String get sellerNameFullLabel => 'Nom complet';

  @override
  String get sellerPhonePlaceholder => '0550123456 ou +213...';

  @override
  String get sellerCreating => 'Création en cours...';

  @override
  String get sellerCreateAccountBtn2 => 'Créer un compte';

  @override
  String get sellerRecoverPassword => 'Récupérer le mot de passe';

  @override
  String get sellerSettlementNotConfirmed =>
      'Le serveur n\'a pas confirmé le remboursement du retour; vérifiez le statut avant de réessayer.';

  @override
  String get sellerCreateSellerAccount => 'Créer un compte vendeur';

  @override
  String get sellerDeviceOwnerDesc =>
      'Le propriétaire enregistre l\'appareil depuis son compte et les autorisations de synchronisation.';

  @override
  String get sellerLogoutTooltip => 'Déconnexion';

  @override
  String get sellerRefreshList => 'Mettre à jour la liste';

  @override
  String get sellerRefreshReturns => 'Mettre à jour les engagements';

  @override
  String get sellerRegisterDevice => 'Enregistrer l\'appareil du propriétaire';

  @override
  String get sellerSellerAccountsTitle => 'Comptes vendeurs';

  @override
  String get sellerUnknownReturnsTitle => 'Engagements de retour inconnus';

  @override
  String get sellerNoPhone => 'Sans numéro';

  @override
  String get businessCorrectData =>
      'Corrigez les données et créez une nouvelle opération';

  @override
  String get businessPiece => 'pièce';

  @override
  String get businessGram => 'gramme';

  @override
  String get businessKilogram => 'kilogramme';

  @override
  String get businessLiter => 'litre';

  @override
  String get businessBox => 'boîte';

  @override
  String get businessCarton => 'carton';

  @override
  String get businessPriceChange => 'Modifier le prix de base';

  @override
  String get businessEditCustomer => 'Modifier les données du client';

  @override
  String get businessEditSupplier => 'Modifier les données du fournisseur';

  @override
  String get businessEnterPrice =>
      'Entrez le prix utilisé par défaut lors de la vente';

  @override
  String businessSaveError(String error) {
    return 'Impossible d\'enregistrer le produit localement : $error';
  }

  @override
  String businessUnits(String name) {
    return 'Unités $name';
  }

  @override
  String get businessEditUnit => 'Modifier l\'unité';

  @override
  String get businessEditUnitTooltip => 'Modifier l\'unité';

  @override
  String get dashboardMenu => 'Menu';

  @override
  String get syncPhaseInit => 'Initialisation des données locales';

  @override
  String get syncPhasePush => 'Envoi des opérations';

  @override
  String get syncPhasePull => 'Réception des mises à jour serveur';

  @override
  String get syncButtonLabel => 'Synchronisation';

  @override
  String get devicesManagementLabel => 'Gestion des appareils';

  @override
  String get deviceAuthorized => 'L\'appareil est autorisé à synchroniser.';

  @override
  String get businessEditProduct => 'Modifier les données du produit';

  @override
  String get businessProduct => 'Produit';

  @override
  String get businessAmount => 'Montant';

  @override
  String get businessReceivedQuantityNow => 'Quantité reçue maintenant';

  @override
  String get businessReceivedQuantity => 'Quantité reçue';

  @override
  String get businessTransferItem => 'Article de transfert';

  @override
  String get businessInventoryScope => 'Périmètre de l\'inventaire';

  @override
  String get businessPartialInventoryLabel => 'Inventaire partiel';

  @override
  String get businessInventoryReason => 'Motif de l\'inventaire';

  @override
  String get businessCountedQuantity => 'Quantité comptée';

  @override
  String get businessAdjustmentType => 'Type d\'ajustement';

  @override
  String get businessEditMetadata => 'Modifier les métadonnées';

  @override
  String get businessSearchByNamePhoneCode =>
      'Rechercher par nom, téléphone ou code';

  @override
  String get businessLocalSummaryNote =>
      'Résumé indicatif des données de l\'appareil. Il ne remplace pas les rapports comptables officiels.';

  @override
  String get businessNewTransfer => 'Nouveau transfert de stock';

  @override
  String get businessStartStockInventory => 'Démarrer un inventaire de stock';

  @override
  String get businessPurchase => 'Achat';

  @override
  String get businessPurchaseItem => 'Article d\'achat';

  @override
  String get businessCard => 'Carte';

  @override
  String businessPaymentTitle(String entity) {
    return 'Paiement $entity';
  }

  @override
  String get businessPaymentAccountInvalid =>
      'Le compte de paiement n\'est plus un compte caisse ou banque valide.';

  @override
  String get businessCollectionAccountInvalid =>
      'Le compte d\'encaissement n\'est plus un compte caisse ou banque valide.';

  @override
  String get businessRevenueSourceOptional => 'Source de revenu (facultatif)';

  @override
  String get businessNotSpecified => 'non spécifié';

  @override
  String businessConflictDiscovered(String code) {
    return 'Conflit découvert ($code) ; ';
  }

  @override
  String businessFinalRefusal(String code) {
    return 'Refus définitif ($code) ; ';
  }

  @override
  String businessAttempts(String count) {
    return 'tentatives $count';
  }

  @override
  String businessUnitConversionDisplay(
    String factor,
    String salePrice,
    String purchasePrice,
  ) {
    return 'Conversion : $factor · Prix de vente : $salePrice · Prix d\'achat : $purchasePrice';
  }

  @override
  String get businessPriceChangeSentAsOperation =>
      'La modification est envoyée comme opération indépendante avec vérification du prix précédent ; ';

  @override
  String get businessConflictHandlingNote =>
      'Cela ne signifie pas les accepter ou les résoudre. L\'acceptation d\'une opération Outbox n\'équivaut pas à un ACK des événements Pull. Aucune acceptation automatique des conflits monétaires ou de stock ; ';

  @override
  String get businessUnitsAndPricesPending =>
      'Les modifications d\'unités et de prix s\'appliquent après la synchronisation.';

  @override
  String get businessBasePriceSavedAsOperation =>
      'Le prix de vente de base est enregistré comme opération indépendante après la création du produit ; ';

  @override
  String get businessCode => 'Code';

  @override
  String businessAccountStatement(String type, String name) {
    return 'Relevé de compte $type — $name';
  }

  @override
  String syncResultSummary(
    int synced,
    int failed,
    int conflicted,
    int pending,
    int pulled,
  ) {
    return 'Opérations envoyées : $synced · échouées : $failed · conflits enregistrés : $conflicted · en attente : $pending · événements reçus : $pulled';
  }

  @override
  String businessRemainingAmount(String amount) {
    return 'Restant $amount';
  }

  @override
  String businessCountTitle(String name) {
    return 'Comptage $name';
  }

  @override
  String businessProductCardSubtitle(
    String barcode,
    String category,
    String price,
    String quantity,
  ) {
    return 'Code-barres : $barcode · Catégorie : $category\nPrix : $price · Stock : $quantity';
  }

  @override
  String businessStockLocationSubtitle(
    String location,
    String available,
    String reserved,
  ) {
    return 'Emplacement : $location · Disponible : $available · Réservé : $reserved';
  }

  @override
  String businessAlertSubtitle(String type, String quantity, String threshold) {
    return '$type · Quantité $quantity · Seuil $threshold';
  }

  @override
  String businessReferenceLabel(String reference) {
    return 'Référence : $reference';
  }

  @override
  String businessBalanceLabel(String balance) {
    return 'Solde : $balance';
  }

  @override
  String get businessBalanceEmpty => 'Solde : —';

  @override
  String businessCustomerSubtitle(String phone, String debt, String credit) {
    return 'Téléphone : $phone · Dette : $debt · Solde créditeur : $credit';
  }

  @override
  String businessPurchaseSummary(
    String supplier,
    String total,
    String remaining,
    String status,
  ) {
    return 'Fournisseur : $supplier · Total : $total · Restant : $remaining · Statut : $status';
  }

  @override
  String businessPurchaseLineSummary(
    String required,
    String accepted,
    String rejected,
    String closed,
  ) {
    return 'Requis : $required · Accepté : $accepted · Rejeté : $rejected · Clôturé : $closed';
  }

  @override
  String businessReceiptsTitle(String count) {
    return 'Enregistrements de réception : $count';
  }

  @override
  String businessReceiptSummary(String accepted, String rejected) {
    return 'Quantité acceptée : $accepted · Rejetée : $rejected';
  }

  @override
  String businessClosuresTitle(String count) {
    return 'Clôtures du restant : $count';
  }

  @override
  String businessAmendmentsTitle(String count) {
    return 'Modifications documentées : $count';
  }

  @override
  String businessPurchaseReturnsTitle(String count) {
    return 'Retours d\'achats : $count';
  }

  @override
  String businessReturnsTotal(String total) {
    return 'Valeur totale des retours enregistrés : $total';
  }

  @override
  String businessSupplierSubtitle(String phone, String debt) {
    return 'Téléphone : $phone · Dette : $debt';
  }

  @override
  String get businessSummaryExpenses => 'Dépenses';

  @override
  String get businessSummaryOtherRevenue => 'Autres revenus';

  @override
  String get businessSummarySales => 'Ventes';

  @override
  String get businessSummarySalesReturns => 'Retours de vente';

  @override
  String get businessSummaryPurchases => 'Achats';

  @override
  String get salesDate => 'Date';

  @override
  String sellerLocalProductsCount(Object count) {
    return 'Produits locaux : $count';
  }

  @override
  String sellerPendingInvoicesCount(Object count) {
    return 'Factures en attente : $count';
  }

  @override
  String get sellerNoLocalCatalog =>
      'Pas de catalogue local. Connectez-vous et synchronisez d\'abord.';

  @override
  String get sellerSelectProductAndUnit =>
      'Sélectionnez un article et une unité.';

  @override
  String get sellerScanBarcodeFirst =>
      'Scannez ou saisissez d\'abord le code-barres.';

  @override
  String sellerApprovedPrice(Object price) {
    return 'Prix de vente approuvé : $price DA';
  }

  @override
  String sellerTotalAmount(Object amount) {
    return 'Total du panier : $amount DA';
  }

  @override
  String get sellerCustomerCreditLabel => 'Client (requis pour vente à crédit)';

  @override
  String get sellerRegisterReturn => 'Enregistrer un retour de vente';

  @override
  String sellerAvailableInvoicesCount(Object count) {
    return 'Factures de vente disponibles localement : $count';
  }

  @override
  String get sellerOriginalInvoice => 'Facture originale';

  @override
  String get sellerSettlementNote =>
      'Engagement du magasin — réglé en espèces par le propriétaire une fois';

  @override
  String get sellerSettlementType => 'Règlement du retour';

  @override
  String get sellerDiscountThenCash =>
      'Déduire la dette puis rembourser le reste en espèces';

  @override
  String get sellerInvoiceLine => 'Ligne de facture';

  @override
  String sellerRemainingQty(Object name, Object remaining) {
    return '$name · Restant $remaining';
  }

  @override
  String get sellerGoodCondition => 'Bon état';

  @override
  String get sellerDefective => 'Défectueuse';

  @override
  String get sellerUnusable => 'Non vendable';

  @override
  String get businessSyncNotice =>
      'Les modifications sont enregistrées sur l\'appareil et seront envoyées lors de la synchronisation.';

  @override
  String get businessPriceDialogNote =>
      'Le nouveau prix s\'applique après la synchronisation. Les prix des unités personnalisées ne changent pas.';

  @override
  String get businessProductPriceNote =>
      'Le prix de vente de base s\'applique après la synchronisation. Les prix des unités personnalisées ne changent pas.';

  @override
  String get businessStock => 'Stock';

  @override
  String get businessOperationConflict => 'À vérifier avant l\'envoi.';

  @override
  String get businessOperationFailed =>
      'L\'envoi a échoué. Corrigez les données puis réessayez.';

  @override
  String get businessOperationPending => 'En attente d\'envoi.';

  @override
  String get businessOperationOther => 'Opération en attente';

  @override
  String get businessOperationProductCreate => 'Création de produit';

  @override
  String get businessOperationProductUpdate => 'Modification de produit';

  @override
  String get businessOperationProductPriceUpdate => 'Modification du prix';

  @override
  String get businessOperationProductUnitUpsert => 'Modification d\'unité';

  @override
  String get businessOperationSupplierCreate => 'Ajout d\'un fournisseur';

  @override
  String get businessOperationSupplierUpdate =>
      'Modification d\'un fournisseur';

  @override
  String get businessOperationPurchaseCreate => 'Nouvel achat';

  @override
  String get businessOperationPurchaseReceipt => 'Réception d\'achat';

  @override
  String get businessOperationPurchaseReturn => 'Retour d\'achat';

  @override
  String get businessOperationPurchaseAmendment => 'Modification d\'achat';

  @override
  String get businessOperationPurchaseCloseRemaining =>
      'Clôture du reste d\'achat';

  @override
  String get businessOperationSupplierPayment => 'Paiement fournisseur';

  @override
  String get businessOperationCustomerCreate => 'Ajout d\'un client';

  @override
  String get businessOperationCustomerUpdate => 'Modification d\'un client';

  @override
  String get businessOperationCustomerPayment => 'Paiement client';

  @override
  String get businessOperationCustomerReturnSettlement =>
      'Règlement d\'un retour';

  @override
  String get businessOperationExpenseCreate => 'Nouvelle dépense';

  @override
  String get businessOperationRevenueCreate => 'Nouveau revenu';

  @override
  String get businessOperationStockAdjustment => 'Ajustement de stock';

  @override
  String get businessOperationStockTransferCreate => 'Création de transfert';

  @override
  String get businessOperationStockTransferSend => 'Envoi de transfert';

  @override
  String get businessOperationStockTransferReceive => 'Réception de transfert';

  @override
  String get businessOperationStockTransferCancel => 'Annulation de transfert';

  @override
  String get businessOperationInventoryCountCreate => 'Démarrage d\'inventaire';

  @override
  String get businessOperationInventoryCountRecord => 'Saisie de comptage';

  @override
  String get businessOperationInventoryCountSubmit => 'Envoi d\'inventaire';

  @override
  String get businessOperationInventoryCountApprove =>
      'Approbation d\'inventaire';

  @override
  String get businessOperationInventoryCountCancel =>
      'Annulation d\'inventaire';

  @override
  String get businessStatusDraft => 'Brouillon';

  @override
  String get businessStatusInTransit => 'En transit';

  @override
  String get businessStatusPartiallyReceived => 'Partiellement reçu';

  @override
  String get businessStatusReceived => 'Reçu';

  @override
  String get businessStatusClosed => 'Clôturé';

  @override
  String get businessStatusCancelled => 'Annulé';

  @override
  String get businessStatusDeleted => 'Supprimé';

  @override
  String get businessStatusCounting => 'Comptage en cours';

  @override
  String get businessStatusSubmitted => 'Soumis';

  @override
  String get businessStatusApproved => 'Approuvé';

  @override
  String get businessStatusPaid => 'Payé';

  @override
  String get businessStatusPartial => 'Partiel';

  @override
  String get businessStatusCredit => 'Crédit';

  @override
  String get businessStatusUnpaid => 'Non payé';

  @override
  String get businessStatusRefunded => 'Remboursé';

  @override
  String get businessAlertLowStock => 'Stock bas';

  @override
  String get businessCountModeFull => 'Complet';

  @override
  String get businessCountModePartial => 'Partiel';

  @override
  String get businessEntryTypeSale => 'Vente';

  @override
  String get businessEntryTypeInvoice => 'Facture';

  @override
  String get businessEntryTypePayment => 'Paiement';

  @override
  String get businessEntryTypePurchase => 'Achat';

  @override
  String get businessEntryTypeReturn => 'Retour';

  @override
  String get currencySymbol => 'DA';

  @override
  String get salesRefundCredit => 'Crédit client';

  @override
  String get salesRefundOwnerSettlement => 'Règlement par le propriétaire';
}
