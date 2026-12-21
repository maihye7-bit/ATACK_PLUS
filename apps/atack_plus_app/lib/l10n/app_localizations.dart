import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ar.dart';
import 'app_localizations_fr.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('ar'),
    Locale('fr'),
  ];

  /// Application title shown by the operating system.
  ///
  /// In fr, this message translates to:
  /// **'ATACK PLUS'**
  String get appTitle;

  /// Closes a dialog.
  ///
  /// In fr, this message translates to:
  /// **'Fermer'**
  String get close;

  /// Label for the language option in the owner menu.
  ///
  /// In fr, this message translates to:
  /// **'Langue'**
  String get languageMenuLabel;

  /// Title of the language picker dialog.
  ///
  /// In fr, this message translates to:
  /// **'Langue de l\'interface'**
  String get languagePickerTitle;

  /// Language option that follows the device language.
  ///
  /// In fr, this message translates to:
  /// **'Suivre la langue de l\'appareil'**
  String get languageOptionSystem;

  /// Manual option for the French language.
  ///
  /// In fr, this message translates to:
  /// **'Français'**
  String get languageOptionFrench;

  /// Manual option for the Arabic language.
  ///
  /// In fr, this message translates to:
  /// **'العربية'**
  String get languageOptionArabic;

  /// Confirmation shown after the language changed.
  ///
  /// In fr, this message translates to:
  /// **'Langue de l\'interface modifiée.'**
  String get languageChangeConfirmed;

  /// Error shown when the language preference could not be saved.
  ///
  /// In fr, this message translates to:
  /// **'Impossible d\'enregistrer le choix de la langue. Réessayez.'**
  String get languageSaveError;

  /// Message shown when synchronization completes.
  ///
  /// In fr, this message translates to:
  /// **'Synchronisation terminée'**
  String get syncCompleted;

  /// Message shown when the sync session expired.
  ///
  /// In fr, this message translates to:
  /// **'Session expirée ou appareil. Connectez-vous à nouveau et demandez au propriétaire de relier'**
  String get syncSessionExpired;

  /// Message shown when sync failed server-side.
  ///
  /// In fr, this message translates to:
  /// **'La synchronisation a échoué côté serveur. Les opérations locales sont conservées pour réessayer.'**
  String get syncServerFailed;

  /// Message shown when there is no connection during sync.
  ///
  /// In fr, this message translates to:
  /// **'Aucune connexion. Les opérations locales en attente.'**
  String get syncNoConnection;

  /// Message shown when sync timed out.
  ///
  /// In fr, this message translates to:
  /// **'Délai dépassé. Les opérations locales en attente.'**
  String get syncTimeout;

  /// Message shown for an unexpected sync error.
  ///
  /// In fr, this message translates to:
  /// **'Erreur inattendue lors de la synchronisation. Vérifiez le journal de diagnostic.'**
  String get syncUnexpectedError;

  /// Title of the seller account page.
  ///
  /// In fr, this message translates to:
  /// **'Compte vendeur'**
  String get sellerAccountTitle;

  /// Logs the user out.
  ///
  /// In fr, this message translates to:
  /// **'Déconnexion'**
  String get logout;

  /// Error when device credentials cannot be read.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de lire les identifiants sécurisés de l\'appareil.'**
  String get deviceCredentialReadError;

  /// Message shown when the seller device is not approved.
  ///
  /// In fr, this message translates to:
  /// **'L\'appareil n\'est pas approuvé pour la synchronisation.'**
  String get sellerDeviceNotApproved;

  /// No description provided for @sellerDeviceApproved.
  ///
  /// In fr, this message translates to:
  /// **'Appareil approuvé pour la synchronisation.'**
  String get sellerDeviceApproved;

  /// No description provided for @sellerDeviceApprovalHint.
  ///
  /// In fr, this message translates to:
  /// **'Demandez au propriétaire d\'approuver cet appareil, puis actualisez l\'état.'**
  String get sellerDeviceApprovalHint;

  /// Greeting with the user name.
  ///
  /// In fr, this message translates to:
  /// **'Bonjour, {name}'**
  String greetingName(String name);

  /// Label while syncing.
  ///
  /// In fr, this message translates to:
  /// **'Synchronisation en cours...'**
  String get syncing;

  /// Button to sync now.
  ///
  /// In fr, this message translates to:
  /// **'Synchroniser maintenant'**
  String get syncNow;

  /// Title for sales and returns section.
  ///
  /// In fr, this message translates to:
  /// **'Ventes et retours'**
  String get salesReturnsTitle;

  /// Summary of sync results.
  ///
  /// In fr, this message translates to:
  /// **'Envoyées : {synced} · Conflits : {conflicts} · En attente : {pending} · Événements reçus : {pulled}'**
  String sellerSyncSummary(int synced, int conflicts, int pending, int pulled);

  /// Error when the Supabase URL is invalid.
  ///
  /// In fr, this message translates to:
  /// **'L\'URL Supabase n\'est pas valide.'**
  String get configErrorInvalidUrl;

  /// Error when the Supabase key is missing.
  ///
  /// In fr, this message translates to:
  /// **'La clé Supabase est manquante.'**
  String get configErrorMissingKey;

  /// Error when the auth service is missing.
  ///
  /// In fr, this message translates to:
  /// **'Le service d\'authentification n\'est pas configuré.'**
  String get configErrorMissingAuth;

  /// Error when the local database is missing.
  ///
  /// In fr, this message translates to:
  /// **'La base de données locale n\'est pas configurée.'**
  String get configErrorMissingDatabase;

  /// Title for the configuration error page.
  ///
  /// In fr, this message translates to:
  /// **'Configuration requise'**
  String get configRequiredTitle;

  /// Hint for the configuration error page.
  ///
  /// In fr, this message translates to:
  /// **'Définissez les variables d\'environnement SUPABASE_URL et SUPABASE_PUBLISHABLE_KEY puis redémarrez.'**
  String get configRequiredHint;

  /// Error shown when session check fails.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de vérifier la session.'**
  String get sessionCheckError;

  /// Retry button.
  ///
  /// In fr, this message translates to:
  /// **'Réessayer'**
  String get retry;

  /// No description provided for @loginTitleOwner.
  ///
  /// In fr, this message translates to:
  /// **'Connexion propriétaire'**
  String get loginTitleOwner;

  /// No description provided for @loginTitleSeller.
  ///
  /// In fr, this message translates to:
  /// **'Connexion vendeur'**
  String get loginTitleSeller;

  /// No description provided for @loginSegmentSeller.
  ///
  /// In fr, this message translates to:
  /// **'Vendeur'**
  String get loginSegmentSeller;

  /// No description provided for @loginSegmentOwner.
  ///
  /// In fr, this message translates to:
  /// **'Propriétaire'**
  String get loginSegmentOwner;

  /// No description provided for @loginEmailLabel.
  ///
  /// In fr, this message translates to:
  /// **'E-mail'**
  String get loginEmailLabel;

  /// No description provided for @loginEmailHint.
  ///
  /// In fr, this message translates to:
  /// **'name@example.com'**
  String get loginEmailHint;

  /// No description provided for @loginEmailInvalid.
  ///
  /// In fr, this message translates to:
  /// **'Saisissez une adresse e-mail valide'**
  String get loginEmailInvalid;

  /// No description provided for @loginPhoneLabel.
  ///
  /// In fr, this message translates to:
  /// **'Téléphone'**
  String get loginPhoneLabel;

  /// No description provided for @loginPhoneHint.
  ///
  /// In fr, this message translates to:
  /// **'Ex. : 0550123456'**
  String get loginPhoneHint;

  /// No description provided for @loginPhoneInvalid.
  ///
  /// In fr, this message translates to:
  /// **'Vérifiez le format du numéro de téléphone'**
  String get loginPhoneInvalid;

  /// No description provided for @loginPasswordLabel.
  ///
  /// In fr, this message translates to:
  /// **'Mot de passe'**
  String get loginPasswordLabel;

  /// No description provided for @loginPasswordHint.
  ///
  /// In fr, this message translates to:
  /// **'Saisissez le mot de passe'**
  String get loginPasswordHint;

  /// No description provided for @loginPasswordRequired.
  ///
  /// In fr, this message translates to:
  /// **'Saisissez le mot de passe'**
  String get loginPasswordRequired;

  /// No description provided for @loginPasswordShow.
  ///
  /// In fr, this message translates to:
  /// **'Afficher le mot de passe'**
  String get loginPasswordShow;

  /// No description provided for @loginPasswordHide.
  ///
  /// In fr, this message translates to:
  /// **'Masquer le mot de passe'**
  String get loginPasswordHide;

  /// No description provided for @loginSubmit.
  ///
  /// In fr, this message translates to:
  /// **'Se connecter'**
  String get loginSubmit;

  /// No description provided for @loginFooter.
  ///
  /// In fr, this message translates to:
  /// **'L\'accès est réservé au propriétaire créé par administration et aux comptes vendeurs créés par le propriétaire.'**
  String get loginFooter;

  /// No description provided for @loginConnectionError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de contacter le service des comptes. Vérifiez la connexion puis réessayez.'**
  String get loginConnectionError;

  /// No description provided for @brandSubtitle.
  ///
  /// In fr, this message translates to:
  /// **'Gestion du commerce de gros et des produits ménagers'**
  String get brandSubtitle;

  /// No description provided for @brandPanelText.
  ///
  /// In fr, this message translates to:
  /// **'Une plateforme unique pour gérer la vente en gros, le stock et les ventes.'**
  String get brandPanelText;

  /// No description provided for @syncCompletedNoPendingNoConflict.
  ///
  /// In fr, this message translates to:
  /// **'Terminée sans opérations en attente ni conflits.'**
  String get syncCompletedNoPendingNoConflict;

  /// No description provided for @syncError1Conflict.
  ///
  /// In fr, this message translates to:
  /// **'Terminée avec 1 opération refusée à corriger.'**
  String get syncError1Conflict;

  /// No description provided for @syncError2Conflicts.
  ///
  /// In fr, this message translates to:
  /// **'Terminée avec 2 conflits à examiner.'**
  String get syncError2Conflicts;

  /// No description provided for @syncPending3.
  ///
  /// In fr, this message translates to:
  /// **'Terminée, il reste 3 opérations en attente.'**
  String get syncPending3;

  /// No description provided for @syncDiagnostics.
  ///
  /// In fr, this message translates to:
  /// **'Diagnostic des phases de synchronisation'**
  String get syncDiagnostics;

  /// No description provided for @syncSyncedOperations.
  ///
  /// In fr, this message translates to:
  /// **'Opérations envoyées:'**
  String get syncSyncedOperations;

  /// No description provided for @syncConflicts.
  ///
  /// In fr, this message translates to:
  /// **'Conflits'**
  String get syncConflicts;

  /// No description provided for @syncPending.
  ///
  /// In fr, this message translates to:
  /// **'Bientôt'**
  String get syncPending;

  /// No description provided for @completed.
  ///
  /// In fr, this message translates to:
  /// **'Terminées'**
  String get completed;

  /// No description provided for @completed_with_attention.
  ///
  /// In fr, this message translates to:
  /// **'Terminées avec éléments à suivre'**
  String get completed_with_attention;

  /// No description provided for @failed.
  ///
  /// In fr, this message translates to:
  /// **'Échouées'**
  String get failed;

  /// No description provided for @skipped.
  ///
  /// In fr, this message translates to:
  /// **'Ignorées'**
  String get skipped;

  /// No description provided for @pending.
  ///
  /// In fr, this message translates to:
  /// **'En attente'**
  String get pending;

  /// No description provided for @syncedOperations.
  ///
  /// In fr, this message translates to:
  /// **'Opérations envoyées:'**
  String get syncedOperations;

  /// No description provided for @conflictedOperations.
  ///
  /// In fr, this message translates to:
  /// **'Conflits'**
  String get conflictedOperations;

  /// No description provided for @pendingOperations.
  ///
  /// In fr, this message translates to:
  /// **'En attente'**
  String get pendingOperations;

  /// No description provided for @pulledEvents.
  ///
  /// In fr, this message translates to:
  /// **'Événements reçus:'**
  String get pulledEvents;

  /// No description provided for @settingsNotAvailable.
  ///
  /// In fr, this message translates to:
  /// **'Aucune configuration générale disponible pour linstant'**
  String get settingsNotAvailable;

  /// No description provided for @backupNotAvailable.
  ///
  /// In fr, this message translates to:
  /// **'Sauvegarde non disponible pour le moment.'**
  String get backupNotAvailable;

  /// No description provided for @noSettings.
  ///
  /// In fr, this message translates to:
  /// **'Aucune configuration générale disponible.'**
  String get noSettings;

  /// No description provided for @deviceNotApproved.
  ///
  /// In fr, this message translates to:
  /// **'Appareil non approuvé pour la synchronisation'**
  String get deviceNotApproved;

  /// No description provided for @deviceApproved.
  ///
  /// In fr, this message translates to:
  /// **'Appareil approuvé pour la synchronisation'**
  String get deviceApproved;

  /// Greeting with the user name.
  ///
  /// In fr, this message translates to:
  /// **'Bonjour, {name}'**
  String helloName(String name);

  /// No description provided for @ownerDashboard.
  ///
  /// In fr, this message translates to:
  /// **'Tableau de bord'**
  String get ownerDashboard;

  /// No description provided for @ownerDashboardName.
  ///
  /// In fr, this message translates to:
  /// **'Tableau de bord du propriétaire · {name}'**
  String ownerDashboardName(String name);

  /// No description provided for @menuSales.
  ///
  /// In fr, this message translates to:
  /// **'Ventes'**
  String get menuSales;

  /// No description provided for @menuProducts.
  ///
  /// In fr, this message translates to:
  /// **'Produits'**
  String get menuProducts;

  /// No description provided for @menuInventory.
  ///
  /// In fr, this message translates to:
  /// **'Stock'**
  String get menuInventory;

  /// No description provided for @menuCustomers.
  ///
  /// In fr, this message translates to:
  /// **'Clients'**
  String get menuCustomers;

  /// No description provided for @menuPurchases.
  ///
  /// In fr, this message translates to:
  /// **'Achats'**
  String get menuPurchases;

  /// No description provided for @menuFinance.
  ///
  /// In fr, this message translates to:
  /// **'Finance'**
  String get menuFinance;

  /// No description provided for @menuReports.
  ///
  /// In fr, this message translates to:
  /// **'Rapports'**
  String get menuReports;

  /// No description provided for @menuSellers.
  ///
  /// In fr, this message translates to:
  /// **'Gestion des vendeurs'**
  String get menuSellers;

  /// No description provided for @sectionLabel.
  ///
  /// In fr, this message translates to:
  /// **'Sections'**
  String get sectionLabel;

  /// No description provided for @reportsTitle.
  ///
  /// In fr, this message translates to:
  /// **'Rapports comptables'**
  String get reportsTitle;

  /// No description provided for @appVersion.
  ///
  /// In fr, this message translates to:
  /// **'Version 1.0.0 (1)'**
  String get appVersion;

  /// No description provided for @appDescription.
  ///
  /// In fr, this message translates to:
  /// **'Gestion des ventes, du stock et de la comptabilité.'**
  String get appDescription;

  /// No description provided for @ownerSectionSales.
  ///
  /// In fr, this message translates to:
  /// **'Ventes et factures'**
  String get ownerSectionSales;

  /// No description provided for @ownerSectionProducts.
  ///
  /// In fr, this message translates to:
  /// **'Produits'**
  String get ownerSectionProducts;

  /// No description provided for @ownerSectionInventory.
  ///
  /// In fr, this message translates to:
  /// **'Stock et entrepôts'**
  String get ownerSectionInventory;

  /// No description provided for @ownerSectionCustomers.
  ///
  /// In fr, this message translates to:
  /// **'Clients et dettes'**
  String get ownerSectionCustomers;

  /// No description provided for @ownerSectionPurchases.
  ///
  /// In fr, this message translates to:
  /// **'Achats et fournisseurs'**
  String get ownerSectionPurchases;

  /// No description provided for @ownerSectionFinance.
  ///
  /// In fr, this message translates to:
  /// **'Dépenses et revenus'**
  String get ownerSectionFinance;

  /// No description provided for @ownerSectionReports.
  ///
  /// In fr, this message translates to:
  /// **'Rapports comptables'**
  String get ownerSectionReports;

  /// No description provided for @ownerSectionSellers.
  ///
  /// In fr, this message translates to:
  /// **'Gestion des vendeurs et appareils'**
  String get ownerSectionSellers;

  /// No description provided for @menuLanguage.
  ///
  /// In fr, this message translates to:
  /// **'Langue'**
  String get menuLanguage;

  /// No description provided for @menuAppInfo.
  ///
  /// In fr, this message translates to:
  /// **'Infos de l\'application'**
  String get menuAppInfo;

  /// No description provided for @menuBackup.
  ///
  /// In fr, this message translates to:
  /// **'Sauvegarde'**
  String get menuBackup;

  /// No description provided for @menuSettings.
  ///
  /// In fr, this message translates to:
  /// **'Paramètres'**
  String get menuSettings;

  /// No description provided for @syncStatusCompleted.
  ///
  /// In fr, this message translates to:
  /// **'Terminées'**
  String get syncStatusCompleted;

  /// No description provided for @syncStatusFailed.
  ///
  /// In fr, this message translates to:
  /// **'Échouées'**
  String get syncStatusFailed;

  /// No description provided for @syncStatusSkipped.
  ///
  /// In fr, this message translates to:
  /// **'Ignorées'**
  String get syncStatusSkipped;

  /// No description provided for @syncStatusPending.
  ///
  /// In fr, this message translates to:
  /// **'En attente'**
  String get syncStatusPending;

  /// No description provided for @syncStatusCompletedAttention.
  ///
  /// In fr, this message translates to:
  /// **'Terminées avec éléments à suivre'**
  String get syncStatusCompletedAttention;

  /// Sync error: operations refused.
  ///
  /// In fr, this message translates to:
  /// **'Terminé avec {count} opérations refusées à corriger.'**
  String syncErrorOperationsRefused(int count);

  /// Sync error: conflicts.
  ///
  /// In fr, this message translates to:
  /// **'Terminé avec {count} conflits à examiner.'**
  String syncErrorConflicts(int count);

  /// Sync pending operations.
  ///
  /// In fr, this message translates to:
  /// **'Cycle terminé, {count} opérations en attente.'**
  String syncPendingOperations(int count);

  /// No description provided for @syncInProgress.
  ///
  /// In fr, this message translates to:
  /// **'Synchronisation en cours'**
  String get syncInProgress;

  /// No description provided for @ownerDashboardTitle.
  ///
  /// In fr, this message translates to:
  /// **'Tableau de bord du propriétaire'**
  String get ownerDashboardTitle;

  /// No description provided for @actionSync.
  ///
  /// In fr, this message translates to:
  /// **'Synchroniser maintenant'**
  String get actionSync;

  /// No description provided for @actionLogout.
  ///
  /// In fr, this message translates to:
  /// **'Déconnexion'**
  String get actionLogout;

  /// No description provided for @actionClose.
  ///
  /// In fr, this message translates to:
  /// **'Fermer'**
  String get actionClose;

  /// No description provided for @actionRetry.
  ///
  /// In fr, this message translates to:
  /// **'Réessayer'**
  String get actionRetry;

  /// No description provided for @actionConfirm.
  ///
  /// In fr, this message translates to:
  /// **'Confirmer'**
  String get actionConfirm;

  /// No description provided for @actionCancel.
  ///
  /// In fr, this message translates to:
  /// **'Annuler'**
  String get actionCancel;

  /// No description provided for @dialogTitleConfirmSettlement.
  ///
  /// In fr, this message translates to:
  /// **'Confirmation du règlement du retour'**
  String get dialogTitleConfirmSettlement;

  /// Settlement dialog content.
  ///
  /// In fr, this message translates to:
  /// **'Un montant de {amount} sera payé en espèces pour le retour {number}. Cet engagement ne peut être payé qu\'une fois.'**
  String dialogContentSettlement(String amount, String number);

  /// No description provided for @dialogTitleSyncError.
  ///
  /// In fr, this message translates to:
  /// **'Échec de la synchronisation'**
  String get dialogTitleSyncError;

  /// No description provided for @dialogContentSyncError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de communiquer avec le serveur. Les opérations locales sont conservées pour réessayer'**
  String get dialogContentSyncError;

  /// No description provided for @menuDevicesSync.
  ///
  /// In fr, this message translates to:
  /// **'Gestion des appareils et synchronisation'**
  String get menuDevicesSync;

  /// No description provided for @menuSellersPermissions.
  ///
  /// In fr, this message translates to:
  /// **'Gestion des vendeurs et permissions'**
  String get menuSellersPermissions;

  /// No description provided for @workingNow.
  ///
  /// In fr, this message translates to:
  /// **'En fonctionnement'**
  String get workingNow;

  /// No description provided for @deferredNotAvailable.
  ///
  /// In fr, this message translates to:
  /// **'Différé — pas encore disponible'**
  String get deferredNotAvailable;

  /// No description provided for @sellerManagementTitle.
  ///
  /// In fr, this message translates to:
  /// **'Gestion des vendeurs'**
  String get sellerManagementTitle;

  /// No description provided for @sellerManagementSubtitle.
  ///
  /// In fr, this message translates to:
  /// **'Création de comptes vendeurs et liaison d\'appareils. Ne envoyez pas les mots de passe temporaires par SMS.'**
  String get sellerManagementSubtitle;

  /// No description provided for @sellerNameLabel.
  ///
  /// In fr, this message translates to:
  /// **'Nom du vendeur'**
  String get sellerNameLabel;

  /// No description provided for @sellerPhoneLabel.
  ///
  /// In fr, this message translates to:
  /// **'Téléphone du vendeur'**
  String get sellerPhoneLabel;

  /// No description provided for @sellerPhoneFormatHint.
  ///
  /// In fr, this message translates to:
  /// **'0550123456 ou +213...'**
  String get sellerPhoneFormatHint;

  /// No description provided for @sellerNameLength.
  ///
  /// In fr, this message translates to:
  /// **'Entrez un nom de 2 à 160 caractères.'**
  String get sellerNameLength;

  /// No description provided for @sellerSavePassword.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrez-la et remettez-la au vendeur en toute sécurité. Ne l\'envoyez pas par SMS.'**
  String get sellerSavePassword;

  /// No description provided for @sellerPasswordRecovery.
  ///
  /// In fr, this message translates to:
  /// **'Récupération du mot de passe'**
  String get sellerPasswordRecovery;

  /// No description provided for @sellerCreateAccount.
  ///
  /// In fr, this message translates to:
  /// **'Créer un compte'**
  String get sellerCreateAccount;

  /// No description provided for @sellerCreateAccountBtn.
  ///
  /// In fr, this message translates to:
  /// **'Créer un compte vendeur'**
  String get sellerCreateAccountBtn;

  /// No description provided for @sellerRetryRequest.
  ///
  /// In fr, this message translates to:
  /// **'Réessayer la récupération de la demande'**
  String get sellerRetryRequest;

  /// No description provided for @sellerCancel.
  ///
  /// In fr, this message translates to:
  /// **'Annuler'**
  String get sellerCancel;

  /// No description provided for @sellerUnknownError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de créer le compte depuis le serveur. Vérifiez la connexion et réessayez.'**
  String get sellerUnknownError;

  /// No description provided for @sellerPersistError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de créer le compte. Conservez les données et réessayez.'**
  String get sellerPersistError;

  /// No description provided for @sellerLoadRequestError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de récupérer la demande de création précédente. Aucune nouvelle demande ne sera démarrée avant lecture sécurisée.'**
  String get sellerLoadRequestError;

  /// No description provided for @sellerPhoneVerifyError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de vérifier l\'identité du téléphone; le compte existant n\'a pas été modifié.'**
  String get sellerPhoneVerifyError;

  /// No description provided for @sellerLoadReturnsError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de charger les engagements de retour. Vérifiez la connexion et les autorisations.'**
  String get sellerLoadReturnsError;

  /// No description provided for @sellerLoadSellersError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de charger la liste des vendeurs. Vérifiez la connexion et les autorisations.'**
  String get sellerLoadSellersError;

  /// No description provided for @sellerDeleteRecordError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de supprimer l\'enregistrement sécurisé; il restera récupérable pour le même propriétaire.'**
  String get sellerDeleteRecordError;

  /// No description provided for @sellerSaveLoadError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible d\'enregistrer ou de récupérer la demande de création du vendeur de manière sécurisée. Aucune nouvelle demande ne sera démarrée sans sauvegarde.'**
  String get sellerSaveLoadError;

  /// No description provided for @sellerSyncError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de relier l\'appareil. Vérifiez l\'autorisation sync.manage et la connexion.'**
  String get sellerSyncError;

  /// No description provided for @sellerRefundError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de payer le retour: {message}'**
  String sellerRefundError(Object message);

  /// No description provided for @sellerConfirmSettlement.
  ///
  /// In fr, this message translates to:
  /// **'Confirmation du paiement'**
  String get sellerConfirmSettlement;

  /// No description provided for @sellerRefundNoPending.
  ///
  /// In fr, this message translates to:
  /// **'Aucun engagement de retour en attente.'**
  String get sellerRefundNoPending;

  /// No description provided for @sellerRefundNoSellers.
  ///
  /// In fr, this message translates to:
  /// **'Aucun compte vendeur pour le moment.'**
  String get sellerRefundNoSellers;

  /// No description provided for @sellerRefundCannotReimburse.
  ///
  /// In fr, this message translates to:
  /// **'Cet engagement ne peut pas être remboursé à nouveau.'**
  String get sellerRefundCannotReimburse;

  /// No description provided for @sellerServerDidNotConfirm.
  ///
  /// In fr, this message translates to:
  /// **'Le serveur n\'a pas confirmé le paiement; vérifiez l\'état avant de réessayer.'**
  String get sellerServerDidNotConfirm;

  /// No description provided for @sellerSyncPending.
  ///
  /// In fr, this message translates to:
  /// **'Demande en cours non terminée. Une nouvelle tentative du même demande sera faite pour récupérer le résultat; les données ne peuvent pas être modifiées pour le moment.'**
  String get sellerSyncPending;

  /// No description provided for @sellerCreationInProgress.
  ///
  /// In fr, this message translates to:
  /// **'Création en cours...'**
  String get sellerCreationInProgress;

  /// No description provided for @sellerRefundInProgress.
  ///
  /// In fr, this message translates to:
  /// **'Paiement en cours...'**
  String get sellerRefundInProgress;

  /// No description provided for @sellerOwner.
  ///
  /// In fr, this message translates to:
  /// **'Propriétaire'**
  String get sellerOwner;

  /// No description provided for @sellerActive.
  ///
  /// In fr, this message translates to:
  /// **'Actif'**
  String get sellerActive;

  /// No description provided for @sellerInactive.
  ///
  /// In fr, this message translates to:
  /// **'Désactivé'**
  String get sellerInactive;

  /// No description provided for @sellerThisDeviceOwner.
  ///
  /// In fr, this message translates to:
  /// **'Cet appareil est enregistré sur le compte du propriétaire.'**
  String get sellerThisDeviceOwner;

  /// No description provided for @sellerOnlyOwner.
  ///
  /// In fr, this message translates to:
  /// **'Cette opération n\'est disponible que pour le propriétaire du magasin.'**
  String get sellerOnlyOwner;

  /// No description provided for @sellerAccountHello.
  ///
  /// In fr, this message translates to:
  /// **'Bonjour {name}'**
  String sellerAccountHello(Object name);

  /// No description provided for @sellerDeviceOwner.
  ///
  /// In fr, this message translates to:
  /// **'Appareil du propriétaire'**
  String get sellerDeviceOwner;

  /// No description provided for @sellerLinkDevice.
  ///
  /// In fr, this message translates to:
  /// **'Lier cet appareil au vendeur'**
  String get sellerLinkDevice;

  /// No description provided for @sellerSellerAccounts.
  ///
  /// In fr, this message translates to:
  /// **'Comptes vendeurs'**
  String get sellerSellerAccounts;

  /// No description provided for @sellerSavedPassword.
  ///
  /// In fr, this message translates to:
  /// **'Mot de passe enregistré en sécurité'**
  String get sellerSavedPassword;

  /// No description provided for @sellerTemporaryPassword.
  ///
  /// In fr, this message translates to:
  /// **'Mot de passe temporaire :'**
  String get sellerTemporaryPassword;

  /// No description provided for @sellerNoPendingReturns.
  ///
  /// In fr, this message translates to:
  /// **'Aucuns engagements de retour en attente.'**
  String get sellerNoPendingReturns;

  /// No description provided for @sellerNoSellers.
  ///
  /// In fr, this message translates to:
  /// **'Aucun compte vendeur pour le moment.'**
  String get sellerNoSellers;

  /// No description provided for @sellerReturnAmount.
  ///
  /// In fr, this message translates to:
  /// **'Montant:'**
  String get sellerReturnAmount;

  /// No description provided for @sellerReturnNumber.
  ///
  /// In fr, this message translates to:
  /// **'\${returnNumber}'**
  String sellerReturnNumber(Object returnNumber);

  /// No description provided for @sellerUnknownReturn.
  ///
  /// In fr, this message translates to:
  /// **'Retour inconnu'**
  String get sellerUnknownReturn;

  /// No description provided for @sellerRefundCash.
  ///
  /// In fr, this message translates to:
  /// **'Paiement en espèces'**
  String get sellerRefundCash;

  /// No description provided for @sellerConfirmRefund.
  ///
  /// In fr, this message translates to:
  /// **'Confirmation du paiement'**
  String get sellerConfirmRefund;

  /// No description provided for @sellerCannotRefundTwice.
  ///
  /// In fr, this message translates to:
  /// **'Cet engagement ne peut pas être remboursé deux fois'**
  String get sellerCannotRefundTwice;

  /// No description provided for @sellerRefundAmountText.
  ///
  /// In fr, this message translates to:
  /// **'Le montant \$amount sera versé en espèces pour le retour \$returnNumber.'**
  String get sellerRefundAmountText;

  /// No description provided for @salesManagementTitle.
  ///
  /// In fr, this message translates to:
  /// **'Gestion des ventes et factures'**
  String get salesManagementTitle;

  /// No description provided for @salesManagementSubtitle.
  ///
  /// In fr, this message translates to:
  /// **'Vue d\'ensemble des ventes enregistrées sur cet appareil.'**
  String get salesManagementSubtitle;

  /// No description provided for @salesRetry.
  ///
  /// In fr, this message translates to:
  /// **'Réessayer'**
  String get salesRetry;

  /// No description provided for @salesClose.
  ///
  /// In fr, this message translates to:
  /// **'Fermer'**
  String get salesClose;

  /// No description provided for @salesItems.
  ///
  /// In fr, this message translates to:
  /// **'Articles'**
  String get salesItems;

  /// No description provided for @salesTotal.
  ///
  /// In fr, this message translates to:
  /// **'Total'**
  String get salesTotal;

  /// No description provided for @salesSeller.
  ///
  /// In fr, this message translates to:
  /// **'Vendeur'**
  String get salesSeller;

  /// No description provided for @salesStatus.
  ///
  /// In fr, this message translates to:
  /// **'Statut'**
  String get salesStatus;

  /// No description provided for @salesCustomer.
  ///
  /// In fr, this message translates to:
  /// **'Client'**
  String get salesCustomer;

  /// No description provided for @salesInvoice.
  ///
  /// In fr, this message translates to:
  /// **'Facture'**
  String get salesInvoice;

  /// No description provided for @salesQuantity.
  ///
  /// In fr, this message translates to:
  /// **'Quantité'**
  String get salesQuantity;

  /// No description provided for @salesUnitPrice.
  ///
  /// In fr, this message translates to:
  /// **'Prix unitaire'**
  String get salesUnitPrice;

  /// No description provided for @salesRemaining.
  ///
  /// In fr, this message translates to:
  /// **'Restant'**
  String get salesRemaining;

  /// No description provided for @salesPaid.
  ///
  /// In fr, this message translates to:
  /// **'Payé'**
  String get salesPaid;

  /// No description provided for @salesOwner.
  ///
  /// In fr, this message translates to:
  /// **'Propriétaire'**
  String get salesOwner;

  /// No description provided for @salesUnknownSeller.
  ///
  /// In fr, this message translates to:
  /// **'Vendeur inconnu'**
  String get salesUnknownSeller;

  /// No description provided for @salesUnknownProduct.
  ///
  /// In fr, this message translates to:
  /// **'Produit inconnu'**
  String get salesUnknownProduct;

  /// No description provided for @salesSearchPlaceholder.
  ///
  /// In fr, this message translates to:
  /// **'Facture, client ou vendeur'**
  String get salesSearchPlaceholder;

  /// No description provided for @salesFilterBySeller.
  ///
  /// In fr, this message translates to:
  /// **'Filtrer par vendeur'**
  String get salesFilterBySeller;

  /// No description provided for @salesAllSellers.
  ///
  /// In fr, this message translates to:
  /// **'Tous les vendeurs'**
  String get salesAllSellers;

  /// No description provided for @salesUpdateLocalData.
  ///
  /// In fr, this message translates to:
  /// **'Mettre à jour les données locales'**
  String get salesUpdateLocalData;

  /// No description provided for @salesLoadSellersError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de charger les noms des vendeurs; leurs identifiants seront affichés jusqu\'à la connexion.'**
  String get salesLoadSellersError;

  /// No description provided for @salesReadSalesError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de lire les ventes locales.'**
  String get salesReadSalesError;

  /// No description provided for @salesNoMatchingInvoices.
  ///
  /// In fr, this message translates to:
  /// **'Aucune facture correspondante dans les données locales.'**
  String get salesNoMatchingInvoices;

  /// No description provided for @salesNoItems.
  ///
  /// In fr, this message translates to:
  /// **'Aucun détail d\'article local.'**
  String get salesNoItems;

  /// No description provided for @salesNoReturns.
  ///
  /// In fr, this message translates to:
  /// **'Aucun retour enregistré localement pour cette facture.'**
  String get salesNoReturns;

  /// No description provided for @salesRelatedReturns.
  ///
  /// In fr, this message translates to:
  /// **'Retours associés'**
  String get salesRelatedReturns;

  /// No description provided for @salesSummaryByUser.
  ///
  /// In fr, this message translates to:
  /// **'Résumé des ventes par utilisateur'**
  String get salesSummaryByUser;

  /// No description provided for @salesInvoicesCount.
  ///
  /// In fr, this message translates to:
  /// **'Nombre de factures affichées'**
  String get salesInvoicesCount;

  /// No description provided for @salesTotalValue.
  ///
  /// In fr, this message translates to:
  /// **'Valeur totale des factures affichées'**
  String get salesTotalValue;

  /// No description provided for @salesInvoices.
  ///
  /// In fr, this message translates to:
  /// **'Factures de vente'**
  String get salesInvoices;

  /// No description provided for @salesBeforeDiscount.
  ///
  /// In fr, this message translates to:
  /// **'Avant déduction des retours'**
  String get salesBeforeDiscount;

  /// No description provided for @salesCount.
  ///
  /// In fr, this message translates to:
  /// **'Nombre de factures'**
  String get salesCount;

  /// No description provided for @salesTotalLabel.
  ///
  /// In fr, this message translates to:
  /// **'Total'**
  String get salesTotalLabel;

  /// No description provided for @salesRemainingLabel.
  ///
  /// In fr, this message translates to:
  /// **'Restant'**
  String get salesRemainingLabel;

  /// No description provided for @salesPaidLabel.
  ///
  /// In fr, this message translates to:
  /// **'Payé'**
  String get salesPaidLabel;

  /// No description provided for @sellerBusinessTitle.
  ///
  /// In fr, this message translates to:
  /// **'Ventes et retours'**
  String get sellerBusinessTitle;

  /// No description provided for @sellerNewSale.
  ///
  /// In fr, this message translates to:
  /// **'Nouvelle vente'**
  String get sellerNewSale;

  /// No description provided for @sellerNewInvoice.
  ///
  /// In fr, this message translates to:
  /// **'Nouvelle facture de vente'**
  String get sellerNewInvoice;

  /// No description provided for @sellerOfflineInvoice.
  ///
  /// In fr, this message translates to:
  /// **'Créer une facture de vente hors ligne'**
  String get sellerOfflineInvoice;

  /// No description provided for @sellerSearchProduct.
  ///
  /// In fr, this message translates to:
  /// **'Produit ou code-barres'**
  String get sellerSearchProduct;

  /// No description provided for @sellerAddByBarcode.
  ///
  /// In fr, this message translates to:
  /// **'Ajouter par code-barres'**
  String get sellerAddByBarcode;

  /// No description provided for @sellerAddItem.
  ///
  /// In fr, this message translates to:
  /// **'Ajouter l\'article'**
  String get sellerAddItem;

  /// No description provided for @sellerScanBarcode.
  ///
  /// In fr, this message translates to:
  /// **'Scannez ou saisissez d\'abord le code-barres du produit.'**
  String get sellerScanBarcode;

  /// No description provided for @sellerBarcodeNotFound.
  ///
  /// In fr, this message translates to:
  /// **'Le code-barres n\'est pas présent dans les données locales du magasin.'**
  String get sellerBarcodeNotFound;

  /// No description provided for @sellerBarcodeDuplicate.
  ///
  /// In fr, this message translates to:
  /// **'Le code-barres est dupliqué dans les données locales; mettez à jour la liste des produits.'**
  String get sellerBarcodeDuplicate;

  /// No description provided for @sellerNoCatalog.
  ///
  /// In fr, this message translates to:
  /// **'Aucun catalogue local. Connectez-vous à Internet et synchronisez d\'abord.'**
  String get sellerNoCatalog;

  /// No description provided for @sellerNoStock.
  ///
  /// In fr, this message translates to:
  /// **'Aucun stock local pour cet article dans l\'entrepôt sélectionné. Synchronisez d\'abord.'**
  String get sellerNoStock;

  /// No description provided for @sellerNoWarehouse.
  ///
  /// In fr, this message translates to:
  /// **'Aucun entrepôt actif disponible localement. Synchronisez d\'abord.'**
  String get sellerNoWarehouse;

  /// No description provided for @sellerCatalogUnavailable.
  ///
  /// In fr, this message translates to:
  /// **'L\'article n\'est pas disponible dans le catalogue local. Synchronisez d\'abord.'**
  String get sellerCatalogUnavailable;

  /// No description provided for @sellerUnitUnavailable.
  ///
  /// In fr, this message translates to:
  /// **'L\'unité ou le prix de base n\'est pas disponible localement.'**
  String get sellerUnitUnavailable;

  /// No description provided for @sellerUnitNotConfigured.
  ///
  /// In fr, this message translates to:
  /// **'L\'unité de vente n\'est pas configurée localement pour cet article.'**
  String get sellerUnitNotConfigured;

  /// No description provided for @sellerItemUnavailable.
  ///
  /// In fr, this message translates to:
  /// **'Les données du produit ne sont pas disponibles localement.'**
  String get sellerItemUnavailable;

  /// No description provided for @sellerStockInsufficient.
  ///
  /// In fr, this message translates to:
  /// **'Le stock local disponible est insuffisant pour cet article. Synchronisez avant d\'enregistrer la vente.'**
  String get sellerStockInsufficient;

  /// No description provided for @sellerCash.
  ///
  /// In fr, this message translates to:
  /// **'Vente au comptant'**
  String get sellerCash;

  /// No description provided for @sellerCredit.
  ///
  /// In fr, this message translates to:
  /// **'Vente à crédit'**
  String get sellerCredit;

  /// No description provided for @sellerSelectCustomer.
  ///
  /// In fr, this message translates to:
  /// **'Sélectionnez un client pour la vente à crédit.'**
  String get sellerSelectCustomer;

  /// No description provided for @sellerTotal.
  ///
  /// In fr, this message translates to:
  /// **'Total'**
  String get sellerTotal;

  /// No description provided for @sellerPaidAmount.
  ///
  /// In fr, this message translates to:
  /// **'Montant reçu'**
  String get sellerPaidAmount;

  /// No description provided for @sellerPaidRange.
  ///
  /// In fr, this message translates to:
  /// **'Le montant payé doit être compris entre zéro et le total.'**
  String get sellerPaidRange;

  /// No description provided for @sellerQuantity.
  ///
  /// In fr, this message translates to:
  /// **'Quantité'**
  String get sellerQuantity;

  /// No description provided for @sellerQuantityPositive.
  ///
  /// In fr, this message translates to:
  /// **'La quantité doit être supérieure à zéro.'**
  String get sellerQuantityPositive;

  /// No description provided for @sellerQuantityDecimal.
  ///
  /// In fr, this message translates to:
  /// **'Saisissez une quantité décimale valide (4 décimales max).'**
  String get sellerQuantityDecimal;

  /// No description provided for @sellerAmountDecimal.
  ///
  /// In fr, this message translates to:
  /// **'Saisissez un montant décimal valide jusqu\'à quatre décimales.'**
  String get sellerAmountDecimal;

  /// No description provided for @sellerAmountRange.
  ///
  /// In fr, this message translates to:
  /// **'Valeur du montant hors de la plage autorisée.'**
  String get sellerAmountRange;

  /// No description provided for @sellerQuantityRange.
  ///
  /// In fr, this message translates to:
  /// **'Valeur de la quantité hors de la plage autorisée.'**
  String get sellerQuantityRange;

  /// No description provided for @sellerAtLeastOneItem.
  ///
  /// In fr, this message translates to:
  /// **'Ajoutez au moins un article.'**
  String get sellerAtLeastOneItem;

  /// No description provided for @sellerCartEmptyHint.
  ///
  /// In fr, this message translates to:
  /// **'Le produit sélectionné n\'est pas ajouté automatiquement. Utilisez + pour l\'ajouter au panier.'**
  String get sellerCartEmptyHint;

  /// No description provided for @sellerCartTotalLabel.
  ///
  /// In fr, this message translates to:
  /// **'Total du panier'**
  String get sellerCartTotalLabel;

  /// No description provided for @sellerSaveLocal.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrer localement'**
  String get sellerSaveLocal;

  /// No description provided for @sellerSaveInvoiceSuccess.
  ///
  /// In fr, this message translates to:
  /// **'La facture a été enregistrée localement et sera envoyée lors de la synchronisation.'**
  String get sellerSaveInvoiceSuccess;

  /// No description provided for @sellerSaveInvoiceError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible d\'enregistrer la facture localement. Vérifiez les données et réessayez.'**
  String get sellerSaveInvoiceError;

  /// No description provided for @sellerUpdateLocalData.
  ///
  /// In fr, this message translates to:
  /// **'Mettre à jour les données locales'**
  String get sellerUpdateLocalData;

  /// No description provided for @sellerReadCatalogError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de lire le catalogue local.'**
  String get sellerReadCatalogError;

  /// No description provided for @sellerReadInvoicesError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de lire l\'historique local des factures.'**
  String get sellerReadInvoicesError;

  /// No description provided for @sellerMatchInvoiceLineError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de faire correspondre la ligne de facture.'**
  String get sellerMatchInvoiceLineError;

  /// No description provided for @sellerReturnSelect.
  ///
  /// In fr, this message translates to:
  /// **'Sélectionnez la facture et l\'article, puis saisissez le motif du retour.'**
  String get sellerReturnSelect;

  /// No description provided for @sellerReturnSelectItem.
  ///
  /// In fr, this message translates to:
  /// **'Sélectionnez un article et une unité de vente.'**
  String get sellerReturnSelectItem;

  /// No description provided for @sellerReturnQty.
  ///
  /// In fr, this message translates to:
  /// **'Quantité retournée'**
  String get sellerReturnQty;

  /// No description provided for @sellerReturnQtyExceeds.
  ///
  /// In fr, this message translates to:
  /// **'La quantité dépasse le reste non retourné.'**
  String get sellerReturnQtyExceeds;

  /// No description provided for @sellerReturnReason.
  ///
  /// In fr, this message translates to:
  /// **'Motif du retour'**
  String get sellerReturnReason;

  /// No description provided for @sellerReturnCondition.
  ///
  /// In fr, this message translates to:
  /// **'État de la marchandise'**
  String get sellerReturnCondition;

  /// No description provided for @sellerReturnGood.
  ///
  /// In fr, this message translates to:
  /// **'Bon pour la vente'**
  String get sellerReturnGood;

  /// No description provided for @sellerReturnDefective.
  ///
  /// In fr, this message translates to:
  /// **'Défectueuse'**
  String get sellerReturnDefective;

  /// No description provided for @sellerReturnOwnerSettlement.
  ///
  /// In fr, this message translates to:
  /// **'Engagement sur le magasin — réglé en espèces une fois par le propriétaire'**
  String get sellerReturnOwnerSettlement;

  /// No description provided for @sellerReturnStoreCredit.
  ///
  /// In fr, this message translates to:
  /// **'Déduire la dette puis payer le reste en espèces'**
  String get sellerReturnStoreCredit;

  /// No description provided for @sellerReturnDeductDebt.
  ///
  /// In fr, this message translates to:
  /// **'Le retour est d\'abord déduit de la dette, le reste est enregistré comme crédit client.'**
  String get sellerReturnDeductDebt;

  /// No description provided for @sellerReturnDeductThenCash.
  ///
  /// In fr, this message translates to:
  /// **'Le retour est d\'abord déduit de la dette en cours, le reste est payé en espèces.'**
  String get sellerReturnDeductThenCash;

  /// No description provided for @sellerReturnStoreCommitment.
  ///
  /// In fr, this message translates to:
  /// **'Le montant est enregistré comme engagement sur le magasin, et n\'est payé qu\'une seule fois par le propriétaire.'**
  String get sellerReturnStoreCommitment;

  /// No description provided for @sellerReturnSuccess.
  ///
  /// In fr, this message translates to:
  /// **'Le retour a été enregistré localement et sera envoyé lors de la synchronisation.'**
  String get sellerReturnSuccess;

  /// No description provided for @sellerReturnProcess.
  ///
  /// In fr, this message translates to:
  /// **'Retour de vente'**
  String get sellerReturnProcess;

  /// No description provided for @sellerReturnSettle.
  ///
  /// In fr, this message translates to:
  /// **'Régler le retour'**
  String get sellerReturnSettle;

  /// No description provided for @sellerNoInvoices.
  ///
  /// In fr, this message translates to:
  /// **'Aucune facture locale. Synchronisez d\'abord.'**
  String get sellerNoInvoices;

  /// No description provided for @sellerNoStockAvailable.
  ///
  /// In fr, this message translates to:
  /// **'Aucun stock local pour cet article dans l\'entrepôt sélectionné. Synchronisez d\'abord.'**
  String get sellerNoStockAvailable;

  /// No description provided for @sellerProduct.
  ///
  /// In fr, this message translates to:
  /// **'Produit'**
  String get sellerProduct;

  /// No description provided for @sellerSalesReturns.
  ///
  /// In fr, this message translates to:
  /// **'Ventes et retours'**
  String get sellerSalesReturns;

  /// No description provided for @sellerCreditCustomer.
  ///
  /// In fr, this message translates to:
  /// **'Crédit client'**
  String get sellerCreditCustomer;

  /// No description provided for @sellerUnitPrice.
  ///
  /// In fr, this message translates to:
  /// **'Prix de vente approuvé'**
  String get sellerUnitPrice;

  /// No description provided for @sellerReturnTitle.
  ///
  /// In fr, this message translates to:
  /// **'Retour de vente'**
  String get sellerReturnTitle;

  /// No description provided for @businessModulesTitle.
  ///
  /// In fr, this message translates to:
  /// **'Gestion des unités de vente et d\'achat'**
  String get businessModulesTitle;

  /// No description provided for @businessProducts.
  ///
  /// In fr, this message translates to:
  /// **'Produits'**
  String get businessProducts;

  /// No description provided for @businessCustomers.
  ///
  /// In fr, this message translates to:
  /// **'Clients'**
  String get businessCustomers;

  /// No description provided for @businessSuppliers.
  ///
  /// In fr, this message translates to:
  /// **'Fournisseurs'**
  String get businessSuppliers;

  /// No description provided for @businessPurchases.
  ///
  /// In fr, this message translates to:
  /// **'Achats'**
  String get businessPurchases;

  /// No description provided for @businessFinance.
  ///
  /// In fr, this message translates to:
  /// **'Dépenses et revenus'**
  String get businessFinance;

  /// No description provided for @businessReports.
  ///
  /// In fr, this message translates to:
  /// **'Rapports comptables'**
  String get businessReports;

  /// No description provided for @businessInventory.
  ///
  /// In fr, this message translates to:
  /// **'Stock et entrepôts'**
  String get businessInventory;

  /// No description provided for @businessCustomersDebts.
  ///
  /// In fr, this message translates to:
  /// **'Clients et dettes'**
  String get businessCustomersDebts;

  /// No description provided for @businessSuppliersPurchases.
  ///
  /// In fr, this message translates to:
  /// **'Achats et fournisseurs'**
  String get businessSuppliersPurchases;

  /// No description provided for @businessExpensesRevenue.
  ///
  /// In fr, this message translates to:
  /// **'Dépenses et revenus'**
  String get businessExpensesRevenue;

  /// No description provided for @businessAccountingReports.
  ///
  /// In fr, this message translates to:
  /// **'Rapports comptables'**
  String get businessAccountingReports;

  /// No description provided for @businessRetry.
  ///
  /// In fr, this message translates to:
  /// **'Réessayer'**
  String get businessRetry;

  /// No description provided for @businessClose.
  ///
  /// In fr, this message translates to:
  /// **'Fermer'**
  String get businessClose;

  /// No description provided for @businessCancel.
  ///
  /// In fr, this message translates to:
  /// **'Annuler'**
  String get businessCancel;

  /// No description provided for @businessSave.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrer localement'**
  String get businessSave;

  /// No description provided for @businessSaving.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrement...'**
  String get businessSaving;

  /// No description provided for @businessAddUnit.
  ///
  /// In fr, this message translates to:
  /// **'Ajouter une unité'**
  String get businessAddUnit;

  /// No description provided for @businessAddProduct.
  ///
  /// In fr, this message translates to:
  /// **'Ajouter un produit hors ligne'**
  String get businessAddProduct;

  /// No description provided for @businessAddCustomer.
  ///
  /// In fr, this message translates to:
  /// **'Ajouter un client hors ligne'**
  String get businessAddCustomer;

  /// No description provided for @businessAddSupplier.
  ///
  /// In fr, this message translates to:
  /// **'Ajouter un fournisseur hors ligne'**
  String get businessAddSupplier;

  /// No description provided for @businessCreateTransfer.
  ///
  /// In fr, this message translates to:
  /// **'Créer un transfert de stock'**
  String get businessCreateTransfer;

  /// No description provided for @businessNewRevenue.
  ///
  /// In fr, this message translates to:
  /// **'Nouveau revenu'**
  String get businessNewRevenue;

  /// No description provided for @businessOtherRevenue.
  ///
  /// In fr, this message translates to:
  /// **'Autres revenus'**
  String get businessOtherRevenue;

  /// No description provided for @businessNewExpense.
  ///
  /// In fr, this message translates to:
  /// **'Nouvelle dépense'**
  String get businessNewExpense;

  /// No description provided for @businessExpenses.
  ///
  /// In fr, this message translates to:
  /// **'Dépenses'**
  String get businessExpenses;

  /// No description provided for @businessNewProduct.
  ///
  /// In fr, this message translates to:
  /// **'Nouveau produit'**
  String get businessNewProduct;

  /// No description provided for @businessNewCustomer.
  ///
  /// In fr, this message translates to:
  /// **'Nouveau client'**
  String get businessNewCustomer;

  /// No description provided for @businessNewSupplier.
  ///
  /// In fr, this message translates to:
  /// **'Nouveau fournisseur'**
  String get businessNewSupplier;

  /// No description provided for @businessNewPurchase.
  ///
  /// In fr, this message translates to:
  /// **'Nouvel achat'**
  String get businessNewPurchase;

  /// No description provided for @businessStartInventory.
  ///
  /// In fr, this message translates to:
  /// **'Démarrer l\'inventaire'**
  String get businessStartInventory;

  /// No description provided for @businessFullInventory.
  ///
  /// In fr, this message translates to:
  /// **'Inventaire complet'**
  String get businessFullInventory;

  /// No description provided for @businessPartialInventory.
  ///
  /// In fr, this message translates to:
  /// **'Sélectionnez les produits inclus dans l\'inventaire partiel'**
  String get businessPartialInventory;

  /// No description provided for @businessStockAdjustment.
  ///
  /// In fr, this message translates to:
  /// **'Ajustement de stock'**
  String get businessStockAdjustment;

  /// No description provided for @businessStockAdjustmentOffline.
  ///
  /// In fr, this message translates to:
  /// **'Ajustement de stock hors ligne'**
  String get businessStockAdjustmentOffline;

  /// No description provided for @businessRecordPayment.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrer un paiement client hors ligne'**
  String get businessRecordPayment;

  /// No description provided for @businessRecordSupplierPayment.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrer un paiement fournisseur'**
  String get businessRecordSupplierPayment;

  /// No description provided for @businessRecordExpense.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrer une dépense hors ligne'**
  String get businessRecordExpense;

  /// No description provided for @businessRecordRevenue.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrer un autre revenu hors ligne'**
  String get businessRecordRevenue;

  /// No description provided for @businessRecordPurchase.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrer un achat hors ligne'**
  String get businessRecordPurchase;

  /// No description provided for @businessReceive.
  ///
  /// In fr, this message translates to:
  /// **'Réception'**
  String get businessReceive;

  /// No description provided for @businessPartialReceive.
  ///
  /// In fr, this message translates to:
  /// **'Réception partielle d\'achat'**
  String get businessPartialReceive;

  /// No description provided for @businessReceiveTransfer.
  ///
  /// In fr, this message translates to:
  /// **'Réception partielle de transfert'**
  String get businessReceiveTransfer;

  /// No description provided for @businessApprove.
  ///
  /// In fr, this message translates to:
  /// **'Approbation'**
  String get businessApprove;

  /// No description provided for @businessSend.
  ///
  /// In fr, this message translates to:
  /// **'Envoyer'**
  String get businessSend;

  /// No description provided for @businessSendForReview.
  ///
  /// In fr, this message translates to:
  /// **'Envoyer pour révision'**
  String get businessSendForReview;

  /// No description provided for @businessCancelTransfer.
  ///
  /// In fr, this message translates to:
  /// **'Annuler le reste'**
  String get businessCancelTransfer;

  /// No description provided for @businessCancelInventory.
  ///
  /// In fr, this message translates to:
  /// **'Annuler l\'inventaire'**
  String get businessCancelInventory;

  /// No description provided for @businessName.
  ///
  /// In fr, this message translates to:
  /// **'Nom'**
  String get businessName;

  /// No description provided for @businessBarcode.
  ///
  /// In fr, this message translates to:
  /// **'Code-barres'**
  String get businessBarcode;

  /// No description provided for @businessCategory.
  ///
  /// In fr, this message translates to:
  /// **'Catégorie'**
  String get businessCategory;

  /// No description provided for @businessPrice.
  ///
  /// In fr, this message translates to:
  /// **'Prix'**
  String get businessPrice;

  /// No description provided for @businessQuantity.
  ///
  /// In fr, this message translates to:
  /// **'Quantité'**
  String get businessQuantity;

  /// No description provided for @businessUnit.
  ///
  /// In fr, this message translates to:
  /// **'Unité'**
  String get businessUnit;

  /// No description provided for @businessBaseUnit.
  ///
  /// In fr, this message translates to:
  /// **'Unité de base'**
  String get businessBaseUnit;

  /// No description provided for @businessUnitPrice.
  ///
  /// In fr, this message translates to:
  /// **'Prix unitaire'**
  String get businessUnitPrice;

  /// No description provided for @businessBasePrice.
  ///
  /// In fr, this message translates to:
  /// **'Prix de vente de base'**
  String get businessBasePrice;

  /// No description provided for @businessSupplier.
  ///
  /// In fr, this message translates to:
  /// **'Fournisseur'**
  String get businessSupplier;

  /// No description provided for @businessCustomer.
  ///
  /// In fr, this message translates to:
  /// **'Client'**
  String get businessCustomer;

  /// No description provided for @businessWarehouse.
  ///
  /// In fr, this message translates to:
  /// **'Entrepôt'**
  String get businessWarehouse;

  /// No description provided for @businessSourceWarehouse.
  ///
  /// In fr, this message translates to:
  /// **'Entrepôt source'**
  String get businessSourceWarehouse;

  /// No description provided for @businessDestWarehouse.
  ///
  /// In fr, this message translates to:
  /// **'Entrepôt de destination'**
  String get businessDestWarehouse;

  /// No description provided for @businessReceivingWarehouse.
  ///
  /// In fr, this message translates to:
  /// **'Entrepôt de réception'**
  String get businessReceivingWarehouse;

  /// No description provided for @businessAddress.
  ///
  /// In fr, this message translates to:
  /// **'Adresse'**
  String get businessAddress;

  /// No description provided for @businessCity.
  ///
  /// In fr, this message translates to:
  /// **'Ville'**
  String get businessCity;

  /// No description provided for @businessPhone.
  ///
  /// In fr, this message translates to:
  /// **'Téléphone'**
  String get businessPhone;

  /// No description provided for @businessTaxNumber.
  ///
  /// In fr, this message translates to:
  /// **'Numéro fiscal'**
  String get businessTaxNumber;

  /// No description provided for @businessDescription.
  ///
  /// In fr, this message translates to:
  /// **'Description'**
  String get businessDescription;

  /// No description provided for @businessReason.
  ///
  /// In fr, this message translates to:
  /// **'Motif'**
  String get businessReason;

  /// No description provided for @businessReasonForDiff.
  ///
  /// In fr, this message translates to:
  /// **'Motif en cas de différence'**
  String get businessReasonForDiff;

  /// No description provided for @businessPersonResponsible.
  ///
  /// In fr, this message translates to:
  /// **'Personne responsable'**
  String get businessPersonResponsible;

  /// No description provided for @businessPaymentMethod.
  ///
  /// In fr, this message translates to:
  /// **'Méthode de paiement'**
  String get businessPaymentMethod;

  /// No description provided for @businessPaymentTerms.
  ///
  /// In fr, this message translates to:
  /// **'Conditions de paiement'**
  String get businessPaymentTerms;

  /// No description provided for @businessReceiptNumber.
  ///
  /// In fr, this message translates to:
  /// **'Numéro de reçu (optionnel)'**
  String get businessReceiptNumber;

  /// No description provided for @businessRevenueAccount.
  ///
  /// In fr, this message translates to:
  /// **'Compte de revenu'**
  String get businessRevenueAccount;

  /// No description provided for @businessExpenseAccount.
  ///
  /// In fr, this message translates to:
  /// **'Compte de dépense'**
  String get businessExpenseAccount;

  /// No description provided for @businessCollectionAccount.
  ///
  /// In fr, this message translates to:
  /// **'Compte de recouvrement'**
  String get businessCollectionAccount;

  /// No description provided for @businessPaymentAccount.
  ///
  /// In fr, this message translates to:
  /// **'Compte de paiement'**
  String get businessPaymentAccount;

  /// No description provided for @businessCash.
  ///
  /// In fr, this message translates to:
  /// **'Espèces'**
  String get businessCash;

  /// No description provided for @businessBankTransfer.
  ///
  /// In fr, this message translates to:
  /// **'Virement bancaire'**
  String get businessBankTransfer;

  /// No description provided for @businessIncrease.
  ///
  /// In fr, this message translates to:
  /// **'Augmentation'**
  String get businessIncrease;

  /// No description provided for @businessDecrease.
  ///
  /// In fr, this message translates to:
  /// **'Diminution'**
  String get businessDecrease;

  /// No description provided for @businessUnitFactor.
  ///
  /// In fr, this message translates to:
  /// **'Combien d\'unités de base dans cette unité ?'**
  String get businessUnitFactor;

  /// No description provided for @businessSalePrice.
  ///
  /// In fr, this message translates to:
  /// **'Prix de vente (laisser vide pour calculer à partir du prix de base)'**
  String get businessSalePrice;

  /// No description provided for @businessOptionalPurchasePrice.
  ///
  /// In fr, this message translates to:
  /// **'Prix d\'achat optionnel'**
  String get businessOptionalPurchasePrice;

  /// No description provided for @businessSelectAtLeastOne.
  ///
  /// In fr, this message translates to:
  /// **'Sélectionnez au moins un produit pour l\'inventaire partiel.'**
  String get businessSelectAtLeastOne;

  /// No description provided for @businessSelectValidUnit.
  ///
  /// In fr, this message translates to:
  /// **'Sélectionnez une unité valide.'**
  String get businessSelectValidUnit;

  /// No description provided for @businessSelectProductWarehouse.
  ///
  /// In fr, this message translates to:
  /// **'Synchronisez d\'abord un produit et un entrepôt actifs.'**
  String get businessSelectProductWarehouse;

  /// No description provided for @businessSelectSupplierProductWarehouse.
  ///
  /// In fr, this message translates to:
  /// **'Synchronisez d\'abord un fournisseur, un produit et un entrepôt actifs.'**
  String get businessSelectSupplierProductWarehouse;

  /// No description provided for @businessSelectCustomer.
  ///
  /// In fr, this message translates to:
  /// **'Synchronisez d\'abord un client actif.'**
  String get businessSelectCustomer;

  /// No description provided for @businessSelectWarehouse.
  ///
  /// In fr, this message translates to:
  /// **'Synchronisez d\'abord un entrepôt actif.'**
  String get businessSelectWarehouse;

  /// No description provided for @businessSelectProduct.
  ///
  /// In fr, this message translates to:
  /// **'Synchronisez d\'abord un produit actif et deux entrepôts actifs.'**
  String get businessSelectProduct;

  /// No description provided for @businessSelectActiveProduct.
  ///
  /// In fr, this message translates to:
  /// **'Synchronisez au moins un produit actif pour démarrer l\'inventaire.'**
  String get businessSelectActiveProduct;

  /// No description provided for @businessSelectUnreceivedPurchase.
  ///
  /// In fr, this message translates to:
  /// **'Synchronisez d\'abord un achat non reçu et un entrepôt actif.'**
  String get businessSelectUnreceivedPurchase;

  /// No description provided for @businessSelectSupplier.
  ///
  /// In fr, this message translates to:
  /// **'Synchronisez d\'abord un fournisseur actif.'**
  String get businessSelectSupplier;

  /// No description provided for @businessSelectTransfer.
  ///
  /// In fr, this message translates to:
  /// **'Sélectionnez l\'achat, l\'article et l\'entrepôt.'**
  String get businessSelectTransfer;

  /// No description provided for @businessNoData.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de lire les données locales.'**
  String get businessNoData;

  /// No description provided for @businessNoChanges.
  ///
  /// In fr, this message translates to:
  /// **'Aucune modification à enregistrer.'**
  String get businessNoChanges;

  /// No description provided for @businessNoReceivableItems.
  ///
  /// In fr, this message translates to:
  /// **'Aucun article à recevoir pour ce transfert.'**
  String get businessNoReceivableItems;

  /// No description provided for @businessNoPurchaseDetails.
  ///
  /// In fr, this message translates to:
  /// **'Aucun détail d\'article local pour cet achat.'**
  String get businessNoPurchaseDetails;

  /// No description provided for @businessNoLocalRecords.
  ///
  /// In fr, this message translates to:
  /// **'Aucune donnée enregistrée. Synchronisez pour mettre à jour.'**
  String get businessNoLocalRecords;

  /// No description provided for @businessNoAccountMovements.
  ///
  /// In fr, this message translates to:
  /// **'Aucun mouvement de compte local pour cette partie.'**
  String get businessNoAccountMovements;

  /// No description provided for @businessNoUnits.
  ///
  /// In fr, this message translates to:
  /// **'Aucune unité supplémentaire pour ce produit.'**
  String get businessNoUnits;

  /// No description provided for @businessNoWriteOperation.
  ///
  /// In fr, this message translates to:
  /// **'Les rapports sont disponibles en lecture seule.'**
  String get businessNoWriteOperation;

  /// No description provided for @businessSyncFirst.
  ///
  /// In fr, this message translates to:
  /// **'Synchronisez le plan comptable; un compte de revenu actif et un compte de caisse ou de banque actif sont requis.'**
  String get businessSyncFirst;

  /// No description provided for @businessSyncExpenseFirst.
  ///
  /// In fr, this message translates to:
  /// **'Synchronisez le plan comptable; un compte de dépense actif et un compte de caisse ou de banque actif sont requis.'**
  String get businessSyncExpenseFirst;

  /// No description provided for @businessInvalidData.
  ///
  /// In fr, this message translates to:
  /// **'Données invalides.'**
  String get businessInvalidData;

  /// No description provided for @businessIncompleteTransfer.
  ///
  /// In fr, this message translates to:
  /// **'Données de transfert incomplètes.'**
  String get businessIncompleteTransfer;

  /// No description provided for @businessIncompleteProductWarehouse.
  ///
  /// In fr, this message translates to:
  /// **'Données du produit ou de l\'entrepôt incomplètes.'**
  String get businessIncompleteProductWarehouse;

  /// No description provided for @businessIncompleteSupplierProduct.
  ///
  /// In fr, this message translates to:
  /// **'Données du fournisseur ou du produit incomplètes.'**
  String get businessIncompleteSupplierProduct;

  /// No description provided for @businessPriceOutOfRange.
  ///
  /// In fr, this message translates to:
  /// **'Le prix et l\'unité de base sont hors de la plage de modification actuellement disponible.'**
  String get businessPriceOutOfRange;

  /// No description provided for @businessInvalidAmount.
  ///
  /// In fr, this message translates to:
  /// **'Valeur invalide.'**
  String get businessInvalidAmount;

  /// No description provided for @businessSavedLocally.
  ///
  /// In fr, this message translates to:
  /// **'Enregistré localement; en attente de décision du serveur'**
  String get businessSavedLocally;

  /// No description provided for @businessPendingSync.
  ///
  /// In fr, this message translates to:
  /// **'Opérations en attente de synchronisation ou à réviser'**
  String get businessPendingSync;

  /// No description provided for @businessLocalSummary.
  ///
  /// In fr, this message translates to:
  /// **'Ces données sont enregistrées sur cet appareil.'**
  String get businessLocalSummary;

  /// No description provided for @businessNotApproved.
  ///
  /// In fr, this message translates to:
  /// **'Non approuvé et non résolu'**
  String get businessNotApproved;

  /// No description provided for @businessLocalReport.
  ///
  /// In fr, this message translates to:
  /// **'Ceci est un résumé local des enregistrements synchronisés, et non un substitut aux rapports comptables approuvés ou au calcul du bénéfice net.'**
  String get businessLocalReport;

  /// No description provided for @businessServerApproval.
  ///
  /// In fr, this message translates to:
  /// **'Ne s\'applique pas automatiquement aux opérations de vente ou de stock.'**
  String get businessServerApproval;

  /// No description provided for @businessConflictHandling.
  ///
  /// In fr, this message translates to:
  /// **'La détection de conflit signifie que le RPC a rejeté l\'opération ou a signalé un conflit; '**
  String get businessConflictHandling;

  /// No description provided for @businessPriceChangePending.
  ///
  /// In fr, this message translates to:
  /// **'Les modifications d\'unités et de prix restent en attente localement jusqu\'à ce que le serveur les accepte.'**
  String get businessPriceChangePending;

  /// No description provided for @businessUnitPricePending.
  ///
  /// In fr, this message translates to:
  /// **'Le prix de vente de base est enregistré comme opération indépendante après la création du produit; '**
  String get businessUnitPricePending;

  /// No description provided for @businessUnitPriceNote.
  ///
  /// In fr, this message translates to:
  /// **'Et les prix des unités de vente personnalisées ne changent pas.'**
  String get businessUnitPriceNote;

  /// No description provided for @businessPriceChangeNote.
  ///
  /// In fr, this message translates to:
  /// **'Traité par une nouvelle opération de correction de portée.'**
  String get businessPriceChangeNote;

  /// No description provided for @businessPriceNote.
  ///
  /// In fr, this message translates to:
  /// **'Les prix des unités personnalisées ne changent pas. Le prix dépend de l\'acceptation du serveur.'**
  String get businessPriceNote;

  /// No description provided for @businessTransferSynced.
  ///
  /// In fr, this message translates to:
  /// **'L\'envoi du transfert a été ajouté à la file de synchronisation.'**
  String get businessTransferSynced;

  /// No description provided for @businessTransferCancelled.
  ///
  /// In fr, this message translates to:
  /// **'L\'annulation du transfert a été ajoutée à la file de synchronisation.'**
  String get businessTransferCancelled;

  /// No description provided for @businessInventorySynced.
  ///
  /// In fr, this message translates to:
  /// **'L\'envoi de l\'inventaire a été ajouté à la file de synchronisation.'**
  String get businessInventorySynced;

  /// No description provided for @businessInventoryCancelled.
  ///
  /// In fr, this message translates to:
  /// **'L\'annulation de la session d\'inventaire a été ajoutée à la file de synchronisation.'**
  String get businessInventoryCancelled;

  /// No description provided for @businessInventoryApproved.
  ///
  /// In fr, this message translates to:
  /// **'L\'approbation de l\'inventaire a été ajoutée; le serveur appliquera les différences de stock après vérification.'**
  String get businessInventoryApproved;

  /// No description provided for @businessMetadataUpdated.
  ///
  /// In fr, this message translates to:
  /// **'La modification des métadonnées a été ajoutée en attente de synchronisation.'**
  String get businessMetadataUpdated;

  /// No description provided for @businessSavedLocally2.
  ///
  /// In fr, this message translates to:
  /// **'Données enregistrées localement; dépendent de l\'acceptation du serveur.'**
  String get businessSavedLocally2;

  /// No description provided for @businessTransferSaved.
  ///
  /// In fr, this message translates to:
  /// **'Transfert enregistré localement; le stock ne changera pas avant l\'envoi et l\'acceptation du transfert.'**
  String get businessTransferSaved;

  /// No description provided for @businessReceiveSaved.
  ///
  /// In fr, this message translates to:
  /// **'Réception enregistrée localement en attente de synchronisation.'**
  String get businessReceiveSaved;

  /// No description provided for @businessReceiveNoStock.
  ///
  /// In fr, this message translates to:
  /// **'Réception enregistrée localement; le stock ne changera pas avant l\'acceptation du serveur.'**
  String get businessReceiveNoStock;

  /// No description provided for @businessPurchaseSaved.
  ///
  /// In fr, this message translates to:
  /// **'Achat enregistré localement en attente de synchronisation.'**
  String get businessPurchaseSaved;

  /// No description provided for @businessInventorySaved.
  ///
  /// In fr, this message translates to:
  /// **'Session d\'inventaire enregistrée localement en attente de synchronisation.'**
  String get businessInventorySaved;

  /// No description provided for @businessCountSaved.
  ///
  /// In fr, this message translates to:
  /// **'Résultat du comptage enregistré localement en attente de synchronisation.'**
  String get businessCountSaved;

  /// No description provided for @businessAdjustmentSaved.
  ///
  /// In fr, this message translates to:
  /// **'Ajustement enregistré localement en attente de synchronisation.'**
  String get businessAdjustmentSaved;

  /// No description provided for @businessPaymentSaved.
  ///
  /// In fr, this message translates to:
  /// **'Paiement enregistré localement en attente de synchronisation.'**
  String get businessPaymentSaved;

  /// No description provided for @businessExpenseSaved.
  ///
  /// In fr, this message translates to:
  /// **'Dépense enregistrée localement; sera reportée après vérification et équilibrage par le serveur.'**
  String get businessExpenseSaved;

  /// No description provided for @businessRevenueSaved.
  ///
  /// In fr, this message translates to:
  /// **'Revenu enregistré localement; le serveur le reportera vers les deux comptes sélectionnés avec une écriture équilibrée.'**
  String get businessRevenueSaved;

  /// No description provided for @businessProductSaved.
  ///
  /// In fr, this message translates to:
  /// **'Produit et prix enregistrés localement; en attente d\'acceptation de synchronisation.'**
  String get businessProductSaved;

  /// No description provided for @businessPriceSaved.
  ///
  /// In fr, this message translates to:
  /// **'Modification de prix enregistrée localement; appliquée après vérification par le serveur.'**
  String get businessPriceSaved;

  /// No description provided for @businessUnitSaved.
  ///
  /// In fr, this message translates to:
  /// **'Modification d\'unité enregistrée localement en attente de confirmation du serveur.'**
  String get businessUnitSaved;

  /// No description provided for @businessMetadataSaved.
  ///
  /// In fr, this message translates to:
  /// **'Données enregistrées localement; dépendent de l\'acceptation du serveur.'**
  String get businessMetadataSaved;

  /// No description provided for @businessCustomerSaved.
  ///
  /// In fr, this message translates to:
  /// **'Modification des métadonnées enregistrée en attente de synchronisation.'**
  String get businessCustomerSaved;

  /// No description provided for @businessGenericSaved.
  ///
  /// In fr, this message translates to:
  /// **'Enregistré localement; en attente de décision du serveur · '**
  String get businessGenericSaved;

  /// No description provided for @businessSuppliersBalances.
  ///
  /// In fr, this message translates to:
  /// **'Soldes des fournisseurs'**
  String get businessSuppliersBalances;

  /// No description provided for @businessItemsWithBalance.
  ///
  /// In fr, this message translates to:
  /// **'Articles avec solde'**
  String get businessItemsWithBalance;

  /// No description provided for @businessActiveCustomers.
  ///
  /// In fr, this message translates to:
  /// **'Clients actifs'**
  String get businessActiveCustomers;

  /// No description provided for @businessActiveProducts.
  ///
  /// In fr, this message translates to:
  /// **'Produits actifs'**
  String get businessActiveProducts;

  /// No description provided for @businessActiveSuppliers.
  ///
  /// In fr, this message translates to:
  /// **'Fournisseurs actifs'**
  String get businessActiveSuppliers;

  /// No description provided for @businessUnreceivedPurchases.
  ///
  /// In fr, this message translates to:
  /// **'Achats non supprimés'**
  String get businessUnreceivedPurchases;

  /// No description provided for @businessPendingOperations.
  ///
  /// In fr, this message translates to:
  /// **'Opérations en attente de synchronisation ou à réviser'**
  String get businessPendingOperations;

  /// No description provided for @businessStockAlerts.
  ///
  /// In fr, this message translates to:
  /// **'Alertes de stock'**
  String get businessStockAlerts;

  /// No description provided for @businessAlertsRequireAttention.
  ///
  /// In fr, this message translates to:
  /// **'Alertes nécessitant un suivi'**
  String get businessAlertsRequireAttention;

  /// No description provided for @businessInventorySessions.
  ///
  /// In fr, this message translates to:
  /// **'Sessions d\'inventaire'**
  String get businessInventorySessions;

  /// No description provided for @businessStockMovements.
  ///
  /// In fr, this message translates to:
  /// **'Mouvements de stock'**
  String get businessStockMovements;

  /// No description provided for @businessTransfers.
  ///
  /// In fr, this message translates to:
  /// **'Transferts de stock'**
  String get businessTransfers;

  /// No description provided for @businessSupplierPayments.
  ///
  /// In fr, this message translates to:
  /// **'Paiements fournisseurs'**
  String get businessSupplierPayments;

  /// No description provided for @businessPaymentsRecorded.
  ///
  /// In fr, this message translates to:
  /// **'Paiements enregistrés'**
  String get businessPaymentsRecorded;

  /// No description provided for @businessCustomerStatement.
  ///
  /// In fr, this message translates to:
  /// **'Relevé de compte client'**
  String get businessCustomerStatement;

  /// No description provided for @businessSupplierStatement.
  ///
  /// In fr, this message translates to:
  /// **'Relevé de compte fournisseur'**
  String get businessSupplierStatement;

  /// No description provided for @businessAccounting.
  ///
  /// In fr, this message translates to:
  /// **'Écritures du grand livre'**
  String get businessAccounting;

  /// No description provided for @businessActiveAccounting.
  ///
  /// In fr, this message translates to:
  /// **'Comptabilité approuvée ou calcul du bénéfice net.'**
  String get businessActiveAccounting;

  /// No description provided for @businessLocalRecords.
  ///
  /// In fr, this message translates to:
  /// **'Ces données sont enregistrées sur cet appareil.'**
  String get businessLocalRecords;

  /// No description provided for @sellerRefundRegistered.
  ///
  /// In fr, this message translates to:
  /// **'Le remboursement du retour a été enregistré et équilibré comptablement.'**
  String get sellerRefundRegistered;

  /// No description provided for @sellerAccountCreated.
  ///
  /// In fr, this message translates to:
  /// **'Compte vendeur créé'**
  String get sellerAccountCreated;

  /// No description provided for @sellerNameColon.
  ///
  /// In fr, this message translates to:
  /// **'Nom :'**
  String get sellerNameColon;

  /// No description provided for @sellerPhoneColon.
  ///
  /// In fr, this message translates to:
  /// **'Téléphone :'**
  String get sellerPhoneColon;

  /// No description provided for @sellerContinueLater.
  ///
  /// In fr, this message translates to:
  /// **'Continuer plus tard'**
  String get sellerContinueLater;

  /// No description provided for @sellerPasswordInstruction.
  ///
  /// In fr, this message translates to:
  /// **'Conservez-la et remettez-la au vendeur en toute sécurité. Ne l\'envoyez pas par SMS. Si vous choisissez de continuer plus tard, vous pourrez récupérer le résultat depuis cet appareil.'**
  String get sellerPasswordInstruction;

  /// No description provided for @sellerNameLengthError.
  ///
  /// In fr, this message translates to:
  /// **'Entrez un nom de 2 à 160 caractères.'**
  String get sellerNameLengthError;

  /// No description provided for @sellerRefreshListError.
  ///
  /// In fr, this message translates to:
  /// **'Le compte a été créé et le mot de passe temporaire remis, mais la liste des vendeurs n\'a pas pu être mise à jour.'**
  String get sellerRefreshListError;

  /// No description provided for @sellerNoServerResponse.
  ///
  /// In fr, this message translates to:
  /// **'Aucune réponse du serveur. La demande a été enregistrée; réessayez avec les mêmes données pour récupérer le résultat.'**
  String get sellerNoServerResponse;

  /// No description provided for @sellerServerTimeout.
  ///
  /// In fr, this message translates to:
  /// **'Délai d\'attente du serveur dépassé. La demande a été enregistrée; réessayez avec les mêmes données pour récupérer le résultat.'**
  String get sellerServerTimeout;

  /// No description provided for @sellerAccountCreateError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de créer le compte depuis le serveur. Réessayez après vérification de la connexion.'**
  String get sellerAccountCreateError;

  /// No description provided for @sellerPersistRequestError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible d\'enregistrer ou de récupérer la demande de création de vendeur en toute sécurité. Aucune nouvelle demande n\'a été lancée sans enregistrement.'**
  String get sellerPersistRequestError;

  /// No description provided for @sellerClearRequestError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de supprimer l\'enregistrement de la demande sécurisée; il restera récupérable par le même propriétaire.'**
  String get sellerClearRequestError;

  /// No description provided for @sellerPhoneInUse.
  ///
  /// In fr, this message translates to:
  /// **'Le numéro de téléphone est déjà associé à un compte ATACK PLUS.'**
  String get sellerPhoneInUse;

  /// No description provided for @sellerRequestChanged.
  ///
  /// In fr, this message translates to:
  /// **'Les données de la demande ont changé. Vérifiez les données et réessayez.'**
  String get sellerRequestChanged;

  /// No description provided for @sellerOwnerOnly.
  ///
  /// In fr, this message translates to:
  /// **'Cette opération est réservée au propriétaire du magasin.'**
  String get sellerOwnerOnly;

  /// No description provided for @sellerAccountCreateGenericError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de créer le compte. Conservez les données et réessayez.'**
  String get sellerAccountCreateGenericError;

  /// No description provided for @sellerDeviceOwnerMessage.
  ///
  /// In fr, this message translates to:
  /// **'Cet appareil est enregistré pour le compte du propriétaire.'**
  String get sellerDeviceOwnerMessage;

  /// Device linked message.
  ///
  /// In fr, this message translates to:
  /// **'Cet appareil a été lié à {user}. Déconnectez le propriétaire puis connectez-vous avec le compte vendeur.'**
  String sellerDeviceLinked(String user);

  /// No description provided for @sellerDeviceLinkError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de lier l\'appareil. Vérifiez la permission sync.manage et la connexion.'**
  String get sellerDeviceLinkError;

  /// No description provided for @sellerLoadRequestError2.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de récupérer une demande de création précédente. Aucune nouvelle demande ne sera lancée tant que la demande n\'est pas lue en toute sécurité.'**
  String get sellerLoadRequestError2;

  /// No description provided for @sellerRetryLoadRequest.
  ///
  /// In fr, this message translates to:
  /// **'Réessayer la récupération de la demande'**
  String get sellerRetryLoadRequest;

  /// No description provided for @sellerPendingRequestNote.
  ///
  /// In fr, this message translates to:
  /// **'Une demande précédente est incomplète. La même demande sera réessayée pour récupérer le résultat; ses données ne peuvent pas être modifiées maintenant.'**
  String get sellerPendingRequestNote;

  /// No description provided for @sellerNameFullLabel.
  ///
  /// In fr, this message translates to:
  /// **'Nom complet'**
  String get sellerNameFullLabel;

  /// No description provided for @sellerPhonePlaceholder.
  ///
  /// In fr, this message translates to:
  /// **'0550123456 ou +213...'**
  String get sellerPhonePlaceholder;

  /// No description provided for @sellerCreating.
  ///
  /// In fr, this message translates to:
  /// **'Création en cours...'**
  String get sellerCreating;

  /// No description provided for @sellerCreateAccountBtn2.
  ///
  /// In fr, this message translates to:
  /// **'Créer un compte'**
  String get sellerCreateAccountBtn2;

  /// No description provided for @sellerRecoverPassword.
  ///
  /// In fr, this message translates to:
  /// **'Récupérer le mot de passe'**
  String get sellerRecoverPassword;

  /// No description provided for @sellerSettlementNotConfirmed.
  ///
  /// In fr, this message translates to:
  /// **'Le serveur n\'a pas confirmé le remboursement du retour; vérifiez le statut avant de réessayer.'**
  String get sellerSettlementNotConfirmed;

  /// No description provided for @sellerCreateSellerAccount.
  ///
  /// In fr, this message translates to:
  /// **'Créer un compte vendeur'**
  String get sellerCreateSellerAccount;

  /// No description provided for @sellerDeviceOwnerDesc.
  ///
  /// In fr, this message translates to:
  /// **'Le propriétaire enregistre l\'appareil depuis son compte et les autorisations de synchronisation.'**
  String get sellerDeviceOwnerDesc;

  /// No description provided for @sellerLogoutTooltip.
  ///
  /// In fr, this message translates to:
  /// **'Déconnexion'**
  String get sellerLogoutTooltip;

  /// No description provided for @sellerRefreshList.
  ///
  /// In fr, this message translates to:
  /// **'Mettre à jour la liste'**
  String get sellerRefreshList;

  /// No description provided for @sellerRefreshReturns.
  ///
  /// In fr, this message translates to:
  /// **'Mettre à jour les engagements'**
  String get sellerRefreshReturns;

  /// No description provided for @sellerRegisterDevice.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrer l\'appareil du propriétaire'**
  String get sellerRegisterDevice;

  /// No description provided for @sellerSellerAccountsTitle.
  ///
  /// In fr, this message translates to:
  /// **'Comptes vendeurs'**
  String get sellerSellerAccountsTitle;

  /// No description provided for @sellerUnknownReturnsTitle.
  ///
  /// In fr, this message translates to:
  /// **'Engagements de retour inconnus'**
  String get sellerUnknownReturnsTitle;

  /// No description provided for @sellerNoPhone.
  ///
  /// In fr, this message translates to:
  /// **'Sans numéro'**
  String get sellerNoPhone;

  /// No description provided for @businessCorrectData.
  ///
  /// In fr, this message translates to:
  /// **'Corrigez les données et créez une nouvelle opération'**
  String get businessCorrectData;

  /// No description provided for @businessPiece.
  ///
  /// In fr, this message translates to:
  /// **'pièce'**
  String get businessPiece;

  /// No description provided for @businessGram.
  ///
  /// In fr, this message translates to:
  /// **'gramme'**
  String get businessGram;

  /// No description provided for @businessKilogram.
  ///
  /// In fr, this message translates to:
  /// **'kilogramme'**
  String get businessKilogram;

  /// No description provided for @businessLiter.
  ///
  /// In fr, this message translates to:
  /// **'litre'**
  String get businessLiter;

  /// No description provided for @businessBox.
  ///
  /// In fr, this message translates to:
  /// **'boîte'**
  String get businessBox;

  /// No description provided for @businessCarton.
  ///
  /// In fr, this message translates to:
  /// **'carton'**
  String get businessCarton;

  /// No description provided for @businessPriceChange.
  ///
  /// In fr, this message translates to:
  /// **'Modifier le prix de base'**
  String get businessPriceChange;

  /// No description provided for @businessEditCustomer.
  ///
  /// In fr, this message translates to:
  /// **'Modifier les données du client'**
  String get businessEditCustomer;

  /// No description provided for @businessEditSupplier.
  ///
  /// In fr, this message translates to:
  /// **'Modifier les données du fournisseur'**
  String get businessEditSupplier;

  /// No description provided for @businessEnterPrice.
  ///
  /// In fr, this message translates to:
  /// **'Entrez le prix utilisé par défaut lors de la vente'**
  String get businessEnterPrice;

  /// No description provided for @businessSaveError.
  ///
  /// In fr, this message translates to:
  /// **'Impossible d\'enregistrer le produit localement : {error}'**
  String businessSaveError(String error);

  /// No description provided for @businessUnits.
  ///
  /// In fr, this message translates to:
  /// **'Unités {name}'**
  String businessUnits(String name);

  /// No description provided for @businessEditUnit.
  ///
  /// In fr, this message translates to:
  /// **'Modifier l\'unité'**
  String get businessEditUnit;

  /// No description provided for @businessEditUnitTooltip.
  ///
  /// In fr, this message translates to:
  /// **'Modifier l\'unité'**
  String get businessEditUnitTooltip;

  /// No description provided for @dashboardMenu.
  ///
  /// In fr, this message translates to:
  /// **'Menu'**
  String get dashboardMenu;

  /// No description provided for @syncPhaseInit.
  ///
  /// In fr, this message translates to:
  /// **'Initialisation des données locales'**
  String get syncPhaseInit;

  /// No description provided for @syncPhasePush.
  ///
  /// In fr, this message translates to:
  /// **'Envoi des opérations'**
  String get syncPhasePush;

  /// No description provided for @syncPhasePull.
  ///
  /// In fr, this message translates to:
  /// **'Réception des mises à jour serveur'**
  String get syncPhasePull;

  /// No description provided for @syncButtonLabel.
  ///
  /// In fr, this message translates to:
  /// **'Synchronisation'**
  String get syncButtonLabel;

  /// No description provided for @devicesManagementLabel.
  ///
  /// In fr, this message translates to:
  /// **'Gestion des appareils'**
  String get devicesManagementLabel;

  /// No description provided for @deviceAuthorized.
  ///
  /// In fr, this message translates to:
  /// **'L\'appareil est autorisé à synchroniser.'**
  String get deviceAuthorized;

  /// No description provided for @businessEditProduct.
  ///
  /// In fr, this message translates to:
  /// **'Modifier les données du produit'**
  String get businessEditProduct;

  /// No description provided for @businessProduct.
  ///
  /// In fr, this message translates to:
  /// **'Produit'**
  String get businessProduct;

  /// No description provided for @businessAmount.
  ///
  /// In fr, this message translates to:
  /// **'Montant'**
  String get businessAmount;

  /// No description provided for @businessReceivedQuantityNow.
  ///
  /// In fr, this message translates to:
  /// **'Quantité reçue maintenant'**
  String get businessReceivedQuantityNow;

  /// No description provided for @businessReceivedQuantity.
  ///
  /// In fr, this message translates to:
  /// **'Quantité reçue'**
  String get businessReceivedQuantity;

  /// No description provided for @businessTransferItem.
  ///
  /// In fr, this message translates to:
  /// **'Article de transfert'**
  String get businessTransferItem;

  /// No description provided for @businessInventoryScope.
  ///
  /// In fr, this message translates to:
  /// **'Périmètre de l\'inventaire'**
  String get businessInventoryScope;

  /// No description provided for @businessPartialInventoryLabel.
  ///
  /// In fr, this message translates to:
  /// **'Inventaire partiel'**
  String get businessPartialInventoryLabel;

  /// No description provided for @businessInventoryReason.
  ///
  /// In fr, this message translates to:
  /// **'Motif de l\'inventaire'**
  String get businessInventoryReason;

  /// No description provided for @businessCountedQuantity.
  ///
  /// In fr, this message translates to:
  /// **'Quantité comptée'**
  String get businessCountedQuantity;

  /// No description provided for @businessAdjustmentType.
  ///
  /// In fr, this message translates to:
  /// **'Type d\'ajustement'**
  String get businessAdjustmentType;

  /// No description provided for @businessEditMetadata.
  ///
  /// In fr, this message translates to:
  /// **'Modifier les métadonnées'**
  String get businessEditMetadata;

  /// No description provided for @businessSearchByNamePhoneCode.
  ///
  /// In fr, this message translates to:
  /// **'Rechercher par nom, téléphone ou code'**
  String get businessSearchByNamePhoneCode;

  /// No description provided for @businessLocalSummaryNote.
  ///
  /// In fr, this message translates to:
  /// **'Résumé indicatif des données de l\'appareil. Il ne remplace pas les rapports comptables officiels.'**
  String get businessLocalSummaryNote;

  /// No description provided for @businessNewTransfer.
  ///
  /// In fr, this message translates to:
  /// **'Nouveau transfert de stock'**
  String get businessNewTransfer;

  /// No description provided for @businessStartStockInventory.
  ///
  /// In fr, this message translates to:
  /// **'Démarrer un inventaire de stock'**
  String get businessStartStockInventory;

  /// No description provided for @businessPurchase.
  ///
  /// In fr, this message translates to:
  /// **'Achat'**
  String get businessPurchase;

  /// No description provided for @businessPurchaseItem.
  ///
  /// In fr, this message translates to:
  /// **'Article d\'achat'**
  String get businessPurchaseItem;

  /// No description provided for @businessCard.
  ///
  /// In fr, this message translates to:
  /// **'Carte'**
  String get businessCard;

  /// No description provided for @businessPaymentTitle.
  ///
  /// In fr, this message translates to:
  /// **'Paiement {entity}'**
  String businessPaymentTitle(String entity);

  /// No description provided for @businessPaymentAccountInvalid.
  ///
  /// In fr, this message translates to:
  /// **'Le compte de paiement n\'est plus un compte caisse ou banque valide.'**
  String get businessPaymentAccountInvalid;

  /// No description provided for @businessCollectionAccountInvalid.
  ///
  /// In fr, this message translates to:
  /// **'Le compte d\'encaissement n\'est plus un compte caisse ou banque valide.'**
  String get businessCollectionAccountInvalid;

  /// No description provided for @businessRevenueSourceOptional.
  ///
  /// In fr, this message translates to:
  /// **'Source de revenu (facultatif)'**
  String get businessRevenueSourceOptional;

  /// No description provided for @businessNotSpecified.
  ///
  /// In fr, this message translates to:
  /// **'non spécifié'**
  String get businessNotSpecified;

  /// No description provided for @businessConflictDiscovered.
  ///
  /// In fr, this message translates to:
  /// **'Conflit découvert ({code}) ; '**
  String businessConflictDiscovered(String code);

  /// No description provided for @businessFinalRefusal.
  ///
  /// In fr, this message translates to:
  /// **'Refus définitif ({code}) ; '**
  String businessFinalRefusal(String code);

  /// No description provided for @businessAttempts.
  ///
  /// In fr, this message translates to:
  /// **'tentatives {count}'**
  String businessAttempts(String count);

  /// No description provided for @businessUnitConversionDisplay.
  ///
  /// In fr, this message translates to:
  /// **'Conversion : {factor} · Prix de vente : {salePrice} · Prix d\'achat : {purchasePrice}'**
  String businessUnitConversionDisplay(
    String factor,
    String salePrice,
    String purchasePrice,
  );

  /// No description provided for @businessPriceChangeSentAsOperation.
  ///
  /// In fr, this message translates to:
  /// **'La modification est envoyée comme opération indépendante avec vérification du prix précédent ; '**
  String get businessPriceChangeSentAsOperation;

  /// No description provided for @businessConflictHandlingNote.
  ///
  /// In fr, this message translates to:
  /// **'Cela ne signifie pas les accepter ou les résoudre. L\'acceptation d\'une opération Outbox n\'équivaut pas à un ACK des événements Pull. Aucune acceptation automatique des conflits monétaires ou de stock ; '**
  String get businessConflictHandlingNote;

  /// No description provided for @businessUnitsAndPricesPending.
  ///
  /// In fr, this message translates to:
  /// **'Les modifications d\'unités et de prix s\'appliquent après la synchronisation.'**
  String get businessUnitsAndPricesPending;

  /// No description provided for @businessBasePriceSavedAsOperation.
  ///
  /// In fr, this message translates to:
  /// **'Le prix de vente de base est enregistré comme opération indépendante après la création du produit ; '**
  String get businessBasePriceSavedAsOperation;

  /// No description provided for @businessCode.
  ///
  /// In fr, this message translates to:
  /// **'Code'**
  String get businessCode;

  /// No description provided for @businessAccountStatement.
  ///
  /// In fr, this message translates to:
  /// **'Relevé de compte {type} — {name}'**
  String businessAccountStatement(String type, String name);

  /// No description provided for @syncResultSummary.
  ///
  /// In fr, this message translates to:
  /// **'Opérations envoyées : {synced} · échouées : {failed} · conflits enregistrés : {conflicted} · en attente : {pending} · événements reçus : {pulled}'**
  String syncResultSummary(
    int synced,
    int failed,
    int conflicted,
    int pending,
    int pulled,
  );

  /// No description provided for @businessRemainingAmount.
  ///
  /// In fr, this message translates to:
  /// **'Restant {amount}'**
  String businessRemainingAmount(String amount);

  /// No description provided for @businessCountTitle.
  ///
  /// In fr, this message translates to:
  /// **'Comptage {name}'**
  String businessCountTitle(String name);

  /// No description provided for @businessProductCardSubtitle.
  ///
  /// In fr, this message translates to:
  /// **'Code-barres : {barcode} · Catégorie : {category}\nPrix : {price} · Stock : {quantity}'**
  String businessProductCardSubtitle(
    String barcode,
    String category,
    String price,
    String quantity,
  );

  /// No description provided for @businessStockLocationSubtitle.
  ///
  /// In fr, this message translates to:
  /// **'Emplacement : {location} · Disponible : {available} · Réservé : {reserved}'**
  String businessStockLocationSubtitle(
    String location,
    String available,
    String reserved,
  );

  /// No description provided for @businessAlertSubtitle.
  ///
  /// In fr, this message translates to:
  /// **'{type} · Quantité {quantity} · Seuil {threshold}'**
  String businessAlertSubtitle(String type, String quantity, String threshold);

  /// No description provided for @businessReferenceLabel.
  ///
  /// In fr, this message translates to:
  /// **'Référence : {reference}'**
  String businessReferenceLabel(String reference);

  /// No description provided for @businessBalanceLabel.
  ///
  /// In fr, this message translates to:
  /// **'Solde : {balance}'**
  String businessBalanceLabel(String balance);

  /// No description provided for @businessBalanceEmpty.
  ///
  /// In fr, this message translates to:
  /// **'Solde : —'**
  String get businessBalanceEmpty;

  /// No description provided for @businessCustomerSubtitle.
  ///
  /// In fr, this message translates to:
  /// **'Téléphone : {phone} · Dette : {debt} · Solde créditeur : {credit}'**
  String businessCustomerSubtitle(String phone, String debt, String credit);

  /// No description provided for @businessPurchaseSummary.
  ///
  /// In fr, this message translates to:
  /// **'Fournisseur : {supplier} · Total : {total} · Restant : {remaining} · Statut : {status}'**
  String businessPurchaseSummary(
    String supplier,
    String total,
    String remaining,
    String status,
  );

  /// No description provided for @businessPurchaseLineSummary.
  ///
  /// In fr, this message translates to:
  /// **'Requis : {required} · Accepté : {accepted} · Rejeté : {rejected} · Clôturé : {closed}'**
  String businessPurchaseLineSummary(
    String required,
    String accepted,
    String rejected,
    String closed,
  );

  /// No description provided for @businessReceiptsTitle.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrements de réception : {count}'**
  String businessReceiptsTitle(String count);

  /// No description provided for @businessReceiptSummary.
  ///
  /// In fr, this message translates to:
  /// **'Quantité acceptée : {accepted} · Rejetée : {rejected}'**
  String businessReceiptSummary(String accepted, String rejected);

  /// No description provided for @businessClosuresTitle.
  ///
  /// In fr, this message translates to:
  /// **'Clôtures du restant : {count}'**
  String businessClosuresTitle(String count);

  /// No description provided for @businessAmendmentsTitle.
  ///
  /// In fr, this message translates to:
  /// **'Modifications documentées : {count}'**
  String businessAmendmentsTitle(String count);

  /// No description provided for @businessPurchaseReturnsTitle.
  ///
  /// In fr, this message translates to:
  /// **'Retours d\'achats : {count}'**
  String businessPurchaseReturnsTitle(String count);

  /// No description provided for @businessReturnsTotal.
  ///
  /// In fr, this message translates to:
  /// **'Valeur totale des retours enregistrés : {total}'**
  String businessReturnsTotal(String total);

  /// No description provided for @businessSupplierSubtitle.
  ///
  /// In fr, this message translates to:
  /// **'Téléphone : {phone} · Dette : {debt}'**
  String businessSupplierSubtitle(String phone, String debt);

  /// No description provided for @businessSummaryExpenses.
  ///
  /// In fr, this message translates to:
  /// **'Dépenses'**
  String get businessSummaryExpenses;

  /// No description provided for @businessSummaryOtherRevenue.
  ///
  /// In fr, this message translates to:
  /// **'Autres revenus'**
  String get businessSummaryOtherRevenue;

  /// No description provided for @businessSummarySales.
  ///
  /// In fr, this message translates to:
  /// **'Ventes'**
  String get businessSummarySales;

  /// No description provided for @businessSummarySalesReturns.
  ///
  /// In fr, this message translates to:
  /// **'Retours de vente'**
  String get businessSummarySalesReturns;

  /// No description provided for @businessSummaryPurchases.
  ///
  /// In fr, this message translates to:
  /// **'Achats'**
  String get businessSummaryPurchases;

  /// No description provided for @salesDate.
  ///
  /// In fr, this message translates to:
  /// **'Date'**
  String get salesDate;

  /// No description provided for @sellerLocalProductsCount.
  ///
  /// In fr, this message translates to:
  /// **'Produits locaux : {count}'**
  String sellerLocalProductsCount(Object count);

  /// No description provided for @sellerPendingInvoicesCount.
  ///
  /// In fr, this message translates to:
  /// **'Factures en attente : {count}'**
  String sellerPendingInvoicesCount(Object count);

  /// No description provided for @sellerNoLocalCatalog.
  ///
  /// In fr, this message translates to:
  /// **'Pas de catalogue local. Connectez-vous et synchronisez d\'abord.'**
  String get sellerNoLocalCatalog;

  /// No description provided for @sellerSelectProductAndUnit.
  ///
  /// In fr, this message translates to:
  /// **'Sélectionnez un article et une unité.'**
  String get sellerSelectProductAndUnit;

  /// No description provided for @sellerScanBarcodeFirst.
  ///
  /// In fr, this message translates to:
  /// **'Scannez ou saisissez d\'abord le code-barres.'**
  String get sellerScanBarcodeFirst;

  /// No description provided for @sellerApprovedPrice.
  ///
  /// In fr, this message translates to:
  /// **'Prix de vente approuvé : {price} DA'**
  String sellerApprovedPrice(Object price);

  /// No description provided for @sellerTotalAmount.
  ///
  /// In fr, this message translates to:
  /// **'Total du panier : {amount} DA'**
  String sellerTotalAmount(Object amount);

  /// No description provided for @sellerCustomerCreditLabel.
  ///
  /// In fr, this message translates to:
  /// **'Client (requis pour vente à crédit)'**
  String get sellerCustomerCreditLabel;

  /// No description provided for @sellerRegisterReturn.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrer un retour de vente'**
  String get sellerRegisterReturn;

  /// No description provided for @sellerAvailableInvoicesCount.
  ///
  /// In fr, this message translates to:
  /// **'Factures de vente disponibles localement : {count}'**
  String sellerAvailableInvoicesCount(Object count);

  /// No description provided for @sellerOriginalInvoice.
  ///
  /// In fr, this message translates to:
  /// **'Facture originale'**
  String get sellerOriginalInvoice;

  /// No description provided for @sellerSettlementNote.
  ///
  /// In fr, this message translates to:
  /// **'Engagement du magasin — réglé en espèces par le propriétaire une fois'**
  String get sellerSettlementNote;

  /// No description provided for @sellerSettlementType.
  ///
  /// In fr, this message translates to:
  /// **'Règlement du retour'**
  String get sellerSettlementType;

  /// No description provided for @sellerDiscountThenCash.
  ///
  /// In fr, this message translates to:
  /// **'Déduire la dette puis rembourser le reste en espèces'**
  String get sellerDiscountThenCash;

  /// No description provided for @sellerInvoiceLine.
  ///
  /// In fr, this message translates to:
  /// **'Ligne de facture'**
  String get sellerInvoiceLine;

  /// No description provided for @sellerRemainingQty.
  ///
  /// In fr, this message translates to:
  /// **'{name} · Restant {remaining}'**
  String sellerRemainingQty(Object name, Object remaining);

  /// No description provided for @sellerGoodCondition.
  ///
  /// In fr, this message translates to:
  /// **'Bon état'**
  String get sellerGoodCondition;

  /// No description provided for @sellerDefective.
  ///
  /// In fr, this message translates to:
  /// **'Défectueuse'**
  String get sellerDefective;

  /// No description provided for @sellerUnusable.
  ///
  /// In fr, this message translates to:
  /// **'Non vendable'**
  String get sellerUnusable;

  /// No description provided for @businessSyncNotice.
  ///
  /// In fr, this message translates to:
  /// **'Les modifications sont enregistrées sur l\'appareil et seront envoyées lors de la synchronisation.'**
  String get businessSyncNotice;

  /// No description provided for @businessPriceDialogNote.
  ///
  /// In fr, this message translates to:
  /// **'Le nouveau prix s\'applique après la synchronisation. Les prix des unités personnalisées ne changent pas.'**
  String get businessPriceDialogNote;

  /// No description provided for @businessProductPriceNote.
  ///
  /// In fr, this message translates to:
  /// **'Le prix de vente de base s\'applique après la synchronisation. Les prix des unités personnalisées ne changent pas.'**
  String get businessProductPriceNote;

  /// No description provided for @businessStock.
  ///
  /// In fr, this message translates to:
  /// **'Stock'**
  String get businessStock;

  /// No description provided for @businessOperationConflict.
  ///
  /// In fr, this message translates to:
  /// **'À vérifier avant l\'envoi.'**
  String get businessOperationConflict;

  /// No description provided for @businessOperationFailed.
  ///
  /// In fr, this message translates to:
  /// **'L\'envoi a échoué. Corrigez les données puis réessayez.'**
  String get businessOperationFailed;

  /// No description provided for @businessOperationPending.
  ///
  /// In fr, this message translates to:
  /// **'En attente d\'envoi.'**
  String get businessOperationPending;

  /// No description provided for @businessOperationOther.
  ///
  /// In fr, this message translates to:
  /// **'Opération en attente'**
  String get businessOperationOther;

  /// No description provided for @businessOperationProductCreate.
  ///
  /// In fr, this message translates to:
  /// **'Création de produit'**
  String get businessOperationProductCreate;

  /// No description provided for @businessOperationProductUpdate.
  ///
  /// In fr, this message translates to:
  /// **'Modification de produit'**
  String get businessOperationProductUpdate;

  /// No description provided for @businessOperationProductPriceUpdate.
  ///
  /// In fr, this message translates to:
  /// **'Modification du prix'**
  String get businessOperationProductPriceUpdate;

  /// No description provided for @businessOperationProductUnitUpsert.
  ///
  /// In fr, this message translates to:
  /// **'Modification d\'unité'**
  String get businessOperationProductUnitUpsert;

  /// No description provided for @businessOperationSupplierCreate.
  ///
  /// In fr, this message translates to:
  /// **'Ajout d\'un fournisseur'**
  String get businessOperationSupplierCreate;

  /// No description provided for @businessOperationSupplierUpdate.
  ///
  /// In fr, this message translates to:
  /// **'Modification d\'un fournisseur'**
  String get businessOperationSupplierUpdate;

  /// No description provided for @businessOperationPurchaseCreate.
  ///
  /// In fr, this message translates to:
  /// **'Nouvel achat'**
  String get businessOperationPurchaseCreate;

  /// No description provided for @businessOperationPurchaseReceipt.
  ///
  /// In fr, this message translates to:
  /// **'Réception d\'achat'**
  String get businessOperationPurchaseReceipt;

  /// No description provided for @businessOperationPurchaseReturn.
  ///
  /// In fr, this message translates to:
  /// **'Retour d\'achat'**
  String get businessOperationPurchaseReturn;

  /// No description provided for @businessOperationPurchaseAmendment.
  ///
  /// In fr, this message translates to:
  /// **'Modification d\'achat'**
  String get businessOperationPurchaseAmendment;

  /// No description provided for @businessOperationPurchaseCloseRemaining.
  ///
  /// In fr, this message translates to:
  /// **'Clôture du reste d\'achat'**
  String get businessOperationPurchaseCloseRemaining;

  /// No description provided for @businessOperationSupplierPayment.
  ///
  /// In fr, this message translates to:
  /// **'Paiement fournisseur'**
  String get businessOperationSupplierPayment;

  /// No description provided for @businessOperationCustomerCreate.
  ///
  /// In fr, this message translates to:
  /// **'Ajout d\'un client'**
  String get businessOperationCustomerCreate;

  /// No description provided for @businessOperationCustomerUpdate.
  ///
  /// In fr, this message translates to:
  /// **'Modification d\'un client'**
  String get businessOperationCustomerUpdate;

  /// No description provided for @businessOperationCustomerPayment.
  ///
  /// In fr, this message translates to:
  /// **'Paiement client'**
  String get businessOperationCustomerPayment;

  /// No description provided for @businessOperationCustomerReturnSettlement.
  ///
  /// In fr, this message translates to:
  /// **'Règlement d\'un retour'**
  String get businessOperationCustomerReturnSettlement;

  /// No description provided for @businessOperationExpenseCreate.
  ///
  /// In fr, this message translates to:
  /// **'Nouvelle dépense'**
  String get businessOperationExpenseCreate;

  /// No description provided for @businessOperationRevenueCreate.
  ///
  /// In fr, this message translates to:
  /// **'Nouveau revenu'**
  String get businessOperationRevenueCreate;

  /// No description provided for @businessOperationStockAdjustment.
  ///
  /// In fr, this message translates to:
  /// **'Ajustement de stock'**
  String get businessOperationStockAdjustment;

  /// No description provided for @businessOperationStockTransferCreate.
  ///
  /// In fr, this message translates to:
  /// **'Création de transfert'**
  String get businessOperationStockTransferCreate;

  /// No description provided for @businessOperationStockTransferSend.
  ///
  /// In fr, this message translates to:
  /// **'Envoi de transfert'**
  String get businessOperationStockTransferSend;

  /// No description provided for @businessOperationStockTransferReceive.
  ///
  /// In fr, this message translates to:
  /// **'Réception de transfert'**
  String get businessOperationStockTransferReceive;

  /// No description provided for @businessOperationStockTransferCancel.
  ///
  /// In fr, this message translates to:
  /// **'Annulation de transfert'**
  String get businessOperationStockTransferCancel;

  /// No description provided for @businessOperationInventoryCountCreate.
  ///
  /// In fr, this message translates to:
  /// **'Démarrage d\'inventaire'**
  String get businessOperationInventoryCountCreate;

  /// No description provided for @businessOperationInventoryCountRecord.
  ///
  /// In fr, this message translates to:
  /// **'Saisie de comptage'**
  String get businessOperationInventoryCountRecord;

  /// No description provided for @businessOperationInventoryCountSubmit.
  ///
  /// In fr, this message translates to:
  /// **'Envoi d\'inventaire'**
  String get businessOperationInventoryCountSubmit;

  /// No description provided for @businessOperationInventoryCountApprove.
  ///
  /// In fr, this message translates to:
  /// **'Approbation d\'inventaire'**
  String get businessOperationInventoryCountApprove;

  /// No description provided for @businessOperationInventoryCountCancel.
  ///
  /// In fr, this message translates to:
  /// **'Annulation d\'inventaire'**
  String get businessOperationInventoryCountCancel;

  /// No description provided for @businessStatusDraft.
  ///
  /// In fr, this message translates to:
  /// **'Brouillon'**
  String get businessStatusDraft;

  /// No description provided for @businessStatusInTransit.
  ///
  /// In fr, this message translates to:
  /// **'En transit'**
  String get businessStatusInTransit;

  /// No description provided for @businessStatusPartiallyReceived.
  ///
  /// In fr, this message translates to:
  /// **'Partiellement reçu'**
  String get businessStatusPartiallyReceived;

  /// No description provided for @businessStatusReceived.
  ///
  /// In fr, this message translates to:
  /// **'Reçu'**
  String get businessStatusReceived;

  /// No description provided for @businessStatusClosed.
  ///
  /// In fr, this message translates to:
  /// **'Clôturé'**
  String get businessStatusClosed;

  /// No description provided for @businessStatusCancelled.
  ///
  /// In fr, this message translates to:
  /// **'Annulé'**
  String get businessStatusCancelled;

  /// No description provided for @businessStatusDeleted.
  ///
  /// In fr, this message translates to:
  /// **'Supprimé'**
  String get businessStatusDeleted;

  /// No description provided for @businessStatusCounting.
  ///
  /// In fr, this message translates to:
  /// **'Comptage en cours'**
  String get businessStatusCounting;

  /// No description provided for @businessStatusSubmitted.
  ///
  /// In fr, this message translates to:
  /// **'Soumis'**
  String get businessStatusSubmitted;

  /// No description provided for @businessStatusApproved.
  ///
  /// In fr, this message translates to:
  /// **'Approuvé'**
  String get businessStatusApproved;

  /// No description provided for @businessStatusPaid.
  ///
  /// In fr, this message translates to:
  /// **'Payé'**
  String get businessStatusPaid;

  /// No description provided for @businessStatusPartial.
  ///
  /// In fr, this message translates to:
  /// **'Partiel'**
  String get businessStatusPartial;

  /// No description provided for @businessStatusCredit.
  ///
  /// In fr, this message translates to:
  /// **'Crédit'**
  String get businessStatusCredit;

  /// No description provided for @businessStatusUnpaid.
  ///
  /// In fr, this message translates to:
  /// **'Non payé'**
  String get businessStatusUnpaid;

  /// No description provided for @businessStatusRefunded.
  ///
  /// In fr, this message translates to:
  /// **'Remboursé'**
  String get businessStatusRefunded;

  /// No description provided for @businessAlertLowStock.
  ///
  /// In fr, this message translates to:
  /// **'Stock bas'**
  String get businessAlertLowStock;

  /// No description provided for @businessCountModeFull.
  ///
  /// In fr, this message translates to:
  /// **'Complet'**
  String get businessCountModeFull;

  /// No description provided for @businessCountModePartial.
  ///
  /// In fr, this message translates to:
  /// **'Partiel'**
  String get businessCountModePartial;

  /// No description provided for @businessEntryTypeSale.
  ///
  /// In fr, this message translates to:
  /// **'Vente'**
  String get businessEntryTypeSale;

  /// No description provided for @businessEntryTypeInvoice.
  ///
  /// In fr, this message translates to:
  /// **'Facture'**
  String get businessEntryTypeInvoice;

  /// No description provided for @businessEntryTypePayment.
  ///
  /// In fr, this message translates to:
  /// **'Paiement'**
  String get businessEntryTypePayment;

  /// No description provided for @businessEntryTypePurchase.
  ///
  /// In fr, this message translates to:
  /// **'Achat'**
  String get businessEntryTypePurchase;

  /// No description provided for @businessEntryTypeReturn.
  ///
  /// In fr, this message translates to:
  /// **'Retour'**
  String get businessEntryTypeReturn;

  /// No description provided for @currencySymbol.
  ///
  /// In fr, this message translates to:
  /// **'DA'**
  String get currencySymbol;

  /// No description provided for @salesRefundCredit.
  ///
  /// In fr, this message translates to:
  /// **'Crédit client'**
  String get salesRefundCredit;

  /// No description provided for @salesRefundOwnerSettlement.
  ///
  /// In fr, this message translates to:
  /// **'Règlement par le propriétaire'**
  String get salesRefundOwnerSettlement;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['ar', 'fr'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return AppLocalizationsAr();
    case 'fr':
      return AppLocalizationsFr();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
