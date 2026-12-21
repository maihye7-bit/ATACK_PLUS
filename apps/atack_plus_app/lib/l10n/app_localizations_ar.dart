// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Arabic (`ar`).
class AppLocalizationsAr extends AppLocalizations {
  AppLocalizationsAr([String locale = 'ar']) : super(locale);

  @override
  String get appTitle => 'ATACK PLUS';

  @override
  String get close => 'إغلاق';

  @override
  String get languageMenuLabel => 'اللغة';

  @override
  String get languagePickerTitle => 'لغة الواجهة';

  @override
  String get languageOptionSystem => 'اتباع لغة الجهاز';

  @override
  String get languageOptionFrench => 'Français';

  @override
  String get languageOptionArabic => 'العربية';

  @override
  String get languageChangeConfirmed => 'تم تغيير لغة الواجهة.';

  @override
  String get languageSaveError => 'تعذر حفظ اختيار اللغة. حاول مرة أخرى.';

  @override
  String get syncCompleted => 'اكتملت المزامنة';

  @override
  String get syncSessionExpired =>
      'انتهت صلاحية الجلسة أو اعتماد الجهاز. سجّل الدخول مجدداً واطلب من المالك إعادة الربط';

  @override
  String get syncServerFailed =>
      'تعذرت المزامنة من الخادم. بقيت العمليات المحلية محفوظة لإعادة المحاولة.';

  @override
  String get syncNoConnection =>
      'لا يوجد اتصال. بقيت العمليات المحلية في قائمة الانتظار.';

  @override
  String get syncTimeout =>
      'انتهت مهلة الاتصال. بقيت العمليات المحلية في قائمة الانتظار.';

  @override
  String get syncUnexpectedError =>
      'حدث خطأ غير متوقع أثناء المزامنة. راجع سجل التشخيص.';

  @override
  String get sellerAccountTitle => 'حساب البائع';

  @override
  String get logout => 'تسجيل الخروج';

  @override
  String get deviceCredentialReadError =>
      'تعذر قراءة بيانات اعتماد الجهاز الآمنة.';

  @override
  String get sellerDeviceNotApproved => 'الجهاز غير معتمد للمزامنة.';

  @override
  String get sellerDeviceApproved => 'الجهاز معتمد للمزامنة.';

  @override
  String get sellerDeviceApprovalHint =>
      'اطلب من مالك المتجر اعتماد هذا الجهاز، ثم حدّث الحالة.';

  @override
  String greetingName(String name) {
    return 'مرحباً، $name';
  }

  @override
  String get syncing => 'جارٍ المزامنة...';

  @override
  String get syncNow => 'مزامنة الآن';

  @override
  String get salesReturnsTitle => 'المبيعات والمرتجعات';

  @override
  String sellerSyncSummary(int synced, int conflicts, int pending, int pulled) {
    return 'عمليات أُرسلت: $synced · تعارضات: $conflicts · قيد الانتظار: $pending · أحداث مستلمة: $pulled';
  }

  @override
  String get configErrorInvalidUrl => 'عنوان Supabase غير صالح.';

  @override
  String get configErrorMissingKey => 'مفتاح Supabase مفقود.';

  @override
  String get configErrorMissingAuth => 'خدمة المصادقة غير مهيأة.';

  @override
  String get configErrorMissingDatabase => 'قاعدة البيانات المحلية غير مهيأة.';

  @override
  String get configRequiredTitle => 'التكوين مطلوب';

  @override
  String get configRequiredHint =>
      'اضبط متغيرات البيئة SUPABASE_URL و SUPABASE_PUBLISHABLE_KEY ثم أعد التشغيل.';

  @override
  String get sessionCheckError => 'تعذر التحقق من الجلسة.';

  @override
  String get retry => 'إعادة المحاولة';

  @override
  String get loginTitleOwner => 'دخول مالك المتجر';

  @override
  String get loginTitleSeller => 'دخول البائع';

  @override
  String get loginSegmentSeller => 'بائع';

  @override
  String get loginSegmentOwner => 'مالك';

  @override
  String get loginEmailLabel => 'البريد الإلكتروني';

  @override
  String get loginEmailHint => 'name@example.com';

  @override
  String get loginEmailInvalid => 'أدخل بريداً إلكترونياً صالحاً';

  @override
  String get loginPhoneLabel => 'رقم الهاتف';

  @override
  String get loginPhoneHint => 'مثال: 0550123456';

  @override
  String get loginPhoneInvalid => 'تحقق من صيغة رقم الهاتف';

  @override
  String get loginPasswordLabel => 'كلمة المرور';

  @override
  String get loginPasswordHint => 'أدخل كلمة المرور';

  @override
  String get loginPasswordRequired => 'أدخل كلمة المرور';

  @override
  String get loginPasswordShow => 'إظهار كلمة المرور';

  @override
  String get loginPasswordHide => 'إخفاء كلمة المرور';

  @override
  String get loginSubmit => 'تسجيل الدخول';

  @override
  String get loginFooter =>
      'الدخول متاح للمالك الذي أُنشئ إدارياً ولحسابات البائعين التي ينشئها المالك.';

  @override
  String get loginConnectionError =>
      'تعذر الاتصال بخدمة الحسابات. تحقق من الاتصال ثم أعد المحاولة.';

  @override
  String get brandSubtitle => 'إدارة تجارة الجملة والمواد المنزلية';

  @override
  String get brandPanelText =>
      'منصة واحدة لإدارة البيع بالجملة والمخزون والمبيعات.';

  @override
  String get syncCompletedNoPendingNoConflict =>
      'اكتملت المزامنة دون عمليات معلقة أو تعارضات.';

  @override
  String get syncError1Conflict =>
      'انتهت المزامنة مع 1 عمليات مرفوضة تحتاج إلى تصحيح.';

  @override
  String get syncError2Conflicts =>
      'انتهت المزامنة مع 2 تعارضات تحتاج إلى مراجعة.';

  @override
  String get syncPending3 => 'انتهت دورة المزامنة وبقيت 3 عمليات قيد الانتظار.';

  @override
  String get syncDiagnostics => 'تشخيص مراحل المزامنة';

  @override
  String get syncSyncedOperations => 'عمليات أُرسلت:';

  @override
  String get syncConflicts => 'تعارضات';

  @override
  String get syncPending => 'قريباً';

  @override
  String get completed => 'مكتملة';

  @override
  String get completed_with_attention => 'مكتملة مع عناصر تحتاج متابعة';

  @override
  String get failed => 'فاشلة';

  @override
  String get skipped => 'تم تجاوزها';

  @override
  String get pending => 'قيد الانتظار';

  @override
  String get syncedOperations => 'عمليات أُرسلت:';

  @override
  String get conflictedOperations => 'تعارضات';

  @override
  String get pendingOperations => 'قيد الانتظار';

  @override
  String get pulledEvents => 'أحداث مستلمة:';

  @override
  String get settingsNotAvailable => 'لا توجد إعدادات عامة متاحة بعد';

  @override
  String get backupNotAvailable => 'النسخ الاحتياطي غير متاح بعد.';

  @override
  String get noSettings => 'لا توجد إعدادات عامة متاحة بعد.';

  @override
  String get deviceNotApproved => 'الجهاز غير معتمد للمزامنة';

  @override
  String get deviceApproved => 'الجهاز معتمد للمزامنة';

  @override
  String helloName(String name) {
    return 'مرحباً، $name';
  }

  @override
  String get ownerDashboard => 'لوحة المالك';

  @override
  String ownerDashboardName(String name) {
    return 'لوحة المالك · $name';
  }

  @override
  String get menuSales => 'المبيعات';

  @override
  String get menuProducts => 'المنتجات';

  @override
  String get menuInventory => 'المخزون';

  @override
  String get menuCustomers => 'العملاء';

  @override
  String get menuPurchases => 'المشتريات';

  @override
  String get menuFinance => 'المالية';

  @override
  String get menuReports => 'التقارير';

  @override
  String get menuSellers => 'إدارة البائعين';

  @override
  String get sectionLabel => 'الأقسام';

  @override
  String get reportsTitle => 'التقارير المحاسبية';

  @override
  String get appVersion => 'الإصدار 1.0.0 (1)';

  @override
  String get appDescription => 'إدارة المبيعات والمخزون والمحاسبة.';

  @override
  String get ownerSectionSales => 'المبيعات والفواتير';

  @override
  String get ownerSectionProducts => 'المنتجات';

  @override
  String get ownerSectionInventory => 'المخزون والمستودعات';

  @override
  String get ownerSectionCustomers => 'العملاء والديون';

  @override
  String get ownerSectionPurchases => 'المشتريات والموردون';

  @override
  String get ownerSectionFinance => 'المصروفات والإيرادات';

  @override
  String get ownerSectionReports => 'التقارير المحاسبية';

  @override
  String get ownerSectionSellers => 'إدارة البائعين والأجهزة';

  @override
  String get menuLanguage => 'اللغة';

  @override
  String get menuAppInfo => 'معلومات التطبيق';

  @override
  String get menuBackup => 'النسخ الاحتياطي';

  @override
  String get menuSettings => 'الإعدادات';

  @override
  String get syncStatusCompleted => 'مكتملة';

  @override
  String get syncStatusFailed => 'فاشلة';

  @override
  String get syncStatusSkipped => 'تم تجاوزها';

  @override
  String get syncStatusPending => 'قيد الانتظار';

  @override
  String get syncStatusCompletedAttention => 'مكتملة مع عناصر تحتاج متابعة';

  @override
  String syncErrorOperationsRefused(int count) {
    return 'انتهت المزامنة مع $count عمليات مرفوضة تحتاج إلى تصحيح.';
  }

  @override
  String syncErrorConflicts(int count) {
    return 'انتهت المزامنة مع $count تعارضات تحتاج إلى مراجعة.';
  }

  @override
  String syncPendingOperations(int count) {
    return 'انتهت دورة المزامنة وبقيت $count عمليات قيد الانتظار.';
  }

  @override
  String get syncInProgress => 'جارٍ المزامنة...';

  @override
  String get ownerDashboardTitle => 'لوحة المالك';

  @override
  String get actionSync => 'مزامنة الآن';

  @override
  String get actionLogout => 'تسجيل الخروج';

  @override
  String get actionClose => 'إغلاق';

  @override
  String get actionRetry => 'إعادة المحاولة';

  @override
  String get actionConfirm => 'تأكيد';

  @override
  String get actionCancel => 'إلغاء';

  @override
  String get dialogTitleConfirmSettlement => 'تأكيد صرف المرتجع';

  @override
  String dialogContentSettlement(String amount, String number) {
    return 'سيُصرف مبلغ $amount نقداً للمرتجع $number. لا يمكن صرف هذا الالتزام مرة أخرى';
  }

  @override
  String get dialogTitleSyncError => 'تعذر المزامنة';

  @override
  String get dialogContentSyncError =>
      'تعذر التواصل مع الخادم. بقيت العمليات المحلية محفوظة لإعادة المحاولة';

  @override
  String get menuDevicesSync => 'إدارة الأجهزة والمزامنة';

  @override
  String get menuSellersPermissions => 'إدارة البائعين والصلاحيات';

  @override
  String get workingNow => 'يعمل الآن';

  @override
  String get deferredNotAvailable => 'مؤجل — غير متاح بعد';

  @override
  String get sellerManagementTitle => 'إدارة البائعين';

  @override
  String get sellerManagementSubtitle =>
      'إنشاء حسابات البائعين وربط أجهزة العمل. لا تُرسل كلمات المرور المؤقتة عبر SMS.';

  @override
  String get sellerNameLabel => 'اسم البائع';

  @override
  String get sellerPhoneLabel => 'رقم الهاتف';

  @override
  String get sellerPhoneFormatHint => '0550123456 أو +213...';

  @override
  String get sellerNameLength => 'أدخل اسماً من حرفين إلى 160 حرفاً.';

  @override
  String get sellerSavePassword =>
      'احفظها وسلّمها للبائع بأمان. لا تُرسل عبر SMS.';

  @override
  String get sellerPasswordRecovery => 'استعادة كلمة المرور';

  @override
  String get sellerCreateAccount => 'إنشاء حساب';

  @override
  String get sellerCreateAccountBtn => 'إنشاء حساب بائع';

  @override
  String get sellerRetryRequest => 'إعادة محاولة استرجاع الطلب';

  @override
  String get sellerCancel => 'إلغاء';

  @override
  String get sellerUnknownError =>
      'تعذر إنشاء الحساب من الخادم. أعد المحاولة بعد التحقق من الاتصال.';

  @override
  String get sellerPersistError =>
      'تعذر إنشاء الحساب. احتفظ بالبيانات وأعد المحاولة.';

  @override
  String get sellerLoadRequestError =>
      'تعذر استرجاع طلب إنشاء سابق. لن يبدأ طلب جديد حتى يُقرأ الطلب بأمان.';

  @override
  String get sellerPhoneVerifyError =>
      'تعذر التحقق من هوية الهاتف؛ لم يتم تغيير الحساب الموجود.';

  @override
  String get sellerLoadReturnsError =>
      'تعذر تحميل التزامات المرتجعات. تحقق من الاتصال والصلاحيات.';

  @override
  String get sellerLoadSellersError =>
      'تعذر تحميل قائمة البائعين. تحقق من الاتصال والصلاحيات.';

  @override
  String get sellerDeleteRecordError =>
      'تعذر حذف سجل الطلب الآمن؛ سيبقى قابلاً للاستعادة للمالك نفسه.';

  @override
  String get sellerSaveLoadError =>
      'تعذر حفظ أو استرجاع طلب إنشاء البائع بأمان. لم يبدأ طلب جديد دون حفظه.';

  @override
  String get sellerSyncError =>
      'تعذر ربط الجهاز. تحقق من صلاحية sync.manage والاتصال.';

  @override
  String sellerRefundError(Object message) {
    return 'تعذر صرف المرتجع: $message';
  }

  @override
  String get sellerConfirmSettlement => 'تأكيد الصرف';

  @override
  String get sellerRefundNoPending => 'لا توجد التزامات مرتجعات معلقة.';

  @override
  String get sellerRefundNoSellers => 'لا توجد حسابات بائعين حتى الآن.';

  @override
  String get sellerRefundCannotReimburse =>
      'لا يمكن صرف هذا الالتزام مرة أخرى.';

  @override
  String get sellerServerDidNotConfirm =>
      'لم يؤكد الخادم صرف المرتجع؛ راجع الحالة قبل المحاولة مجدداً.';

  @override
  String get sellerSyncPending =>
      'exist request non complet. ستعاد محاولة الطلب نفسه لاسترجاع النتيجة؛ لا يمكن تغيير بياناته الآن.';

  @override
  String get sellerCreationInProgress => 'جارٍ الإنشاء...';

  @override
  String get sellerRefundInProgress => 'جارٍ الصرف...';

  @override
  String get sellerOwner => 'مالك';

  @override
  String get sellerActive => 'نشط';

  @override
  String get sellerInactive => 'معطل';

  @override
  String get sellerThisDeviceOwner => 'هذا الجهاز مسجل لحساب المالك.';

  @override
  String get sellerOnlyOwner => 'هذه العملية متاحة لمالك المتجر فقط.';

  @override
  String sellerAccountHello(Object name) {
    return 'مرحباً $name';
  }

  @override
  String get sellerDeviceOwner => 'جهاز المالك';

  @override
  String get sellerLinkDevice => 'ربط هذا الجهاز بالبائع';

  @override
  String get sellerSellerAccounts => 'حسابات البائعين';

  @override
  String get sellerSavedPassword => 'حفظة كلمة المرور بأمان';

  @override
  String get sellerTemporaryPassword => 'كلمة المرور المؤقتة:';

  @override
  String get sellerNoPendingReturns => 'لا توجد التزامات مرتجعات معلقة.';

  @override
  String get sellerNoSellers => 'لا توجد حسابات بائعين حتى الآن.';

  @override
  String get sellerReturnAmount => 'المبلغ:';

  @override
  String sellerReturnNumber(Object returnNumber) {
    return '\$returnNumber';
  }

  @override
  String get sellerUnknownReturn => 'مرتجع غير معروف';

  @override
  String get sellerRefundCash => 'صرف نقداً';

  @override
  String get sellerConfirmRefund => 'تأكيد الصرف';

  @override
  String get sellerCannotRefundTwice => 'لا يمكن صرف هذا الالتزام مرة أخرى';

  @override
  String get sellerRefundAmountText =>
      'سيُصرف مبلغ \$amount نقداً للمرتجع \$returnNumber.';

  @override
  String get salesManagementTitle => 'إدارة المبيعات والفواتير';

  @override
  String get salesManagementSubtitle =>
      'عرض عام للمبيعات المسجلة على هذا الجهاز.';

  @override
  String get salesRetry => 'إعادة المحاولة';

  @override
  String get salesClose => 'إغلاق';

  @override
  String get salesItems => 'الأصناف';

  @override
  String get salesTotal => 'الإجمالي';

  @override
  String get salesSeller => 'البائع';

  @override
  String get salesStatus => 'الحالة';

  @override
  String get salesCustomer => 'العميل';

  @override
  String get salesInvoice => 'الفاتورة';

  @override
  String get salesQuantity => 'الكمية';

  @override
  String get salesUnitPrice => 'سعر الوحدة';

  @override
  String get salesRemaining => 'المتبقي';

  @override
  String get salesPaid => 'المدفوع';

  @override
  String get salesOwner => 'المالك';

  @override
  String get salesUnknownSeller => 'بائع غير معروف';

  @override
  String get salesUnknownProduct => 'منتج غير معروف';

  @override
  String get salesSearchPlaceholder => 'بحث برقم الفاتورة أو العميل أو البائع';

  @override
  String get salesFilterBySeller => 'تصفية حسب البائع';

  @override
  String get salesAllSellers => 'جميع البائعين';

  @override
  String get salesUpdateLocalData => 'تحديث البيانات المحلية';

  @override
  String get salesLoadSellersError =>
      'تعذر تحميل أسماء البائعين؛ تظهر معرفاتهم حتى يتوفر الاتصال.';

  @override
  String get salesReadSalesError => 'تعذر قراءة المبيعات المحلية.';

  @override
  String get salesNoMatchingInvoices =>
      'لا توجد فواتير مطابقة في البيانات المحلية.';

  @override
  String get salesNoItems => 'لا توجد تفاصيل أصناف محلية.';

  @override
  String get salesNoReturns => 'لا توجد مرتجعات مسجلة محلياً لهذه الفاتورة.';

  @override
  String get salesRelatedReturns => 'المرتجعات المرتبطة';

  @override
  String get salesSummaryByUser => 'ملخص المبيعات حسب المستخدم';

  @override
  String get salesInvoicesCount => 'عدد الفواتير المعروضة';

  @override
  String get salesTotalValue => 'إجمالي قيمة الفواتير المعروضة';

  @override
  String get salesInvoices => 'فواتير البيع';

  @override
  String get salesBeforeDiscount => 'قبل خصم المرتجعات';

  @override
  String get salesCount => 'عدد الفواتير';

  @override
  String get salesTotalLabel => 'الإجمالي';

  @override
  String get salesRemainingLabel => 'المتبقي';

  @override
  String get salesPaidLabel => 'المدفوع';

  @override
  String get sellerBusinessTitle => 'المبيعات والمرتجعات';

  @override
  String get sellerNewSale => 'بيع جديد';

  @override
  String get sellerNewInvoice => 'فاتورة بيع جديدة';

  @override
  String get sellerOfflineInvoice => 'إنشاء فاتورة بيع دون اتصال';

  @override
  String get sellerSearchProduct => 'ابحث عن المنتج أو امسح الباركود';

  @override
  String get sellerAddByBarcode => 'إضافة بالباركود';

  @override
  String get sellerAddItem => 'إضافة الصنف';

  @override
  String get sellerScanBarcode => 'امسح باركود المنتج أو أدخله أولاً.';

  @override
  String get sellerBarcodeNotFound =>
      'الباركود غير موجود في بيانات المتجر المحلية.';

  @override
  String get sellerBarcodeDuplicate =>
      'الباركود مكرر في البيانات المحلية؛ حدّث قائمة المنتجات.';

  @override
  String get sellerNoCatalog =>
      'لا يوجد كتالوج محلي. اتصل بالإنترنت ونفّذ المزامنة أولاً.';

  @override
  String get sellerNoStock =>
      'لا يوجد رصيد محلي لهذا الصنف في المستودع المحدد. نفّذ المزامنة أولاً.';

  @override
  String get sellerNoWarehouse =>
      'لا يوجد مستودع نشط متاح محلياً. نفّذ المزامنة أولاً.';

  @override
  String get sellerCatalogUnavailable =>
      'الصنف غير متاح في الكتالوج المحلي. حدّث المزامنة أولاً.';

  @override
  String get sellerUnitUnavailable =>
      'الوحدة أو السعر الأساسي غير متاح محلياً.';

  @override
  String get sellerUnitNotConfigured =>
      'وحدة البيع غير مهيأة محلياً لهذا الصنف.';

  @override
  String get sellerItemUnavailable => 'بيانات المنتج غير متاحة محلياً.';

  @override
  String get sellerStockInsufficient =>
      'المخزون المحلي المتاح غير كافٍ لهذا الصنف. حدّث المزامنة قبل تسجيل البيع.';

  @override
  String get sellerCash => 'بيع نقدي';

  @override
  String get sellerCredit => 'بيع آجل';

  @override
  String get sellerSelectCustomer => 'اختر عميلاً للبيع الآجل.';

  @override
  String get sellerTotal => 'الإجمالي';

  @override
  String get sellerPaidAmount => 'المبلغ المقبوض';

  @override
  String get sellerPaidRange => 'المبلغ المدفوع يجب أن يكون بين صفر والإجمالي.';

  @override
  String get sellerQuantity => 'الكمية';

  @override
  String get sellerQuantityPositive => 'يجب أن تكون الكمية أكبر من صفر.';

  @override
  String get sellerQuantityDecimal => 'أدخل كمية عشرية صحيحة حتى أربع منازل.';

  @override
  String get sellerAmountDecimal => 'أدخل مبلغاً عشرياً صحيحاً حتى أربع منازل.';

  @override
  String get sellerAmountRange => 'قيمة المبلغ خارج النطاق المسموح.';

  @override
  String get sellerQuantityRange => 'قيمة الكمية خارج النطاق المسموح.';

  @override
  String get sellerAtLeastOneItem => 'أضف صنفاً واحداً على الأقل.';

  @override
  String get sellerCartEmptyHint =>
      'المنتج المحدد لا يُضاف تلقائياً. استخدم + لإضافته إلى السلة.';

  @override
  String get sellerCartTotalLabel => 'إجمالي السلة';

  @override
  String get sellerSaveLocal => 'حفظ محلياً';

  @override
  String get sellerSaveInvoiceSuccess =>
      'حُفظت الفاتورة محلياً وستُرسل عند المزامنة.';

  @override
  String get sellerSaveInvoiceError =>
      'تعذر حفظ الفاتورة محلياً. تحقق من البيانات وأعد المحاولة.';

  @override
  String get sellerUpdateLocalData => 'تحديث البيانات المحلية';

  @override
  String get sellerReadCatalogError => 'تعذر قراءة الكتالوج المحلي.';

  @override
  String get sellerReadInvoicesError => 'تعذر قراءة سجل الفواتير المحلي.';

  @override
  String get sellerMatchInvoiceLineError => 'تعذر مطابقة سطر الفاتورة.';

  @override
  String get sellerReturnSelect => 'اختر الفاتورة والصنف وأدخل سبب المرتجع.';

  @override
  String get sellerReturnSelectItem => 'اختر صنفاً ووحدة بيع.';

  @override
  String get sellerReturnQty => 'كمية المرتجع';

  @override
  String get sellerReturnQtyExceeds => 'الكمية تتجاوز المتبقي غير المرتجع.';

  @override
  String get sellerReturnReason => 'سبب المرتجع';

  @override
  String get sellerReturnCondition => 'حالة البضاعة';

  @override
  String get sellerReturnGood => 'صالحة للبيع';

  @override
  String get sellerReturnDefective => 'معيبة';

  @override
  String get sellerReturnOwnerSettlement =>
      'التزام على المتجر — يسوّيه المالك نقداً مرة واحدة';

  @override
  String get sellerReturnStoreCredit => 'خصم الدين ثم صرف المتبقي نقداً';

  @override
  String get sellerReturnDeductDebt =>
      'يُخصم المرتجع من الدين أولاً، ويُسجل المتبقي رصيداً دائناً للعميل.';

  @override
  String get sellerReturnDeductThenCash =>
      'يُخصم المرتجع من الدين القائم أولاً، ويُصرف المتبقي نقداً.';

  @override
  String get sellerReturnStoreCommitment =>
      'يُسجل المبلغ التزاماً على المتجر، ولا يُصرف إلا مرة واحدة من المالك.';

  @override
  String get sellerReturnSuccess => 'حُفظ المرتجع محلياً وسيُرسل عند المزامنة.';

  @override
  String get sellerReturnProcess => 'تسجيل مرتجع مبيعات';

  @override
  String get sellerReturnSettle => 'تسوية المرتجع';

  @override
  String get sellerNoInvoices => 'لا توجد فواتير محلية. نفّذ المزامنة أولاً.';

  @override
  String get sellerNoStockAvailable =>
      'لا يوجد رصيد محلي لهذا الصنف في المستودع المحدد. نفّذ المزامنة أولاً.';

  @override
  String get sellerProduct => 'منتج';

  @override
  String get sellerSalesReturns => 'المبيعات والمرتجعات';

  @override
  String get sellerCreditCustomer => 'رصيد دائن للعميل';

  @override
  String get sellerUnitPrice => 'سعر البيع المعتمد';

  @override
  String get sellerReturnTitle => 'مرتجع مبيعات';

  @override
  String get businessModulesTitle => 'إدارة وحدات البيع والشراء';

  @override
  String get businessProducts => 'المنتجات';

  @override
  String get businessCustomers => 'العملاء';

  @override
  String get businessSuppliers => 'الموردون';

  @override
  String get businessPurchases => 'المشتريات';

  @override
  String get businessFinance => 'المصروفات والإيرادات';

  @override
  String get businessReports => 'التقارير المحاسبية';

  @override
  String get businessInventory => 'المخزون والمستودعات';

  @override
  String get businessCustomersDebts => 'العملاء والديون';

  @override
  String get businessSuppliersPurchases => 'المشتريات والموردون';

  @override
  String get businessExpensesRevenue => 'المصروفات والإيرادات';

  @override
  String get businessAccountingReports => 'التقارير المحاسبية';

  @override
  String get businessRetry => 'إعادة المحاولة';

  @override
  String get businessClose => 'إغلاق';

  @override
  String get businessCancel => 'إلغاء';

  @override
  String get businessSave => 'حفظ محلي';

  @override
  String get businessSaving => 'جارٍ الحفظ...';

  @override
  String get businessAddUnit => 'إضافة وحدة';

  @override
  String get businessAddProduct => 'إضافة منتج دون اتصال';

  @override
  String get businessAddCustomer => 'إضافة عميل دون اتصال';

  @override
  String get businessAddSupplier => 'إضافة مورد دون اتصال';

  @override
  String get businessCreateTransfer => 'إنشاء تحويل مخزون';

  @override
  String get businessNewRevenue => 'إيراد آخر جديد';

  @override
  String get businessOtherRevenue => 'إيرادات أخرى';

  @override
  String get businessNewExpense => 'مصروف جديد';

  @override
  String get businessExpenses => 'مصروفات';

  @override
  String get businessNewProduct => 'منتج جديد';

  @override
  String get businessNewCustomer => 'عميل جديد';

  @override
  String get businessNewSupplier => 'مورد جديد';

  @override
  String get businessNewPurchase => 'شراء جديد';

  @override
  String get businessStartInventory => 'بدء جرد';

  @override
  String get businessFullInventory => 'جرد كامل';

  @override
  String get businessPartialInventory =>
      'اختر المنتجات المشمولة في الجرد الجزئي';

  @override
  String get businessStockAdjustment => 'تسوية مخزون';

  @override
  String get businessStockAdjustmentOffline => 'تسوية مخزون دون اتصال';

  @override
  String get businessRecordPayment => 'تسجيل دفعة عميل دون اتصال';

  @override
  String get businessRecordSupplierPayment => 'تسجيل دفعة لمورد';

  @override
  String get businessRecordExpense => 'تسجيل مصروف دون اتصال';

  @override
  String get businessRecordRevenue => 'تسجيل إيراد آخر دون اتصال';

  @override
  String get businessRecordPurchase => 'تسجيل شراء دون اتصال';

  @override
  String get businessReceive => 'استلام';

  @override
  String get businessPartialReceive => 'استلام شراء جزئي';

  @override
  String get businessReceiveTransfer => 'استلام التحويل جزئياً';

  @override
  String get businessApprove => 'اعتماد';

  @override
  String get businessSend => 'إرسال';

  @override
  String get businessSendForReview => 'إرسال للمراجعة';

  @override
  String get businessCancelTransfer => 'إلغاء المتبقي';

  @override
  String get businessCancelInventory => 'إلغاء الجرد';

  @override
  String get businessName => 'الاسم';

  @override
  String get businessBarcode => 'الباركود';

  @override
  String get businessCategory => 'التصنيف';

  @override
  String get businessPrice => 'السعر';

  @override
  String get businessQuantity => 'الكمية';

  @override
  String get businessUnit => 'الوحدة';

  @override
  String get businessBaseUnit => 'الوحدة الأساسية';

  @override
  String get businessUnitPrice => 'سعر الوحدة';

  @override
  String get businessBasePrice => 'سعر البيع الأساسي';

  @override
  String get businessSupplier => 'المورد';

  @override
  String get businessCustomer => 'العميل';

  @override
  String get businessWarehouse => 'المستودع';

  @override
  String get businessSourceWarehouse => 'المستودع المصدر';

  @override
  String get businessDestWarehouse => 'المستودع الوجهة';

  @override
  String get businessReceivingWarehouse => 'مستودع الاستلام';

  @override
  String get businessAddress => 'العنوان';

  @override
  String get businessCity => 'المدينة';

  @override
  String get businessPhone => 'الهاتف';

  @override
  String get businessTaxNumber => 'الرقم الجبائي';

  @override
  String get businessDescription => 'الوصف';

  @override
  String get businessReason => 'السبب';

  @override
  String get businessReasonForDiff => 'السبب عند وجود فرق';

  @override
  String get businessPersonResponsible => 'الشخص المسؤول';

  @override
  String get businessPaymentMethod => 'طريقة الدفع';

  @override
  String get businessPaymentTerms => 'شروط الدفع';

  @override
  String get businessReceiptNumber => 'رقم الإيصال (اختياري)';

  @override
  String get businessRevenueAccount => 'حساب الإيراد';

  @override
  String get businessExpenseAccount => 'حساب المصروف';

  @override
  String get businessCollectionAccount => 'حساب التحصيل';

  @override
  String get businessPaymentAccount => 'حساب الدفع';

  @override
  String get businessCash => 'نقداً';

  @override
  String get businessBankTransfer => 'تحويل بنكي';

  @override
  String get businessIncrease => 'زيادة';

  @override
  String get businessDecrease => 'نقصان';

  @override
  String get businessUnitFactor => 'كم وحدة أساسية في هذه الوحدة؟';

  @override
  String get businessSalePrice =>
      'سعر البيع (اتركه فارغاً للحساب من السعر الأساسي)';

  @override
  String get businessOptionalPurchasePrice => 'سعر الشراء الاختياري';

  @override
  String get businessSelectAtLeastOne =>
      'اختر منتجاً واحداً على الأقل للجرد الجزئي.';

  @override
  String get businessSelectValidUnit => 'اختر وحدة صالحة.';

  @override
  String get businessSelectProductWarehouse =>
      'زامن منتجاً ومستودعاً نشطاً أولاً.';

  @override
  String get businessSelectSupplierProductWarehouse =>
      'زامن مورداً ومنتجاً ومستودعاً نشطاً أولاً.';

  @override
  String get businessSelectCustomer => 'زامن عميلاً نشطاً أولاً.';

  @override
  String get businessSelectWarehouse => 'زامن مستودعاً نشطاً أولاً.';

  @override
  String get businessSelectProduct =>
      'زامن منتجاً نشطاً ومستودعين نشطين أولاً.';

  @override
  String get businessSelectActiveProduct =>
      'زامن منتجاً نشطاً واحداً على الأقل لبدء الجرد.';

  @override
  String get businessSelectUnreceivedPurchase =>
      'زامن شراءً غير مستلم ومستودعاً نشطاً أولاً.';

  @override
  String get businessSelectSupplier => 'زامن مورداً نشطاً أولاً.';

  @override
  String get businessSelectTransfer => 'اختر الشراء والصنف والمستودع.';

  @override
  String get businessNoData => 'تعذر قراءة البيانات المحلية.';

  @override
  String get businessNoChanges => 'لا توجد تغييرات لحفظها.';

  @override
  String get businessNoReceivableItems =>
      'لا توجد أصناف يمكن استلامها لهذا التحويل.';

  @override
  String get businessNoPurchaseDetails =>
      'لا توجد تفاصيل أصناف محلية لهذا الشراء.';

  @override
  String get businessNoLocalRecords =>
      'لا توجد بيانات مسجلة. نفّذ المزامنة للتحديث.';

  @override
  String get businessNoAccountMovements =>
      'لا توجد حركات حساب محلية لهذا الطرف.';

  @override
  String get businessNoUnits => 'لا توجد وحدات إضافية لهذا المنتج.';

  @override
  String get businessNoWriteOperation => 'التقارير متاحة للعرض فقط.';

  @override
  String get businessSyncFirst =>
      'زامن دليل الحسابات؛ يلزم حساب إيراد نشط وحساب صندوق أو بنك نشط.';

  @override
  String get businessSyncExpenseFirst =>
      'زامن دليل الحسابات؛ يلزم حساب مصروف نشط وحساب صندوق أو بنك نشط.';

  @override
  String get businessInvalidData => 'بيانات غير صالحة.';

  @override
  String get businessIncompleteTransfer => 'بيانات التحويل غير مكتملة.';

  @override
  String get businessIncompleteProductWarehouse =>
      'بيانات المنتج أو المستودع غير مكتملة.';

  @override
  String get businessIncompleteSupplierProduct =>
      'بيانات المورد أو المنتج غير مكتملة.';

  @override
  String get businessPriceOutOfRange =>
      'السعر والوحدة الأساسية خارج التعديل المتاح حالياً.';

  @override
  String get businessInvalidAmount => 'قيمة غير صالحة.';

  @override
  String get businessSavedLocally => 'حُفظ محلياً؛ بانتظار قرار الخادم';

  @override
  String get businessPendingSync =>
      'عمليات بانتظار المزامنة أو تحتاج إلى مراجعة';

  @override
  String get businessLocalSummary => 'هذه البيانات محفوظة على هذا الجهاز.';

  @override
  String get businessNotApproved => 'لم يُقبل ولم يُحل';

  @override
  String get businessLocalReport =>
      'هذا ملخص محلي للسجلات المتزامنة، وليس بديلاً عن التقارير المحاسبية المعتمدة أو حساب صافي الربح.';

  @override
  String get businessServerApproval =>
      'لا تطبق تلقائياً على عمليات البيع أو المخزون.';

  @override
  String get businessConflictHandling =>
      'اكتشاف التعارض يعني أن RPC رفض العملية أو أبلغ عن تعارض؛ ';

  @override
  String get businessPriceChangePending =>
      'تغييرات الوحدات والأسعار تبقى معلّقة محلياً حتى يقبلها الخادم.';

  @override
  String get businessUnitPricePending =>
      'تُحفظ سعر البيع الأساسي كعملية مستقلة بعد إنشاء المنتج؛ ';

  @override
  String get businessUnitPriceNote => 'ولا تتغير أسعار وحدات البيع المخصصة.';

  @override
  String get businessPriceChangeNote => 'تعالج بعملية تصحيح نطاقية جديدة.';

  @override
  String get businessPriceNote =>
      'أسعار الوحدات المخصصة لا تتغير. يعتمد السعر بعد قبول الخادم.';

  @override
  String get businessTransferSynced => 'أُدرج إرسال التحويل في قائمة المزامنة.';

  @override
  String get businessTransferCancelled =>
      'أُدرج إلغاء التحويل في قائمة المزامنة.';

  @override
  String get businessInventorySynced => 'أُدرج إرسال الجرد للمراجعة.';

  @override
  String get businessInventoryCancelled => 'أُدرج إلغاء جلسة الجرد.';

  @override
  String get businessInventoryApproved =>
      'أُدرج اعتماد الجرد؛ سيطبّق الخادم فروقات المخزون بعد التحقق.';

  @override
  String get businessMetadataUpdated =>
      'أُدرج تعديل البيانات الوصفية بانتظار المزامنة.';

  @override
  String get businessSavedLocally2 =>
      'حُفظت البيانات محلياً؛ تعتمد بعد قبول الخادم.';

  @override
  String get businessTransferSaved =>
      'حُفظ التحويل محلياً؛ لن يتغير المخزون قبل إرسال وقبول التحويل.';

  @override
  String get businessReceiveSaved => 'حُفظ الاستلام محلياً بانتظار المزامنة.';

  @override
  String get businessReceiveNoStock =>
      'حُفظ الاستلام محلياً؛ لن يتغير المخزون قبل قبول الخادم.';

  @override
  String get businessPurchaseSaved => 'حُفظ الشراء محلياً بانتظار المزامنة.';

  @override
  String get businessInventorySaved =>
      'حُفظت جلسة الجرد محلياً بانتظار المزامنة.';

  @override
  String get businessCountSaved => 'حُفظت نتيجة العد محلياً بانتظار المزامنة.';

  @override
  String get businessAdjustmentSaved =>
      'حُفظت التسوية محلياً بانتظار المزامنة.';

  @override
  String get businessPaymentSaved => 'حُفظت الدفعة محلياً بانتظار المزامنة.';

  @override
  String get businessExpenseSaved =>
      'حُفظ المصروف محلياً؛ سيُرحّل بعد تحقق الخادم وتوازن القيد.';

  @override
  String get businessRevenueSaved =>
      'حُفظ الإيراد محلياً؛ يرحّله الخادم إلى الحسابين المختارين بقيد متوازن.';

  @override
  String get businessProductSaved =>
      'حُفظ المنتج وسعره محلياً؛ بانتظار قبول المزامنة.';

  @override
  String get businessPriceSaved =>
      'حُفظ تغيير السعر محلياً؛ يطبّق بعد تحقق الخادم.';

  @override
  String get businessUnitSaved =>
      'حُفظ تغيير الوحدة محلياً وبانتظار تأكيد الخادم.';

  @override
  String get businessMetadataSaved =>
      'حُفظت البيانات محلياً؛ تعتمد بعد قبول الخادم.';

  @override
  String get businessCustomerSaved =>
      'حُفظ تغيير البيانات الوصفية بانتظار المزامنة.';

  @override
  String get businessGenericSaved => 'حُفظ محلياً؛ بانتظار قرار الخادم · ';

  @override
  String get businessSuppliersBalances => 'أرصدة الموردين';

  @override
  String get businessItemsWithBalance => 'أصناف لها رصيد';

  @override
  String get businessActiveCustomers => 'العملاء النشطون';

  @override
  String get businessActiveProducts => 'المنتجات النشطة';

  @override
  String get businessActiveSuppliers => 'الموردون النشطون';

  @override
  String get businessUnreceivedPurchases => 'المشتريات غير المحذوفة';

  @override
  String get businessPendingOperations =>
      'عمليات بانتظار المزامنة أو تحتاج إلى مراجعة';

  @override
  String get businessStockAlerts => 'تنبيهات المخزون';

  @override
  String get businessAlertsRequireAttention => 'تنبيهات تتطلب المتابعة';

  @override
  String get businessInventorySessions => 'جلسات الجرد';

  @override
  String get businessStockMovements => 'حركات المخزون';

  @override
  String get businessTransfers => 'تحويلات المخزون';

  @override
  String get businessSupplierPayments => 'دفعات الموردين';

  @override
  String get businessPaymentsRecorded => 'دفعات مسجلة';

  @override
  String get businessCustomerStatement => 'كشف حساب العميل';

  @override
  String get businessSupplierStatement => 'كشف حساب المورد';

  @override
  String get businessAccounting => 'قيود دفتر الأستاذ';

  @override
  String get businessActiveAccounting =>
      'المحاسبية المعتمدة أو حساب ص-net الربح.';

  @override
  String get businessLocalRecords => 'هذه البيانات محفوظة على هذا الجهاز.';

  @override
  String get sellerRefundRegistered => 'تم تسجيل صرف المرتجع وتوازنه محاسبياً.';

  @override
  String get sellerAccountCreated => 'تم إنشاء حساب البائع';

  @override
  String get sellerNameColon => 'الاسم:';

  @override
  String get sellerPhoneColon => 'الهاتف:';

  @override
  String get sellerContinueLater => 'المتابعة لاحقاً';

  @override
  String get sellerPasswordInstruction =>
      'احفظها وسلّمها للبائع بأمان. لا تُرسل عبر SMS. إذا اخترت المتابعة لاحقاً، يمكنك استعادة النتيجة من هذا الجهاز.';

  @override
  String get sellerNameLengthError => 'أدخل اسماً من حرفين إلى 160 حرفاً.';

  @override
  String get sellerRefreshListError =>
      'تم إنشاء الحساب وتسليم نتيجة كلمة المرور، لكن تعذر تحديث قائمة البائعين.';

  @override
  String get sellerNoServerResponse =>
      'لم يصل رد الخادم. حُفظ الطلب؛ أعد المحاولة بالبيانات نفسها لاستعادة النتيجة.';

  @override
  String get sellerServerTimeout =>
      'انتهت مهلة الخادم. حُفظ الطلب؛ أعد المحاولة بالبيانات نفسها لاستعادة النتيجة.';

  @override
  String get sellerAccountCreateError =>
      'تعذر إنشاء الحساب من الخادم. أعد المحاولة بعد التحقق من الاتصال.';

  @override
  String get sellerPersistRequestError =>
      'تعذر حفظ أو استرجاع طلب إنشاء البائع بأمان. لم يبدأ طلب جديد دون حفظه.';

  @override
  String get sellerClearRequestError =>
      'تعذر حذف سجل الطلب الآمن؛ سيبقى قابلاً للاستعادة للمالك نفسه.';

  @override
  String get sellerPhoneInUse => 'رقم الهاتف مرتبط مسبقاً بحساب في ATACK PLUS.';

  @override
  String get sellerRequestChanged =>
      'تغيرت بيانات الطلب. راجع البيانات وأعد المحاولة.';

  @override
  String get sellerOwnerOnly => 'هذه العملية متاحة لمالك المتجر فقط.';

  @override
  String get sellerAccountCreateGenericError =>
      'تعذر إنشاء الحساب. احتفظ بالبيانات وأعد المحاولة.';

  @override
  String get sellerDeviceOwnerMessage => 'هذا الجهاز مسجل لحساب المالك.';

  @override
  String sellerDeviceLinked(String user) {
    return 'تم ربط هذا الجهاز بـ$user. سجّل خروج المالك ثم ادخل بحساب البائع.';
  }

  @override
  String get sellerDeviceLinkError =>
      'تعذر ربط الجهاز. تحقق من صلاحية sync.manage والاتصال.';

  @override
  String get sellerLoadRequestError2 =>
      'تعذر استرجاع طلب إنشاء سابق. لن يبدأ طلب جديد حتى يُقرأ الطلب بأمان.';

  @override
  String get sellerRetryLoadRequest => 'إعادة محاولة استرجاع الطلب';

  @override
  String get sellerPendingRequestNote =>
      'يوجد طلب سابق غير مكتمل. ستُعاد محاولة الطلب نفسه لاسترجاع النتيجة؛ لا يمكن تغيير بياناته الآن.';

  @override
  String get sellerNameFullLabel => 'الاسم الكامل';

  @override
  String get sellerPhonePlaceholder => '0550123456 أو +213...';

  @override
  String get sellerCreating => 'جارٍ الإنشاء...';

  @override
  String get sellerCreateAccountBtn2 => 'إنشاء حساب';

  @override
  String get sellerRecoverPassword => 'استعادة كلمة المرور';

  @override
  String get sellerSettlementNotConfirmed =>
      'لم يؤكد الخادم صرف المرتجع؛ راجع الحالة قبل المحاولة مجدداً.';

  @override
  String get sellerCreateSellerAccount => 'إنشاء حساب بائع';

  @override
  String get sellerDeviceOwnerDesc =>
      'يسجل المالك الجهاز من حسابه وصلاحية المزامنة.';

  @override
  String get sellerLogoutTooltip => 'تسجيل الخروج';

  @override
  String get sellerRefreshList => 'تحديث القائمة';

  @override
  String get sellerRefreshReturns => 'تحديث الالتزامات';

  @override
  String get sellerRegisterDevice => 'تسجيل جهاز المالك';

  @override
  String get sellerSellerAccountsTitle => 'حسابات البائعين';

  @override
  String get sellerUnknownReturnsTitle => 'التزامات المرتجعات المجهولة';

  @override
  String get sellerNoPhone => 'بدون رقم';

  @override
  String get businessCorrectData => 'صحح البيانات وأنشئ عملية جديدة';

  @override
  String get businessPiece => 'قطعة';

  @override
  String get businessGram => 'جرام';

  @override
  String get businessKilogram => 'كيلو';

  @override
  String get businessLiter => 'لتر';

  @override
  String get businessBox => 'صندوق';

  @override
  String get businessCarton => 'كرتونة';

  @override
  String get businessPriceChange => 'تعديل السعر الأساسي';

  @override
  String get businessEditCustomer => 'تعديل بيانات العميل';

  @override
  String get businessEditSupplier => 'تعديل بيانات المورد';

  @override
  String get businessEnterPrice =>
      'أدخل السعر الذي سيُستخدم افتراضياً عند البيع';

  @override
  String businessSaveError(String error) {
    return 'تعذر حفظ المنتج محلياً: $error';
  }

  @override
  String businessUnits(String name) {
    return 'وحدات $name';
  }

  @override
  String get businessEditUnit => 'تعديل الوحدة';

  @override
  String get businessEditUnitTooltip => 'تعديل الوحدة';

  @override
  String get dashboardMenu => 'القائمة';

  @override
  String get syncPhaseInit => 'تهيئة البيانات المحلية';

  @override
  String get syncPhasePush => 'إرسال العمليات';

  @override
  String get syncPhasePull => 'استقبال تحديثات الخادم';

  @override
  String get syncButtonLabel => 'المزامنة';

  @override
  String get devicesManagementLabel => 'إدارة الأجهزة';

  @override
  String get deviceAuthorized => 'الجهاز معتمد للمزامنة.';

  @override
  String get businessEditProduct => 'تعديل بيانات المنتج';

  @override
  String get businessProduct => 'المنتج';

  @override
  String get businessAmount => 'المبلغ';

  @override
  String get businessReceivedQuantityNow => 'الكمية المستلمة الآن';

  @override
  String get businessReceivedQuantity => 'الكمية المستلمة';

  @override
  String get businessTransferItem => 'صنف التحويل';

  @override
  String get businessInventoryScope => 'نطاق الجرد';

  @override
  String get businessPartialInventoryLabel => 'جرد جزئي';

  @override
  String get businessInventoryReason => 'سبب الجرد';

  @override
  String get businessCountedQuantity => 'الكمية المعدودة';

  @override
  String get businessAdjustmentType => 'نوع التسوية';

  @override
  String get businessEditMetadata => 'تعديل البيانات الوصفية';

  @override
  String get businessSearchByNamePhoneCode => 'بحث بالاسم أو الهاتف أو الرمز';

  @override
  String get businessLocalSummaryNote =>
      'ملخص إرشادي لبيانات الجهاز. لا يُغني عن التقارير المحاسبية الرسمية.';

  @override
  String get businessNewTransfer => 'تحويل مخزون جديد';

  @override
  String get businessStartStockInventory => 'بدء جرد مخزون';

  @override
  String get businessPurchase => 'الشراء';

  @override
  String get businessPurchaseItem => 'صنف الشراء';

  @override
  String get businessCard => 'بطاقة';

  @override
  String businessPaymentTitle(String entity) {
    return 'دفعة $entity';
  }

  @override
  String get businessPaymentAccountInvalid =>
      'حساب الدفع لم يعد حساب صندوق أو بنك صالحاً.';

  @override
  String get businessCollectionAccountInvalid =>
      'حساب التحصيل لم يعد حساب صندوق أو بنك صالحاً.';

  @override
  String get businessRevenueSourceOptional => 'مصدر الإيراد (اختياري)';

  @override
  String get businessNotSpecified => 'غير محدد';

  @override
  String businessConflictDiscovered(String code) {
    return 'تعارض مُ discovered ($code)؛ ';
  }

  @override
  String businessFinalRefusal(String code) {
    return 'رفض نهائي ($code)؛ ';
  }

  @override
  String businessAttempts(String count) {
    return 'محاولات $count';
  }

  @override
  String businessUnitConversionDisplay(
    String factor,
    String salePrice,
    String purchasePrice,
  ) {
    return 'التحويل: $factor · سعر البيع: $salePrice · سعر الشراء: $purchasePrice';
  }

  @override
  String get businessPriceChangeSentAsOperation =>
      'التغيير يُرسل كعملية مستقلة مع فحص السعر السابق؛ ';

  @override
  String get businessConflictHandlingNote =>
      'لا يعني قبولها أو حلها. قبول عملية Outbox لا يساوي ACK لأحداث Pull. لا يوجد قبول تلقائي لتعارضات المال أو المخزون؛ ';

  @override
  String get businessUnitsAndPricesPending =>
      'تُطبّق تعديلات الوحدات والأسعار بعد المزامنة.';

  @override
  String get businessBasePriceSavedAsOperation =>
      'يُحفظ سعر البيع الأساسي كعملية مستقلة بعد إنشاء المنتج؛ ';

  @override
  String get businessCode => 'الرمز';

  @override
  String businessAccountStatement(String type, String name) {
    return 'كشف حساب $type — $name';
  }

  @override
  String syncResultSummary(
    int synced,
    int failed,
    int conflicted,
    int pending,
    int pulled,
  ) {
    return 'عمليات أُرسلت: $synced · فاشلة: $failed · تعارضات محفوظة: $conflicted · قيد الانتظار: $pending · أحداث مستلمة: $pulled';
  }

  @override
  String businessRemainingAmount(String amount) {
    return 'متبقٍ $amount';
  }

  @override
  String businessCountTitle(String name) {
    return 'عدّ $name';
  }

  @override
  String businessProductCardSubtitle(
    String barcode,
    String category,
    String price,
    String quantity,
  ) {
    return 'الباركود: $barcode · الفئة: $category\nالسعر: $price · المخزون: $quantity';
  }

  @override
  String businessStockLocationSubtitle(
    String location,
    String available,
    String reserved,
  ) {
    return 'الموقع: $location · المتاح: $available · المحجوز: $reserved';
  }

  @override
  String businessAlertSubtitle(String type, String quantity, String threshold) {
    return '$type · الكمية $quantity · الحد $threshold';
  }

  @override
  String businessReferenceLabel(String reference) {
    return 'مرجع: $reference';
  }

  @override
  String businessBalanceLabel(String balance) {
    return 'الرصيد: $balance';
  }

  @override
  String get businessBalanceEmpty => 'الرصيد: —';

  @override
  String businessCustomerSubtitle(String phone, String debt, String credit) {
    return 'الهاتف: $phone · الدين: $debt · الرصيد الدائن: $credit';
  }

  @override
  String businessPurchaseSummary(
    String supplier,
    String total,
    String remaining,
    String status,
  ) {
    return 'المورد: $supplier · الإجمالي: $total · المتبقي: $remaining · الحالة: $status';
  }

  @override
  String businessPurchaseLineSummary(
    String required,
    String accepted,
    String rejected,
    String closed,
  ) {
    return 'المطلوب: $required · المقبول: $accepted · المرفوض: $rejected · المغلق: $closed';
  }

  @override
  String businessReceiptsTitle(String count) {
    return 'سجلات الاستلام: $count';
  }

  @override
  String businessReceiptSummary(String accepted, String rejected) {
    return 'الكمية المقبولة: $accepted · المرفوضة: $rejected';
  }

  @override
  String businessClosuresTitle(String count) {
    return 'إغلاقات المتبقي: $count';
  }

  @override
  String businessAmendmentsTitle(String count) {
    return 'تعديلات موثقة: $count';
  }

  @override
  String businessPurchaseReturnsTitle(String count) {
    return 'مرتجعات المشتريات: $count';
  }

  @override
  String businessReturnsTotal(String total) {
    return 'إجمالي قيمة المرتجعات المسجلة: $total';
  }

  @override
  String businessSupplierSubtitle(String phone, String debt) {
    return 'الهاتف: $phone · الدين: $debt';
  }

  @override
  String get businessSummaryExpenses => 'المصروفات';

  @override
  String get businessSummaryOtherRevenue => 'الإيرادات الأخرى';

  @override
  String get businessSummarySales => 'مبيعات';

  @override
  String get businessSummarySalesReturns => 'مرتجعات بيع';

  @override
  String get businessSummaryPurchases => 'مشتريات';

  @override
  String get salesDate => 'التاريخ';

  @override
  String sellerLocalProductsCount(Object count) {
    return 'المنتجات المحلية: $count';
  }

  @override
  String sellerPendingInvoicesCount(Object count) {
    return 'فواتير بانتظار المزامنة: $count';
  }

  @override
  String get sellerNoLocalCatalog =>
      'لا يوجد كتالوج محلي. اتصل بالإنترنت ونفّذ المزامنة أولاً.';

  @override
  String get sellerSelectProductAndUnit => 'اختر صنفاً ووحدة بيع.';

  @override
  String get sellerScanBarcodeFirst => 'امسح باركود المنتج أو أدخله أولاً.';

  @override
  String sellerApprovedPrice(Object price) {
    return 'سعر البيع المعتمد: $price دج';
  }

  @override
  String sellerTotalAmount(Object amount) {
    return 'إجمالي السلة: $amount دج';
  }

  @override
  String get sellerCustomerCreditLabel => 'العميل (مطلوب للبيع الآجل)';

  @override
  String get sellerRegisterReturn => 'تسجيل مرتجع مبيعات';

  @override
  String sellerAvailableInvoicesCount(Object count) {
    return 'فواتير البيع المتاحة محلياً: $count';
  }

  @override
  String get sellerOriginalInvoice => 'الفاتورة الأصلية';

  @override
  String get sellerSettlementNote =>
      'التزام على المتجر — يسوّيه المالك نقداً مرة واحدة';

  @override
  String get sellerSettlementType => 'تسوية المرتجع';

  @override
  String get sellerDiscountThenCash => 'خصم الدين ثم صرف المتبقي نقداً';

  @override
  String get sellerInvoiceLine => 'سطر الفاتورة';

  @override
  String sellerRemainingQty(Object name, Object remaining) {
    return '$name · متبقٍ $remaining';
  }

  @override
  String get sellerGoodCondition => 'صالحة للبيع';

  @override
  String get sellerDefective => 'معيبة';

  @override
  String get sellerUnusable => 'غير قابلة للبيع';

  @override
  String get businessSyncNotice =>
      'تُحفظ التغييرات على هذا الجهاز وتُرسل عند المزامنة.';

  @override
  String get businessPriceDialogNote =>
      'يُطبّق السعر الجديد بعد المزامنة. لا تتغير أسعار الوحدات المخصصة.';

  @override
  String get businessProductPriceNote =>
      'يُطبّق سعر البيع الأساسي بعد المزامنة. لا تتغير أسعار الوحدات المخصصة.';

  @override
  String get businessStock => 'المخزون';

  @override
  String get businessOperationConflict => 'يجب مراجعتها قبل الإرسال.';

  @override
  String get businessOperationFailed =>
      'تعذر الإرسال. صحّح البيانات ثم أعد المحاولة.';

  @override
  String get businessOperationPending => 'بانتظار الإرسال.';

  @override
  String get businessOperationOther => 'عملية معلقة';

  @override
  String get businessOperationProductCreate => 'إنشاء منتج';

  @override
  String get businessOperationProductUpdate => 'تعديل منتج';

  @override
  String get businessOperationProductPriceUpdate => 'تعديل السعر';

  @override
  String get businessOperationProductUnitUpsert => 'تعديل وحدة';

  @override
  String get businessOperationSupplierCreate => 'إضافة مورد';

  @override
  String get businessOperationSupplierUpdate => 'تعديل مورد';

  @override
  String get businessOperationPurchaseCreate => 'شراء جديد';

  @override
  String get businessOperationPurchaseReceipt => 'استلام شراء';

  @override
  String get businessOperationPurchaseReturn => 'مرتجع شراء';

  @override
  String get businessOperationPurchaseAmendment => 'تعديل شراء';

  @override
  String get businessOperationPurchaseCloseRemaining => 'إغلاق متبقي الشراء';

  @override
  String get businessOperationSupplierPayment => 'دفعة مورد';

  @override
  String get businessOperationCustomerCreate => 'إضافة عميل';

  @override
  String get businessOperationCustomerUpdate => 'تعديل عميل';

  @override
  String get businessOperationCustomerPayment => 'دفعة عميل';

  @override
  String get businessOperationCustomerReturnSettlement => 'تسوية مرتجع';

  @override
  String get businessOperationExpenseCreate => 'مصروف جديد';

  @override
  String get businessOperationRevenueCreate => 'إيراد جديد';

  @override
  String get businessOperationStockAdjustment => 'تسوية مخزون';

  @override
  String get businessOperationStockTransferCreate => 'إنشاء تحويل';

  @override
  String get businessOperationStockTransferSend => 'إرسال تحويل';

  @override
  String get businessOperationStockTransferReceive => 'استلام تحويل';

  @override
  String get businessOperationStockTransferCancel => 'إلغاء تحويل';

  @override
  String get businessOperationInventoryCountCreate => 'بدء جرد';

  @override
  String get businessOperationInventoryCountRecord => 'تسجيل جرد';

  @override
  String get businessOperationInventoryCountSubmit => 'إرسال جرد';

  @override
  String get businessOperationInventoryCountApprove => 'اعتماد جرد';

  @override
  String get businessOperationInventoryCountCancel => 'إلغاء جرد';

  @override
  String get businessStatusDraft => 'مسودة';

  @override
  String get businessStatusInTransit => 'قيد النقل';

  @override
  String get businessStatusPartiallyReceived => 'مستلم جزئياً';

  @override
  String get businessStatusReceived => 'مستلم';

  @override
  String get businessStatusClosed => 'مغلق';

  @override
  String get businessStatusCancelled => 'ملغى';

  @override
  String get businessStatusDeleted => 'محذوف';

  @override
  String get businessStatusCounting => 'جرد جارٍ';

  @override
  String get businessStatusSubmitted => 'مُرسل';

  @override
  String get businessStatusApproved => 'معتمد';

  @override
  String get businessStatusPaid => 'مدفوع';

  @override
  String get businessStatusPartial => 'جزئي';

  @override
  String get businessStatusCredit => 'آجل';

  @override
  String get businessStatusUnpaid => 'غير مدفوع';

  @override
  String get businessStatusRefunded => 'مسترد';

  @override
  String get businessAlertLowStock => 'مخزون منخفض';

  @override
  String get businessCountModeFull => 'كامل';

  @override
  String get businessCountModePartial => 'جزئي';

  @override
  String get businessEntryTypeSale => 'بيع';

  @override
  String get businessEntryTypeInvoice => 'فاتورة';

  @override
  String get businessEntryTypePayment => 'دفعة';

  @override
  String get businessEntryTypePurchase => 'شراء';

  @override
  String get businessEntryTypeReturn => 'مرتجع';

  @override
  String get currencySymbol => 'دج';

  @override
  String get salesRefundCredit => 'رصيد العميل';

  @override
  String get salesRefundOwnerSettlement => 'تسوية من المالك';
}
