# خطة C4.2 التنفيذية النهائية — التدقيق وإعادة المواءمة

**الحالة:** **المرحلة 1 من C4.2 منفذة محلياً ومختبرة، وتصحيحات مراجعة 2026-12-19 منفذة.** القبول المستقل ما زال **مفتوحاً**، والمرحلة 2 **لم تبدأ**. لا تطبيق على قاعدة المشروع أو Staging أو Production، ولا دمج إلى `main`، ولا نشر.
**الفرع:** `work/phase-a-foundation` (المرحلة 1 عند `589e7ff`، ثم التزام التصحيحات على رأسه).
**التاريخ:** 2026-12-18 (الخطة)؛ 2026-12-19 (تنفيذ المرحلة 1 وتصحيحات المراجعة).
**المرجع:** `docs/PHASE_A_C4_AUDIT_REPORT.md` (Revision 4 + §8–§11)، `docs/PHASE_A_C4_UNIFIED_PLAN.md` (Revision 4 + §18–§20)، وقرار المالك في 2026-12-18.

---

## 0. قرارات المالك المسجّلة

### 0.1 حالة C4.1 (لا يسوّي أحد القرارين الآخر)

| الحالة | القرار |
|---|---|
| الإغلاق الإداري والانتقال إلى المرحلة التالية | **مغلق** |
| القبول التقني الكامل — Production Acceptance | **مفتوح** |

- قرار الإغلاق السابق قرار إداري لوقف الدوران في المرحلة، وليس شهادة اجتياز قبول لدورة حياة الفاتورة.
- يبقى التمييز قائماً في كل الوثائق، ولا يُحذف ولا يُعتبر أحد القرارين ناسخاً للآخر.
- Production غير مصرح به. لا دمج إلى `main`، ولا نشر، ولا تطبيق migrations على Staging أو Production.

### 0.2 نطاق C4.2 المعتمد وشروطه الستة

النطاق معتمد، **والموافقة صدرت**. المرحلة 1 منفذة ومختبرة (انظر §0.4). المرحلة 2 **لم تبدأ** وتنتظر اعتماداً مستقلاً للمرحلة 1 بعد تشغيل CI أخضر كامل:

1. **لا إعادة تنفيذ** لـ`process_sale_return` أو `process_customer_return_settlement` أو `process_purchase_return`. تُفحص وتُربط بالمسارات الجديدة فقط عند الحاجة.
2. **لا افتراض بوجود `2120`.** يُتحقق من دليل الحسابات أولاً، ويُنفَّذ الناقص فقط.
3. تغطية إلغاء الفاتورة وتعديلها وإصداراتها والتسوية والاسترداد وحل التعارضات.
4. فحص دورة `QUEUED` كاملة، لا تغيير حالة التعارض فقط.
5. إثبات عدم إعادة إرسال العمليات النهائية، بما في ذلك بعد إعادة تشغيل التطبيق أو المزامنة.
6. لا تغيير في صلاحيات البائع أو المالك خارج القرارات المعتمدة.

### 0.3 التفويض الحالي

- التدقيق النهائي وإعداد الخطة التفصيلية واختباراتها — منجز في هذه الوثيقة.
- **الموافقة على الخطة صدرت**، والمرحلة 1 (migrations وSQL واختباراتها) منفذة محلياً ثم مصححة حسب مراجعة المالك. لا Dart ولا Flutter UI في هذه المرحلة.
- تنفيذ المرحلة 2 لا يبدأ قبل اعتماد مستقل للمرحلة 1 وبعد تشغيل CI أخضر كامل.
- التنفيذ مقسّم إلى ثلاث مراحل متتابعة؛ لا تُبدأ مرحلة قبل اجتياز اختبارات سابقتها.

### 0.4 تصحيحات مراجعة المرحلة 1 — 2026-12-19

المرحلة 1 نُفذت محلياً ثم راجعها المالك. هذه التصحيحات منفذة ومختبرة:
1. `preflight_invoice_stock_links_v2` أصبحت **للمالك فقط** (دور `owner` نشط + `sync.manage`)، مع اختبار يرفض البائع.
2. اختلاف `expected_billing_version` أو `expected_settlement_version` في `process_invoice_void` و`process_invoice_amendment` و`process_invoice_settlement_reversal` يسجل تعارض `INVOICE` ويعيد نتيجة منظمة **بدون رفع استثناء**، فتبقى صفوف التعارض محفوظة بلا أي أثر تجاري. إعادة نفس العملية تعيد التعارض نفسه لا نجاحاً.
3. `process_sale_return_pre_accounting` تتحقق من `expected_billing_version` عند إرساله؛ الفاتورة المعدّلة تتطلب الإصدار، والمرتجع ذو الإصدار القديم يسجل `INVOICE` بلا كتابة. اختلاف `settlement_version` وحده لا يرفض مرتجعاً صحيحاً.
4. أضيفت اختبارات تزامن بجلستين حقيقيتين: تعديلان متزامنان، تعديل مع مرتجع قديم، عكسا تسوية متزامنان، عكسا حركة مخزون متزامنان، ومرتجعان متزامنان للوحدة الأخيرة. trigger عكس المخزون يقفل الحركة الأصلية `FOR UPDATE`.
5. أضيفت مقارنة سلوكية بين نسخة المرتجع السابقة والجديدة (الفرق مقصود ومحدود في §0.5).
6. فشل `phase3-accounting-regression` شُخّص: الاختبار يعتمد على مورد له رصيد دائن ينشئه `phase2-business-regression` قبله. عند تشغيلهما بترتيب CI على قاعدة الأساس وعلى قاعدة C4.2 ينجحان معاً.
7. حُدثت وثائق الحالة، وأضيفت اختبارات C4.2 وconcurrency وreplay إلى `sql-migrations-smoke.yml`؛ نتائج CI تُسجل بعد الدفع.
8. أول تشغيل CI على التزام التصحيحات كشف فشلاً في `phase2-concurrency.sh`: trigger تخصيصات الدفع كان يقارن مجموع التخصيصات السابقة + الجديدة مع `remaining_amount` الذي خُصمت منه التخصيصات نفسها. أُصلح ليقارن المبلغ الجديد فقط مع الرصيد المتبقي (مع إرجاع المبلغ القديم عند UPDATE)، وأضيف اختبار `I2e` يفرض ترتيب 40 ثم 30.
9. إعادة تعريف `validate_payment_allocations` في migration 2 أسقطت `search_path` المثبت من `20261210150000`؛ أُعيد `SET search_path=pg_catalog,extensions,public,pg_temp`، ونجح `phase3-internal-search-path-regression.sql` على سلسلة جديدة.
10. التشغيل `50477291145` على `b36d430` نجح في كل خطوات C4.2 و`phase3-accounting-regression`، ثم فشل في `tests/phase-a-c3-inventory-concurrency.sh` عند سيناريو الدفع: خرجت الجلسة A بعد 30 ثانية بحاجز منتهي (`C=3`)، وأكملت الجلسة B دفعها بنجاح (`D=0`). الاختبارات التالية في المهمة، بما فيها `internal function search_path` و`phase2-outbox-real-deadlock.sh`، **لم تُنفَّذ** (تخطٍّ)، فلا يصح وصف فشل Outbox بأنه مانع هذا التشغيل.
11. السبب الجذري لحاجز C3: كان **أحادي الاتجاه**. كان يعتمد `pg_advisory_xact_lock_shared` وعدّ الأقفال المشتركة على المفتاح نفسه. الجلسة التي ترى قفلين تمر وتُنهي معاملتها وتحرر قفلها عند `COMMIT` قبل دورة استطلاع الجلسة الأخرى (50ms)، فتبقى الأخرى تنتظر إلى 30 ثانية. لذلك لم يكن الدفع خاطئاً: الجلسة B نفذت الدفع صحيحاً، والاختبار هو ما فشل.
12. إصلاح الحاجز: أصبح **ثنائي الاتجاه**: مفتاح لكل جلسة، وقفل مشترك على مستوى الجلسة (`pg_advisory_lock_shared`) لا يتحرر بـ`COMMIT`، وانتظار مفتاح الطرف الآخر، واستطلاع كل 20ms، وثبات 0.25 ثانية بعد التأكيد. لم يُضعَّف قفل `_lock_store_sync_counter` ولم يُغيَّر أي منطق دفع أو تعارض.
13. التشغيل `50508065946` على `c57a746`: نجح C3 two-session (المشهدان)، ونجحت خطوة `internal function search_path regression` **منفذة فعلياً** (لم تُعد متخطاة)، ونجحت كل خطوات C4.2. الخطوة الحمراء الوحيدة هي `phase2-outbox-real-deadlock.sh` (خارج C4.2): التشخيص يظهر الجلسة الثانية نشطة ومنتظرة على قفل عدّاد المتجر، فالعملان في نفس المتجر لا يدخلان الدالة معاً ولا يمكن صنع الجمود المتوقع.
14. قرار المالك: استخدام **متجرين** في اختبار Outbox. نُفذ: الجلسة A بعملية في المتجر الأول والجلسة B في متجر ثانٍ، لكل منهما مالك وdevice مستقلان. الجلسة الثانية تُنشئ متجرها ومالكها في بداية الاختبار (`ON CONFLICT DO NOTHING`). صار الجمود الحقيقي على صفوف `_batch2a_deadlock_locks` غير المرتبطة بالمتجر، ولم يُعدّل قفل `_lock_store_sync_counter` ولا منطق الدفع. الاختبار نجح محلياً 3/3 مع `40P01` ونجاح الطرف الآخر في كل دورة. لم يُضعف أي سلوك تجاري.
15. تشغيل `ab29f6f` كشف أن مُعرّفات المتجر الثاني العامة مستخدمة مسبقاً في قاعدة CI، فلم يُنشأ المالك الجديد وفشل تحقق الجهاز (`Device authentication failed`). صار الاختبار يستخدم مُعرّفات مخصصة واسم مستخدم واسم جهاز فريدين لكل تشغيل، فصار قابلاً للتكرار على القاعدة نفسها.
16. التشغيل `50513457725` على `a7c14f1`: **CI أخضر بالكامل** — كل الخطوات الـ71 نجحت، بما فيها `phase2-outbox-real-deadlock.sh` (نُفذت 5 ثوان وسجلت `PASS` لكل دورة) و`Run authenticated Push and Outbox regression` التي لم تُعد متخطاة. لا خطوة حمراء ولا متخطاة.

### 0.5 مقارنة سلوك `process_sale_return_pre_accounting`

النسخة السابقة (قبل C4.2) موجودة في `20261202160300_business_returns_repair.sql:97`. الفرق الوحيد المقصود:
- الكميات والإجماليات تُقرأ من `v_invoice_effective_lines` بدلاً من `invoice_items` (مطلوب بعد التعديل).
- استنتاج موقع المخزون يتجاهل الحركات التصحيحية (`correction_id IS NULL`)؛ حركات البيع الأصلية لا تتغير.
- تُضاف حماية إصدار الفاتورة، وزيادة `settlement_version` مرة واحدة.
- ترتيب التحقق، حساب الاسترداد النسبي، متوسط الكلفة، تحديث العميل، ومخرجات JSON بقيت كما هي. أي فرق آخر يُعد خطأ.

---

## 1. نتيجة التدقيق النهائي من المصدر (عند `1bd23ec`)

| المكوّن | الحالة الفعلية | الدليل |
|---|---|---|
| `process_sale_return` | **موجود** (wrapper يدعو `process_sale_return_pre_accounting` ثم ينشر قيد `RETURN`). يُعاد استخدامه لا إعادة بناؤه. | `20261202161500_phase3_accounting_hardening.sql:424`، `20261209090000_return_settlement_integrity.sql:83` |
| `process_customer_return_settlement` | **موجود**، للمالك عبر `sales.return.settle`، ويستخدم `2110` فقط للمرتجعات المجهولة. | `20261202161500_phase3_accounting_hardening.sql:515` |
| `process_purchase_return` | **موجود** (بإصداراته الأخيرة). خارج نطاق C4.2 ولا يُعدَّل. | `20261202160300_business_returns_repair.sql:275`، `20261202160600_purchase_return_receipt_link.sql:15` |
| ربط حركة المخزون بالبند | **غير موجود.** `process_sale_invoice_pre_accounting` تُدرج `stock_movements` بـ`reference_type='invoice'` و`reference_id=invoice_id` بلا `invoice_item_id`. | `20261214130000_phase_a_c3_conflict_production.sql:1010–1075` |
| إصدارات الفاتورة `billing_version` / `settlement_version` | **غير موجودة** في `invoices` ولا تُرسل ولا تُحدَّث. | `20261202160000_initial_schema.sql`، مسارات البيع/الدفع/المرتجع |
| مستندات التصحيح والمراجعات و`v_invoice_effective_lines` | **غير موجودة.** `invoice_items` يُقرأ مباشرة في المرتجعات. | `20261202160300_business_returns_repair.sql:176,186` |
| إلغاء الفاتورة / تعديلها / عكس التسوية / دفع الاسترداد | **غير موجودة**؛ لا RPC ولا جدول. `resolve_sync_conflict` العامة ترفض الجداول المالية. | `20261202162800_phase6_safe_conflict_resolution.sql` |
| حساب `2120` | **غير موجود.** الدليل ينتهي إلى `2110` ثم `2200`. | `20261202161500_phase3_accounting_hardening.sql:34–51` |
| `_post_journal_entry` وأنواع المصادر | يسمح بـ`SALE, PURCHASE, RETURN, RETURN_SETTLEMENT, PAYMENT, EXPENSE, REVENUE, ADJUSTMENT, TRANSFER` فقط. لا `INVOICE_VOID` ولا `INVOICE_AMENDMENT` ولا `SETTLEMENT_REVERSAL`. | `20261202161500_phase3_accounting_hardening.sql:186` |
| `journal_entries.reverses_journal_entry_id` | **غير موجود.** | `20261202160000_initial_schema.sql` |
| `QUEUED` | **يُنتَج فقط** في `_record_sync_conflict`؛ لا توجد دالة تفتح التالي ولا تحوّله إلى `PENDING`. | `20261214130000_phase_a_c3_conflict_production.sql:230–400` |
| حل/إلغاء تعارض `INVOICE` | **غير موجود.** `sync_conflicts` يدعم `PENDING/QUEUED/CANCELLED` و`resolution_operation_id` و`resolution_request_hash`. | `20261214120100_phase_a_c2_conflict_structure.sql` |
| `sync_operation_outcomes` وإيصال النتيجة | **غير موجود.** C3 يسجّل `outbox_id = NULL`. | `20261214130000_phase_a_c3_conflict_production.sql` |
| حالات `sync_outbox` الخادم | `PENDING, IN_PROGRESS, SYNCED, FAILED, CONFLICT` فقط. | `20261202160000_initial_schema.sql:807` |
| حالات Outbox المحلي (SQLite) | `PENDING, SYNCED, CONFLICT, FAILED` فقط؛ `offline_store.dart` يرسل `PENDING/CONFLICT/FAILED`. | `apps/atack_plus_app/lib/src/atack_database.dart:205,245`، `offline_store.dart:338` |
| `_lock_store_sync_counter` و`_claim_business_operation` و`preflight_invoice_stock_links` | **موجودة ومختبرة محلياً في C4.1.** تُعاد استخدامها ولا يُعاد إنشاؤها. | `20261216100000…`، `20261216120000…`، `20261217120000…` |
| صلاحيات البائع | يملك `sales.write` و`sales.void`. `sales.return.settle` و`sync.manage` للمالك فقط. | `20261202160000_initial_schema.sql`، `20261202162600_owner_seller_role_consolidation.sql` |
| حساب الإيراد الفعلي | البيع يقيّد **دائن `4000`**. المرتجع يقيّد **مدين `4010` (Sales Returns)**. | `20261214130000…:1110`، `20261209090000…:174` |

**خلاصة:** كل ما ورد في التدقيق الأولي مؤكد. لا يوجد أي مكوّن من دورة حياة الفاتورة التصحيحية منفّذ سابقاً، لذلك لا خطر تكرار. الموجود هو المرتجعات والدفع والبيع وبنية التعارض، وستُدمج معها المسارات الجديدة دون إعادة كتابتها.

---

## 2. النطاق وحدوده

### 2.1 داخل النطاق

- ربط حركة المخزون ببند الفاتورة للفواتير الجديدة، ومنع عكس الحركة مرتين.
- إصدارات الفاتورة (`billing_version`, `settlement_version`).
- مستند تصحيح موحّد (`VOID`, `AMENDMENT`, `SETTLEMENT_REVERSAL`) ومراجعات بنود ملحقة و`v_invoice_effective_lines`.
- RPCs المالك فقط: `process_invoice_void`, `process_invoice_amendment`, `process_invoice_settlement_reversal`, `process_invoice_refund_payout`.
- دمج الإصدارات والبنود السارية في البيع والدفع والمرتجع القائم (دون إعادة تنفيذ المرتجعات).
- `2120 Customer Refund Payables` **فقط إذا ثبت نقصه**، مع فحص fail-closed عند الدفع.
- توسيع `_post_journal_entry` و`validate_journal_source_same_store` وربط القيود بالقيود الأصلية.
- كشف تعارض `INVOICE` بالإصدارات في المسارات المقيّدة.
- `resolve_invoice_conflict` و`cancel_sync_conflict` وفتح `QUEUED` كاملاً.
- `sync_operation_outcomes`، حالات Outbox النهائية `RESOLVED`/`CANCELLED` (خادم + طبقة المزامنة المحلية)، ومنع إعادة الإرسال.
- اختبارات SQL وتزامن وحدّية وإعادة تشغيل migrations على PostgreSQL 16.

### 2.2 خارج النطاق

- لا إعادة تنفيذ `process_sale_return` / `process_customer_return_settlement` / `process_purchase_return`.
- لا تغيير على `resolve_sync_conflict` العامة أو نطاق C3 إلا لإضافة الإصدارات المطلوبة.
- لا تغيير في صلاحيات البائع أو المالك (`GRANT`/`REVOKE`)، ولا صلاحيات جديدة. الفحص الإضافي دور المالك داخل الدوال الداخلية.
- لا Flutter UI جديد، ولا تغيير في شاشات التطبيق.
- لا تعدد مخازن، ولا منطق توزيع، ولا `MULTI_LOCATION`.
- لا حذف أو تعديل لصفوف الدفع أو التخصيص أو المرتجعات السابقة، ولا حذف `sync_conflicts` أو `audit_logs` أو `sync_conflict_events`.
- لا حل تلقائي ولا Last Write Wins، ولا استرداد نقدي تلقائي.
- لا تطبيق على Staging/Production، ولا دمج إلى `main`، ولا نشر.

---

## 3. المراحل الثلاث

كل مرحلة = ملفات migration جديدة + تحديث الدوال القائمة المطلوبة + اختباراتها. أسماء الملفات مقترحة وفق تسلسل `20261218…` بعد آخر ترحيل `20261217120000`.

### المرحلة 1 — دورة حياة الفاتورة والإصدارات ومستندات التصحيح والمخزون

**migrations:**
1. `20261218090000_phase_a_c4_2_preflight.sql` — preflight fail-closed للقراءة فقط قبل أي DDL: تصنيف روابط بنود الفواتير بحركات المخزون (قابل للإثبات / غير قابل للإثبات بسبب محدد) دون تعديل أي صف تاريخي.
2. `20261218100000_phase_a_c4_2_lifecycle_schema.sql` — المخطط.
3. `20261218100100_phase_a_c4_2_invoice_lifecycle_rpcs.sql` — الإلغاء والتعديل وعكس التسوية (الجزء غير المحاسبي/المالي يستدعي دوال المرحلة 2).
4. `20261218100200_phase_a_c4_2_sale_payment_return_integration.sql` — دمج البيع والدفع والمرتجع.

**تغييرات المخطط (idempotent و guarded):**

- `invoices`: `billing_version INTEGER NOT NULL DEFAULT 1 CHECK (>=1)`، `settlement_version INTEGER NOT NULL DEFAULT 1 CHECK (>=1)`. backfill القائم إلى `1` ثم `NOT NULL/DEFAULT`. إن كانت الأعمدة موجودة مسبقاً يُتخطى الإنشاء، وتُسجَّل النتيجة في preflight (لا افتراض).
- `stock_movements`: `invoice_item_id UUID NULL REFERENCES invoice_items(id) ON DELETE RESTRICT`، `correction_id UUID NULL REFERENCES invoice_correction_documents(id) ON DELETE RESTRICT`، `reversal_of_movement_id UUID NULL REFERENCES stock_movements(id) ON DELETE RESTRICT`، وقيود/trigger التحقق من:
  - عكس الحركة يكون `type IN ('RETURN_IN','RETURN_OUT')`، و`reversal_of_movement_id <> id`.
  - الحركة الأصلية للبيع: `invoice_item_id IS NOT NULL` وبلا `correction_id` وبلا `reversal_of_movement_id`.
  - حركة التصحيح مرتبطة بمستند من نفس المتجر ونفس الفاتورة، وبند من نفس الفاتورة، ومنتج مطابق لبند، وموقع تشغيلي واحد.
  - trigger يمنع عكس حركة أصلية ليست `OUT`/`invoice`/غير مصححة سابقاً.
  - فهارس فريدة جزئية: `(invoice_item_id)` للحركة الأصلية فقط؛ `(correction_id, invoice_item_id)`؛ `(reversal_of_movement_id)`؛ وفهارس استعلام.
- `invoice_correction_documents`: رأس موحّد بحقول §4.2 من الخطة الموحدة، قيد `correction_type IN ('VOID','AMENDMENT','SETTLEMENT_REVERSAL')`، `UNIQUE(store_id, operation_id)`، `UNIQUE(id, store_id)`، `request_hash`، الإصدارات قبل/بعد، `settlement_target IN ('CREDIT','REFUND')` عند الفائض، `reason` بطول 5–500، لقطتا JSON قبل/بعد بحقول مسموحة، وtrigger يمنع التعديل/الحذف.
- `invoice_line_revisions`: `action IN ('ADD','REMOVE','CHANGE_QTY','CHANGE_PRICE','CHANGE_DISCOUNT')`، `UNIQUE(correction_id, invoice_item_id)`، FK مركبة لنفس المتجر.
- `invoice_settlement_reversal_lines`: `UNIQUE(allocation_id)`، `amount = payment_allocations.allocated_amount` (عكس التخصيص كاملاً؛ لا عكس جزئي).
- `invoice_refund_obligations`: `status IN ('OPEN','PAID')`، `UNIQUE(correction_id)`، `payout_operation_id UNIQUE(store_id, payout_operation_id)`، `payout_method IN ('CASH','CARD','BANK_TRANSFER','MOBILE')`.
- `invoice_items`: `created_by_correction_id UUID NULL REFERENCES invoice_correction_documents(id)` فقط. الصفوف الأصلية لا تُحدَّث ولا تُحذف.
- `v_invoice_effective_lines`: يحسب البنود السارية (الأصلية + المضافة عبر المستندات − المحذوفة + آخر مراجعة كمية/سعر/خصم). يُقرأ منه بدل `invoice_items` في المسارات الجديدة وفي المرتجع.

**ربط بنود الفواتير بحركات المخزون — قواعد الـPreflight (لا ربط بالتخمين):**

- الـPreflight للقراءة فقط: لا ينفّذ `INSERT`/`UPDATE`/`DELETE` على `stock_movements` أو `invoice_items` أو `invoices`. يعيد صفاً لكل حركة بيع مشتبهة مع التصنيف والسبب، ويُستدعى قبل أي DDL ويُرفض الاستمرار عند وجود تعارض يمنع الترحيل.
- يُعاد استخدام `preflight_invoice_stock_links(p_store_id)` القائمة من C4.1 كما هي؛ وتضيف migration الـPreflight تقرير تصنيف للقراءة فقط فوقها، دون تغيير توقيعها أو سلوكها.
- **قابل للإثبات (`PROVABLE`)** فقط إذا تحققت كل الشروط معاً: نفس المتجر؛ `reference_type='invoice'` و`reference_id=invoice_id`؛ الحركة `OUT` أصلية بلا `correction_id`/`reversal_of_movement_id` وبلا ربط سابق؛ الفاتورة غير ملغاة؛ يوجد **بند واحد فقط** في الفاتورة بنفس `product_id` وبنفس الكمية تماماً؛ ولا توجد حركة ثانية مرشحة لنفس البند؛ والموقع التشغيلي واحد ومطابق. أي غموض (بندان لنفس المنتج، كميات متساوية، أكثر من حركة مرشحة، أو كمية مختلفة) يخرجه من `PROVABLE`.
- **غير قابل للإثبات (`UNPROVABLE`)** يُعزل في التقرير بسبب واضح لكل صف: `AMBIGUOUS_MULTIPLE_ITEMS`، `AMBIGUOUS_MULTIPLE_MOVEMENTS`، `QTY_MISMATCH`، `NO_MOVEMENT`، `WRONG_REFERENCE`، `WRONG_TYPE`، `ALREADY_CORRECTED`، `INVOICE_CANCELLED`. لا يُربط ولا يُعدَّل ولا يُحذف؛ يبقى `invoice_item_id IS NULL`.
- **لا backfill تلقائي:** لا migration في C4.2 تربط أي صف تاريخي، ولا حتى `PROVABLE`؛ الروابط تُكتب فقط للفواتير الجديدة عبر `process_sale_invoice_pre_accounting`. ربط التاريخي القابل للإثبات، إن أراده المالك لاحقاً، خطوة منفصلة صريحة (`link_provable_legacy_invoice_movements`) لا تُشغَّل تلقائياً ولا ضمن هذه المراحل، وتقتصر على `PROVABLE` وتكتب `audit_logs`.
- الإلغاء/التعديل على فاتورة ببند تاريخي بلا رابط قابل للإثبات يُرفض بـ`INVOICE_STOCK_LINK_UNPROVABLE` مع السبب من التقرير؛ لا تُعكس حركة مخزون غير مربوطة ولا تُخمَّن.
- عدد الصفوف في كل تصنيف وكل سبب يُسجَّل في تقرير الـPreflight؛ وجود `PROVABLE` لا يمنع الترحيل، ووجود بند مطلوب لمسار C4.2 بلا رابط قابل للإثبات يمنع ذلك المسار فقط عبر الرفض fail-closed.

**المسارات:**

- `process_sale_invoice_pre_accounting`: إضافة `invoice_item_id = v_item_id` لكل حركة `OUT` جديدة، وبقاء `reference_type='invoice'` و`reference_id=v_invoice_id` كما هما.
- `process_invoice_void(p_store_id, p_operation_id, p_payload, p_device_id, p_device_token)`:
  - مالك فقط (`_require_active_store_owner`) + `sales.void` + `sales.write`.
  - يرفض `INVOICE_HAS_RETURN`، `INVOICE_ALREADY_CANCELLED`، `INVOICE_HAS_AMENDMENT`.
  - إصداران متوقعان إلزاميان؛ أي اختلاف يُنتج تعارض `INVOICE` ولا يكتب شيئاً.
  - يعكس كل حركة `OUT` أصلية لبنود الفاتورة بـ`RETURN_IN` مرتبطة بـ`reversal_of_movement_id` و`correction_id`، ويعيد الكمية للمخزون بالكلفة الأصلية.
  - يُسجّل سطور عكس كل تخصيصات الفاتورة إن وُجدت؛ لا يلمس دفعات أو تخصيصات فواتير أخرى.
  - يحدّد الفاتورة `CANCELLED`، `remaining_amount=0`، `billing_version+1`، `settlement_version+1`.
  - إن وُجد صافٍ مدفوع > 0: `settlement_target` إلزامي (`CREDIT` لعميل معروف، `REFUND`، والفاتورة المجهولة تتطلب `REFUND`).
- `process_invoice_amendment(...)`:
  - مالك فقط + `sales.write`.
  - يرفض: `INVOICE_HAS_RETURN`، `INVOICE_ALREADY_CANCELLED`، `INVOICE_LINE_PRODUCT_IMMUTABLE` (تغيير `product_id`)، تغيير الوحدة، `INVOICE_EMPTY_AMENDMENT` (لا فرق)، `INVOICE_EMPTY_INVOICE` (كل البنود محذوفة/إجمالي صفر).
  - يدعم `ADD`, `REMOVE`, `CHANGE_QTY`, `CHANGE_PRICE`, `CHANGE_DISCOUNT`؛ لا يُعدّل `invoice_items` الأصلية. المواد المضافة تُدرج صفوفاً جديدة بـ`created_by_correction_id`.
  - الزيادة في الكمية تُخرج مخزوناً إضافياً `OUT`؛ النقصان يُعيد `RETURN_IN` بالكلفة؛ تغيير السعر/الخصم بلا حركة مخزون.
  - يعيد حساب `subtotal/discount/total/remaining` والدين والائتمان/الالتزام، بـ`billing_version+1` و`settlement_version+1`.
  - إذا كان المبلغ الصافي المدفوع أكبر من الإجمالي الجديد: عكس تخصيصات لازمة **كاملة** (بحسب ما يحدده المالك) وإنتاج الفائض إلى `CREDIT`/`REFUND`. لا تعديل على `payment_allocations` الأصلية.
- `process_invoice_settlement_reversal(...)`:
  - مالك فقط + `sales.return.settle` + `sales.write`.
  - يعكس التخصيصات المحددة كاملةً لفاتورة غير ملغاة، ويزيد `remaining_amount`/الدين، ويُنشئ `CREDIT` أو `REFUND` بالمبلغ المعكوس، و`settlement_version+1`.
  - يرفض `INVOICE_ALREADY_CANCELLED` و`INVOICE_HAS_AMENDMENT` و`INVOICE_HAS_RETURN` (تُدار حالة المرتجع خارج C4.2 حسب الخطة الموحدة §8.3).

**دمج القائم دون إعادة كتابته:**

- `process_sale_invoice_pre_accounting` / `process_sale_invoice`: إنشاء الفاتورة بـ`billing_version=1, settlement_version=1`؛ لا يتغير أي منطق بيع آخر.
- `process_customer_payment_pre_accounting` (المستخدم من `process_customer_payment` القائم): زيادة `settlement_version` للفاتورة لكل تخصيص يُضاف. لا تغيير في منطق التوزيع أو كشف C3 أو حماية البائع.
- `process_sale_return_pre_accounting` (الجسم الموجود): قراءة الكمية السارية من `v_invoice_effective_lines` بدل `invoice_items`، وزيادة `settlement_version` للفاتورة المستهدفة بمقدار 1. **لا يُعاد بناء الدالة ولا يتغير توقيعها العام ولا حساب `2110` ولا التسوية.** رفض المرتجع إذا كانت الفاتورة `CANCELLED`.
- `process_customer_return_settlement` و`process_purchase_return`: لا تعديل.

### المرحلة 2 — المحاسبة والتسوية والاسترداد

**migrations:**
5. `20261218110000_phase_a_c4_2_refund_account_and_journal_sources.sql`
6. `20261218110100_phase_a_c4_2_invoice_settlement_and_payout_rpcs.sql`
7. `20261218110200_phase_a_c4_2_financial_integrity.sql`

**الحساب `2120 Customer Refund Payables` (الشرط 2):**

- **طبيعته:** التزام متداول (دائن) يمثّل نقداً مستحقاً للعميل بسبب مستند تصحيح التزم بالاسترداد النقدي (`settlement_target='REFUND'`) بمبلغ يتجاوز الصافي المدفوع بعد التصحيح. ليس رصيد ائتمان للعميل (`2100`) ولا مصروفاً ولا وسيلة دفع. الفرق ملزم: `2100` يُستخدم فقط عند `settlement_target='CREDIT'` ولا يُصرف نقداً؛ `2120` يُستخدم فقط عند `REFUND` ولا يُستهلك في فواتير لاحقة.
- **متى ينشأ:** في نفس معاملة `VOID` أو `AMENDMENT` أو `SETTLEMENT_REVERSAL` فقط، وبشرط `settlement_target='REFUND'` ومبلغ موجب. صف واحد لكل مستند تصحيح (`UNIQUE(correction_id)`، `amount > 0`، `status='OPEN'`). قيد التصحيح نفسه هو من يقيّد دائن `2120`، و`source_type`/`source_id` مربوطان بالمستند؛ لا قيد `2120` منفصل عن مستند.
- **متى يُسوّى:** فقط عبر `process_invoice_refund_payout`، دفعة واحدة كاملة (`OPEN` → `PAID`)؛ لا دفع جزئي ولا إلغاء لالتزام مفتوح. عند الدفع: مدين `2120` / دائن حساب وسيلة الدفع، وضبط `payout_operation_id` (فريد) و`payout_method` و`paid_by/paid_at` و`audit_logs` في نفس المعاملة. تفرّد `payout_operation_id` وإعادة الطلب نفسه (`replay`) يمنعان الدفع المزدوج؛ أي عملية جديدة على التزام `PAID` تُرفض `REFUND_ALREADY_PAID`.
- **منع الحساب المكرر:** يُفحص الدليل لكل متجر أولاً. إن وُجد حساب نشط بالرمز `2120` يُستخدم كما هو دون إعادة تسمية أو تعديل؛ وإن لم يوجد يُنشأ مرة واحدة بـ`INSERT ... ON CONFLICT (store_id, account_code) DO NOTHING` في `seed_default_chart_of_accounts` فقط. وجود أكثر من صف بالرمز `2120`، أو حساب `2120` معطّل (`is_active=false`)، أو نوعه ليس التزاماً، أو التزام قائم بلا حساب نشط → يفشل الـPreflight fail-closed ولا يُنشئ/يعدّل شيئاً. لا يُستخدم `2110` في أي مسار استرداد فاتورة.
- **منع القيود غير المرتبطة:** لا تُقيِّد `2120` أي دالة غير مسارات التصحيح الثلاثة و`process_invoice_refund_payout`. كل قيد يحمل `source_type IN ('INVOICE_VOID','INVOICE_AMENDMENT','SETTLEMENT_REVERSAL')` أو `payout` مربوطاً بمستند/التزام من نفس المتجر وبنفس الفاتورة. `_assert_invoice_financial_integrity` يفشل إذا اختلف رصيد `2120` الدائن عن مجموع الالتزامات `OPEN`، أو وُجد التزام `OPEN` بلا قيد دائن، أو `PAID` بلا قيد مدين مقابل لعملية الدفع، أو قيد على `2120` بلا مصدر.
- `process_invoice_refund_payout` يرفض بـ`REFUND_ACCOUNT_MISSING` إذا لم يوجد الحساب نشطاً لحظة التنفيذ.

**اليومية:**
- `ALTER TYPE`/قيد `journal_entries.source_type` لإضافة `INVOICE_VOID`, `INVOICE_AMENDMENT`, `SETTLEMENT_REVERSAL`.
- `journal_entries.reverses_journal_entry_id UUID NULL REFERENCES journal_entries(id) ON DELETE RESTRICT` + `CHECK (id <> reverses_journal_entry_id)` + فحص نفس المتجر + ربطه بقيد `SALE` الأصلي لنفس الفاتورة.
- `_post_journal_entry`: إضافة الأنواع الثلاثة لقائمة السماح والتحقق من `reverses_journal_entry_id`.
- `validate_journal_source_same_store`: فروع الأنواع الثلاثة تربط `source_id` بـ`invoice_correction_documents(id)` وتتحقق من المتجر.

**القيود المحاسبية — الفصل بين عكس الفاتورة والمرتجع وتصحيح التعديل:**

| المستند | الطبيعة | حساب الإيراد | لماذا |
|---|---|---|---|
| بيع (`SALE`) | إثبات بيع | دائن `4000` | الإيراد الأصلي |
| إلغاء (`VOID` / `INVOICE_VOID`) | **عكس البيع نفسه**: الفاتورة لم تكن صحيحة | **مدين `4000`** بقيمة الإيراد الأصلي كاملاً، مع `reverses_journal_entry_id` = قيد `SALE` | يُلغي الإيراد في أصله؛ لا يُسجَّل مرتجعاً لأن البضاعة/المبلغ لم يُقبلَا كبيع صحيح، ولا يدخل في تقرير المرتجعات |
| تعديل (`AMENDMENT` / `INVOICE_AMENDMENT`) | **تصحيح فرق البيع**: النقص أو الزيادة | **مدين `4000`** عند نقص الإيراد، **دائن `4000`** عند زيادته، بنفس قيد `SALE` كه مرجع `reverses_journal_entry_id` | يعكس أثر التعديل في الإيراد الصافي؛ ليس مرتجعاً ولا يُدخل في `4010` |
| مرتجع مبيعات (`RETURN`، `process_sale_return` القائم) | **إعادة بضاعة فعلياً** بعد بيع صحيح | **مدين `4010` (Sales Returns)** كما هو اليوم | يبقى `4010` للمرتجعات الفعلية فقط؛ سلوكه القائم لا يتغير |

- **لماذا لا يُستخدم `4010` في `VOID`/`AMENDMENT`:** وجود قيود المرتجعات على `4010` لا يفرض استخدامه لعكس فاتورة أو تعديلها. خلط الإلغاء/التعديل في `4010` يجعل تقرير المرتجعات يشمل فواتير ملغاة ويطمس الفرق بين مرتجع حقيقي وتصحيح بيع. لذلك يُقيَّد الإلغاء/التعديل على `4000` (مطابقاً لـ§5.2 في الخطة الموحدة)، ويبقى `4010` حصراً للمرتجعات. التتبع مضمون بـ`source_type` و`source_id` و`reverses_journal_entry_id`؛ ميزان `4000` = صافي المبيعات بعد الإلغاء/التعديل، وميزان `4010` = المرتجعات الفعلية فقط.
- **منع احتساب المرتجع مرتين:** الفصل بين المسارات ليس شكلياً فقط بل متبادل الإقصاء: `VOID` و`AMENDMENT` يرفضان `INVOICE_HAS_RETURN`؛ والمرتجع يرفض الفاتورة `CANCELLED`؛ وبعد تعديل، يقرأ المرتجع الكمية السارية من `v_invoice_effective_lines` فيُسجّل `4010` مرة واحدة للكمية المعادة الفعلية فقط؛ ولا يُعكس مخزون البند مرتين لأن لكل حركة أصلية `reversal_of_movement_id` فريداً ولمستند تصحيح واحد فقط. لا يمكن للفاتورة نفسها أن تجمع عكس إيراد على `4000` ومرتجعاً على `4010` لنفس الكمية.
- `VOID`: مدين `4000` بإجمالي الفاتورة؛ دائن `1300` بالمتبقي غير المدفوع؛ ودائن `2100` (ائتمان) أو `2120` (التزام استرداد) بالصافي المدفوع. وعكس الكلفة: مدين `1200` / دائن `5000` بكلفة البنود المعكوسة. مجموع المدين = مجموع الدائن.
- `AMENDMENT`: الفرق في الإيراد على `4000` (مدين عند النقص، دائن عند الزيادة)؛ الفرق في الدين غير المدفوع على `1300`؛ الجزء الذي صار فائضاً على `2100` أو `2120`؛ فرق الكلفة على `1200`/`5000` بالاتجاه الصحيح. القيد متوازن ومربوط بقيد `SALE` الأصلي.
- `SETTLEMENT_REVERSAL`: مدين `1300` بمبلغ التخصيص المعكوس / دائن `2100` أو `2120`.
- `payout`: مدين `2120` / دائن حساب وسيلة الدفع (`1000` نقد، `1100` بنك، `1110` بطاقة، `1120` محفظة).
- `customer_ledgers`: سطر `ADJUSTMENT` لكل تصحيح بمرجع `correction_id`، وتحديث `customers.current_debt` و`credit_balance` بما يطابق التغير؛ عند `REFUND` لا يتغير `credit_balance`.

**`process_invoice_refund_payout`:**
- مالك فقط + `sales.return.settle`؛ لا صلاحية جديدة.
- `_claim_business_operation` ثم قفل الالتزام `FOR UPDATE`.
- التزام `PAID` مع نفس `operation_id` ونفس الطلب → `replayed=true` بلا قيد أو حركة جديدة. عملية جديدة على التزام `PAID` → `REFUND_ALREADY_PAID`.
- يضبط `status='PAID'` و`payout_operation_id` و`payout_method` و`paid_by/paid_at`، ويكتب `audit_logs` في نفس المعاملة.

**`_assert_invoice_financial_integrity`** (تستدعى في نهاية كل RPC مالي):
- تطابق `total_amount` مع مجموع البنود السارية.
- `net_paid = Σ allocations − Σ reversal_lines`؛ تطابق `paid_amount/remaining_amount/status`.
- لا تخصيص معكوس مرتين؛ لا مستند `REFUND` بلا التزام؛ لا التزام بلا مستند/قيد.
- توازن كل قيد؛ رصيد `2120` يساوي مجموع الالتزامات المفتوحة؛ المخزون مطابق للحركات.
- أي خلل يرفع `INVOICE_FINANCIAL_INTEGRITY_VIOLATION` ويُلغى كل شيء.

### المرحلة 3 — التعارضات و`QUEUED` وإيصال النتيجة ومنع إعادة الإرسال

**migrations:**
8. `20261218120000_phase_a_c4_2_conflict_detection_and_outcomes.sql`
9. `20261218120100_phase_a_c4_2_invoice_conflict_resolution.sql`
10. `20261218120200_phase_a_c4_2_terminal_outbox_states.sql`

**كشف `INVOICE` بالإصدارات:**
- **نُقل هذا الكشف إلى المرحلة 1 في تصحيحات 2026-12-19** لثلاثة RPCs: `process_invoice_void` و`process_invoice_amendment` و`process_invoice_settlement_reversal`، وكذلك مسار المرتجع. التسجيل يعيد نتيجة منظمة بدلاً من رفع استثناء حتى يُحفظ صف التعارض.
- اختلاف أي من `expected_billing_version` أو `expected_settlement_version` → `_record_sync_conflict(..., 'INVOICE', ...)` بلا أي كتابة، برمز `INVOICE_BILLING_VERSION_CHANGED` أو `INVOICE_SETTLEMENT_VERSION_CHANGED`، مع `local_record_json` = المتوقع و`remote_record_json` = الحالة الحالية بعد تنقية C2 (أُضيف الإصداران إلى allowlist).
- في `process_sale_return_pre_accounting`: اختلاف `expected_billing_version` → `INVOICE` برمز `INVOICE_BILLING_VERSION_CHANGED`، والفاتورة الملغاة → `INVOICE_VOIDED_AFTER_BASE_STATE`. الفاتورة المعدّلة تتطلب `expected_billing_version` وإلا رُفض الطلب برمز `INVOICE_BASE_VERSION_REQUIRED`. اختلاف `settlement_version` وحده لا يرفض مرتجعاً صحيحاً.
- في الدفع: لا تعارض لمجرد اختلاف `settlement_version`؛ يسري كشف C3 القائم عبر `expected_remaining_amount`/`expected_customer_debt`.
- `_record_sync_conflict` القائم هو المسؤول عن `PENDING` مقابل `QUEUED`؛ لا تغيير على دلالاته.

**فتح `QUEUED` (الشرط 4):**
دالة داخلية وحيدة `_open_next_queued_conflict(p_store_id, p_table_name, p_record_uuid, p_actor)` تُستدعى في **نفس معاملة** حل/إلغاء التعارض:
1. تقفل التعارض الحالي/التالي `FOR UPDATE` بترتيب `created_at, id`، وتتحقق أنه `QUEUED`.
2. تحوّله إلى `PENDING` وتحدّث `outbox` المرتبط إن وُجد.
3. تكتب `sync_conflict_events` (`CONFLICT_OPENED`, status_before=`QUEUED`, status_after=`PENDING`) و`audit_logs` (`CONFLICT_OPENED`).
4. لا تُفوّت أي صف `QUEUED`؛ لا يتحول أكثر من صف واحد إلى `PENDING` لنفس الهدف.
5. re-checks أن الهدف ما زال يحمل فهرس `PENDING` الوحيد.

**`resolve_invoice_conflict`:**
- جهاز مسجّل + مالك + `sync.manage` + صلاحية العملية المحجوبة.
- claim بعملية الحل `resolution_operation_id` مرة واحدة مع hash للطلب كاملاً.
- قفل التعارض `FOR UPDATE`، والتأكد أنه `PENDING` (رفض `CONFLICT_NOT_PENDING` لغير ذلك).
- تنفيذ الإجراء الصحيح داخلياً بـ`already_claimed=true`: إلغاء/تعديل/عكس تسوية وفق العملية المحجوبة، أو رفض الحل إن لم يوجد تصحيح قابل للتطبيق (يوجَّه المالك إلى `cancel_sync_conflict`).
- تحديث التعارض إلى `RESOLVED` مع `resolved_by/resolved_at/resolution_request_hash/resolution_operation_id`، وكتابة `sync_conflict_events` و`audit_logs` (`CONFLICT_RESOLVED`) و`sync_operation_outcomes`.
- استدعاء `_open_next_queued_conflict`.
- إعادة نفس `resolution_operation_id` بنفس الطلب → `duplicate=true` بلا حدث/قيد/حركة جديدة. اختلاف الطلب → رفض `23505`.

**`cancel_sync_conflict`:**
- مالك + `sync.manage` فقط؛ سبب 20–500 حرفاً ورمز من قائمة C1: `DUPLICATE_OPERATION`, `STALE_DEVICE_STATE`, `SUPERSEDED_BY_LATER_OPERATION`, `INVALID_BUSINESS_INTENT`, `OTHER_WITH_EXPLANATION`.
- التعارض `PENDING` فقط. لا يُلغى تعارض طُبّق أثره (رفض `CONFLICT_OPERATION_ALREADY_APPLIED`).
- يضبط `CANCELLED` و`cancellation_reason_code` وملاحظات السبب وإصدار الحل، ويحدّث `sync_outbox` المرتبط إلى `CANCELLED` دون حذف الحمولة، ويكتب `sync_conflict_events` و`audit_logs` و`sync_operation_outcomes`، ثم يفتح التالي `QUEUED`.

**الإيصال ومنع إعادة الإرسال (الشرط 5):**
- جدول `sync_operation_outcomes(store_id, operation_id, status, conflict_id, resolution_operation_id, updated_at)` فريد `(store_id, operation_id)`؛ `status IN ('RESOLVED','CANCELLED')` (أو `CONFLICT`/`PENDING` كحالة انتظار عند الحاجة، بلا إرباك للنهائية).
- RPC قراءة `get_sync_operation_outcome(p_store_id, p_operation_id, p_device_id, p_device_token)` محصور بجهاز/مستخدم العملية؛ يعيد الحالة النهائية فقط.
- `sync_outbox` الخادم: توسيع CHECK ليشمل `RESOLVED` و`CANCELLED`؛ `apply_outbox_operation` يرفض صراحة أي صف بهاتين الحالتين (`TERMINAL_OPERATION`) ولا يحذفه ولا يعيد تنفيذه.
- طبقة المزامنة المحلية في التطبيق (بدون UI): توسيع CHECK في SQLite لـ`sync_outbox` و`sync_operations` حيث تنطبق (`atack_database.dart`)، وإضافة `RESOLVED`/`CANCELLED` إلى `OfflineStore` و`SyncEngine`، ومنع اختيار صفوفهما في `get_unsynced_records`/دفعات الإرسال، والاستعلام عن `get_sync_operation_outcome` قبل أي إعادة إرسال لعملية `CONFLICT`. استقبال النتيجة النهائية يثبّتها محلياً ولا يعيد الإرسال، بما في ذلك بعد إعادة تشغيل التطبيق.
- لا يمنح الجهاز حق الحل؛ القراءة فقط لحالة عمليته.

**السبب في وجود الجزء المحلي:** الشرط 5 لا يمكن إثباته على الخادم وحده لأن العميل الحالي يعيد إرسال `CONFLICT`/`FAILED` بعد إعادة التشغيل. لذلك يتضمن تنفيذ المرحلة 3 هذه التعديلات المحلية المحدودة، دون أي شاشة جديدة.

---

## 4. الصلاحيات والتدقيق والـIdempotency

- لا تغيير في `role_permissions` ولا منح/سحب أي صلاحية للبائع أو المالك (الشرط 6).
- دالة داخلية جديدة `_require_active_store_owner(p_store_id)` تُستخدم في كل RPC تصحيحي/استرداد/حل تعارض، قبل/مع فحص صلاحية المجال. البائع الذي يملك `sales.write`/`sales.void` يُرفض `42501`.
- صلاحيات المجال لكل مسار كما في §7.1 من الخطة الموحدة.
- كل كتابة ناجحة تكتب `audit_logs` داخل نفس المعاملة؛ فشل التدقيق يُفشل العملية كاملة (لا `EXCEPTION WHEN OTHERS` يبتلع الخطأ).
- `operation_id` + `request_hash` يمنعان إعادة التطبيق باختلاف الحمولة؛ إعادة نفس الطلب تعيد `replayed=true` بلا أي أثر ثانٍ.
- لا حذف ولا تعديل لمستندات التصحيح ومراجعاتها وسطور العكس والالتزامات والأحداث والسجلات.

---

## 5. ترتيب الأقفال

يُطبَّق الترتيب القانوني في الخطة الموحدة §9.1 على كل RPC جديد:

`store_sync_counters` → `processed_operations` → `sync_conflicts` → `invoices` → `invoice_items` → `payment_allocations` → `customer_payments` (قراءة/قفل) → `invoice_correction_documents` (إدراج) → `products` → `stock` → `customers` → `customer_ledgers/general_ledger/journal_entries` → `invoice_refund_obligations` → `audit_logs/sync_conflict_events/sync_operation_outcomes`.

- تُستخدم `_lock_store_sync_counter` و`_claim_business_operation` القائمتان من C4.1 بلا إعادة كتابة.
- كل مسار قديم يمسّ صفاً تجارياً/مالياً يأخذ العدّاد أولاً (منجز في C4.1 للمسارات الخمسة؛ أي مسار إضافي يُكتشف يُوقف الإغلاق).
- `resolve_invoice_conflict` و`cancel_sync_conflict` يأخذان العدّاد أولاً ثم صف التعارض ثم الفاتورة/البنود، خلافاً لترتيب §9.1 الذي يضع `sync_conflicts` بعد `processed_operations` وقبل `invoices` — وهذا هو نفسه.

---

## 6. الاختبارات (تُكتب وتُشغَّل في مرحلة التنفيذ)

بيئة الاختبار: PostgreSQL 16.16 مع `pgcrypto`، وأدوار `anon`/`authenticated`/`service_role`، وschema `auth` مع `auth.uid()`، وقاعدة اختبار معزولة تُطبَّق عليها سلسلة migrations كاملة. اختبارات التزامن بجلستين حقيقيتين وجهازين مسجّلين. كل ملف SQL يعمل داخل معاملة وينتهي بـ`ROLLBACK` ما لم يُنص على خلاف ذلك.

### 6.1 ملفات الاختبار المخططة

| الملف | المرحلة | ما يغطيه |
|---|---|---|
| `tests/phase-a-c4-2-lifecycle-regression.sql` | 1 | الإلغاء، التعديل، الإصدارات، البنود السارية، العكس المخزني، منع العكس المزدوج، الصلاحيات، rollback، تصنيف الـPreflight للروابط القابلة/غير القابلة للإثبات دون تعديل التاريخي |
| `tests/phase-a-c4-2-integration-regression.sql` | 1 | عدم كسر البيع والدفع والمرتجع القائمين؛ `settlement_version`؛ قراءة البنود السارية؛ `2110` وسلوك المرتجعات دون تغيير؛ `process_purchase_return` دون تغيير؛ فصل `4010` (مرتجع) عن `4000` (إلغاء/تعديل) |
| `tests/phase-a-c4-2-accounting-regression.sql` | 2 | القيود المتوازنة، دورة حياة `2120` (نشوء/تسوية/منع التكرار/منع قيد بلا مصدر)، `4000` للإلغاء/التعديل و`4010` للمرتجع فقط، الائتمان مقابل الاسترداد، `customer_ledgers`، `payout`، rollback |
| `tests/phase-a-c4-2-conflict-queue-regression.sql` | 3 | كشف `INVOICE` بالإصدارات، `PENDING`/`QUEUED`، فتح التالي بالترتيب، عدم فقدان تعارض، `resolve`/`cancel`، replay واختلاف hash |
| `tests/phase-a-c4-2-terminal-outbox-regression.sql` | 3 | `RESOLVED`/`CANCELLED` على الخادم، رفض `apply_outbox_operation`، `sync_operation_outcomes`، عدم إعادة الإرسال بعد إعادة المحاولة/المزامنة |
| `tests/phase-a-c4-2-two-session-concurrency.sh` | 2–3 | تعديل/إلغاء متزامنان، دفع مع تعديل/إلغاء، مرتجع مع إلغاء، حل تعارض مع حل آخر، C4 مع مسار قديم |
| `tests/phase-a-c4-2-migration-replay.sh` | 1–3 | تطبيق chain كامل على قاعدة فارغة ثم إعادة التطبيق؛ idempotent؛ لا تغيير بيانات/قيود |
| `test/phase_a_c4_2_sync_terminal_test.dart` (أو ضمن `apps/atack_plus_app/test/`) | 3 | حالات Outbox المحلية النهائية، عدم الإرسال بعد إعادة التشغيل، استعلام النتيجة، عدم إرسال `CONFLICT` المحلول |

### 6.2 الحالات الإلزامية ومخرجات القبول

**أ. دورة الحياة (المرحلة 1):**

| # | الحالة | النتيجة المقبولة |
|---|---|---|
| L1 | إلغاء فاتورة غير مدفوعة بإصدارين صحيحين | `status='CANCELLED'`, `remaining=0`, `billing_version+1`, `settlement_version+1`، حركة `RETURN_IN` واحدة لكل حركة `OUT` أصلية مع `reversal_of_movement_id` و`correction_id`، مخزون مطابق، قيد `INVOICE_VOID` متوازن ومربوط بقيد `SALE` |
| L2 | إلغاء فاتورة مدفوعة جزئياً/كلياً مع `REFUND` ثم مع `CREDIT` | عكس كل التخصيصات بسطور كاملة؛ `REFUND` ينشئ التزاماً و`2120`؛ `CREDIT` يزيد `credit_balance` و`2100`؛ لا تعديل على الدفعات/التخصيصات الأصلية |
| L3 | إلغاء فاتورة عليها مرتجع / ملغاة / معدّلة | رفض `INVOICE_HAS_RETURN` / `INVOICE_ALREADY_CANCELLED` / `INVOICE_HAS_AMENDMENT`؛ صفر تغيير في كل الجداول |
| L4 | تعديل كمية (زيادة ونقصان) | حركة تصحيحية واحدة للبند في المستند؛ الكمية السارية من `v_invoice_effective_lines`؛ الكلفة الأصلية؛ `billing_version+1`, `settlement_version+1`؛ الإجمالي والمتبقي/الدين صحيحان |
| L5 | تعديل سعر وخصم | لا حركة مخزون؛ فرق الإيراد على `4000` بالاتجاه الصحيح (مدين عند النقص، دائن عند الزيادة)؛ لا استخدام لـ`4010`؛ قيد متوازن مربوط بقيد `SALE`؛ الإصداران +1 |
| L6 | إضافة بند وحذف بند وتغيير `product_id` | الإضافة/الحذف يُسجَّلان في `invoice_line_revisions` و`v_invoice_effective_lines` مع حركة `OUT`/`RETURN_IN`؛ `invoice_items` الأصلية باقية؛ تغيير المنتج مرفوض `INVOICE_LINE_PRODUCT_IMMUTABLE`؛ تغيير الوحدة مرفوض |
| L7 | تعديل بلا تغيير / حذف كل البنود | رفض `INVOICE_EMPTY_AMENDMENT` / `INVOICE_EMPTY_INVOICE`؛ صفر كتابة |
| L8 | فائض بعد تعديل فاتورة مسددة (`CREDIT` و`REFUND`) | `net_paid` صحيح، الحالة `PAID`، `remaining=0`، الفائض إلى `2100` أو التزام `2120`، عكس التخصيصات اللازمة كاملةً بلا تعديل الدفعة |
| L9 | عكس تسوية مستقلة لدفعة موزعة على عدة فواتير | يُعكس تخصيص الفاتورة المستهدفة فقط؛ الفواتير الأخرى والدفعة الأصلية بلا تغيير؛ `remaining` يستعيد المستحق؛ `settlement_version+1` |
| L10 | منع عكس الحركة مرتين | محاولة عكس الحركة الأصلية عبر مستندين أو إعادة المستند → رفض عبر `uq_stock_movements_reversal_of`/trigger؛ صفر حركة إضافية |
| L11 | إصدار قديم/فاتورة قديمة بلا ربط مخزون | preflight يصنّف الصف `UNPROVABLE` بالسبب (`AMBIGUOUS_MULTIPLE_ITEMS`/`QTY_MISMATCH`/`NO_MOVEMENT`/…)، والإلغاء/التعديل مرفوض بـ`INVOICE_STOCK_LINK_UNPROVABLE`؛ صفر تعديل على الصفوف التاريخية |
| L12 | إعادة العملية نفسها ونفس الحمولة | `replayed=true`؛ صفر مستند/حركة/قيد/تدقيق ثانٍ |
| L13 | إعادة استخدام `operation_id` بحمولة مختلفة | رفض `23505`؛ صفر كتابة؛ المستند الأصلي سليم |
| L14 | فشل `audit_logs` أو `stock_movements` أو `_post_journal_entry` (trigger اختبار) | فشل RPC كامل؛ لا مستند/حركة/قيد/تحديث فاتورة/عميل/claim؛ القيود السابقة سليمة |
| L15 | بائع يملك `sales.write`/`sales.void` يحاول إلغاءً/تعديلاً/عكساً | رفض `42501`؛ لا تغيير؛ لا صلاحية جديدة تُمنح |
| L16 | تصنيف الـPreflight وتشغيله قبل DDL على بيانات تاريخية مختلطة | كل حركة/بند في تصنيف واحد بسبب محدد؛ `PROVABLE` يتحقق فقط عند الشروط الكاملة؛ `UNPROVABLE` معزول بسببه؛ hash/عدد صفوف الجداول التاريخية قبل وبعد متطابقان (قراءة فقط)؛ لا backfill تلقائي |
| L17 | فصل مسارات العكس | إلغاء/تعديل فاتورة عليها مرتجع → `INVOICE_HAS_RETURN`؛ مرتجع على فاتورة ملغاة → رفض؛ لا قيد على `4010` من `VOID`/`AMENDMENT`؛ لا قيد على `4000` من مرتجع؛ الكمية/الإيراد لا يُعكسان مرتين |

**ب. التكامل مع القائم (المرحلة 1–2):**

| # | الحالة | النتيجة المقبولة |
|---|---|---|
| I1 | بيع جديد | `invoice_item_id` مكتوب لكل حركة `OUT`؛ `billing_version=1`, `settlement_version=1`؛ الفاتورة والدفع واليومية كما قبل |
| I2 | دفع جديد على فاتورة | `settlement_version+1` لكل تخصيص؛ توزيع الدفعة القديم وكشف C3 القديم دون تغيير؛ دفعتان صحيحتان ما زالتا تُطبَّقان |
| I3 | مرتجع بيع على فاتورة معدّلة/قائمة | يقرأ الكمية السارية من `v_invoice_effective_lines`؛ يرفض تجاوز الكمية؛ `settlement_version+1`؛ حساب `2110` و`OWNER_SETTLEMENT` ومنطق `process_sale_return` دون تغيير |
| I4 | `process_customer_return_settlement` و`process_purchase_return` | توقيعات وسلوك واختباراتهما القائمة تمر دون تغيير |

**ج. المحاسبة والاسترداد (المرحلة 2):**

| # | الحالة | النتيجة المقبولة |
|---|---|---|
| A1 | فحص `2120` قبل التنفيذ ومنع التكرار | الترحيل يتحقق من وجوده؛ يُنشئ الناقص فقط بـ`ON CONFLICT (store_id, account_code) DO NOTHING`؛ لا صف ثانٍ بالرمز `2120`؛ لا يعدّل/يفعّل حساباً معطلاً؛ preflight يفشل عند تعارض |
| A2 | توازن كل قيد بعد كل سيناريو | `total_debit = total_credit`؛ قيد واحد لكل `(store_id, source_type, source_id)`؛ ربط `reverses_journal_entry_id` بقيد `SALE` الصحيح |
| A3 | `VOID` و`AMENDMENT` و`SETTLEMENT_REVERSAL` محاسبياً | `VOID`/`AMENDMENT`: `4000` لعكس/تصحيح الإيراد و`reverses_journal_entry_id` لقيد `SALE`؛ `1200`/`5000` لكلفة المخزون؛ `1300` للذمم؛ `2100` للائتمان؛ `2120` للاسترداد؛ لا استخدام لـ`4010` في الإلغاء/التعديل ولا لـ`2110` |
| A4 | `process_invoice_refund_payout` | مدين `2120` / دائن وسيلة الدفع؛ `PAID` مع `payout_operation_id`؛ إعادة نفس العملية `replayed=true`؛ عملية جديدة `REFUND_ALREADY_PAID` |
| A5 | فشل `payout` (قيد/تدقيق) | rollback كامل؛ الالتزام يبقى `OPEN`؛ لا قيد ناقص؛ إعادة المحاولة بعد الإصلاح تنجح مرة واحدة |
| A6 | فحص التكامل `_assert_invoice_financial_integrity` | يرفض `INVOICE_FINANCIAL_INTEGRITY_VIOLATION` عند أي خلل مُدخل (test trigger/بيانات)؛ رصيد `2120` = مجموع الالتزامات المفتوحة |
| A7 | سلامة أرصدة العميل والمخزون | `current_debt` و`credit_balance` و`customer_ledgers` متطابقة؛ `stock` = مجموع الحركات؛ لا حركة يتيمة |
| A8 | فصل الإلغاء/التعديل عن المرتجع | بعد بيع ثم تعديل ثم مرتجع: `4010` يساوي المرتجع الفعلي مرة واحدة فقط، و`4000` يساوي صافي المبيعات بعد التعديل؛ لا تداخل في الكمية المعكوسة؛ كل قيد مصدره مستند واحد |
| A9 | دورة حياة `2120` | التزام `OPEN` واحد لكل مستند `REFUND` وقيد دائن واحد؛ `payout` مرة واحدة يحوّله `PAID` بقيد مدين واحد؛ رصيد `2120` = مجموع الالتزامات `OPEN` في كل لحظة؛ لا قيد على `2120` بلا مستند/التزام؛ إعادة الدفع/دفع جزئي/قيد يدوي مباشر مرفوضة أو تكشفها `_assert_invoice_financial_integrity` |

**د. التعارضات والمزامنة (المرحلة 3):**

| # | الحالة | النتيجة المقبولة |
|---|---|---|
| C1 | إلغاء/تعديل بإصدار متوقع قديم | `INVOICE` برمز `INVOICE_BILLING_VERSION_CHANGED` أو `INVOICE_SETTLEMENT_VERSION_CHANGED`؛ صفر كتابة؛ لقطة `expected`/`current` وفق allowlist C2 |
| C2 | مرتجع بعد تعديل بنود/إلغاء | تعارض `INVOICE` بالرمز المناسب؛ مرتجع صحيح مع اختلاف `settlement_version` وحده لا يُرفض |
| C3 | دفع مع اختلاف `settlement_version` | لا تعارض لمجرد النسخة؛ سلوك C3 القائم محفوظ |
| C4 | تعارض ثانٍ لنفس الهدف أثناء وجود `PENDING` | الصف الجديد `QUEUED`؛ لا يظهر `PENDING` ثانٍ؛ لا يُفقد أي تعارض |
| C5 | حل `PENDING` وفتح `QUEUED` التالي | داخل نفس المعاملة: `RESOLVED` + حدث `CONFLICT_RESOLVED` + `audit_logs` + الهدف `PENDING` التالي بترتيب `created_at, id` + `CONFLICT_OPENED`؛ لا يفقد أي صف `QUEUED` |
| C6 | إلغاء تعارض مع فتح التالي | `CANCELLED` + سبب صالح 20–500 + `cancellation_reason_code` من القائمة + `sync_conflict_events` + `audit_logs` + فتح التالي؛ لا تطبيق للعملية |
| C7 | `resolve_invoice_conflict` بجهاز/مالك غير صحيح أو بائع | رفض `42501` أو فحص الجهاز؛ لا تغيير؛ لا صلاحيات جديدة |
| C8 | إعادة نفس `resolution_operation_id` والطلب | `duplicate=true`؛ لا حدث/قيد/حركة/فتح `QUEUED` ثانٍ؛ اختلاف الطلب يُرفض |
| C9 | حل لا يوجد له تصحيح قابل للتطبيق | رفض واضح وتوجيه إلى `cancel_sync_conflict`؛ لا تعارض يُغلق عبثاً |
| C10 | `RESOLVED`/`CANCELLED` على `sync_outbox` | حالة مقبولة في CHECK؛ `apply_outbox_operation` يرفض `TERMINAL_OPERATION`؛ لا حذف ولا إعادة تنفيذ |
| C11 | إيصال النتيجة للجهاز وإعادة المحاولة بعد إعادة التشغيل | `get_sync_operation_outcome` يعيد الحالة النهائية لجهاز العملية فقط؛ العميل يثبّتها محلياً ولا يعيد إرسالها؛ لا قيد/حركة/دفعة جديدة |
| C12 | `sync_conflicts` و`sync_conflict_events` غير قابلة للحذف/التعديل | trigger القائم يرفض أي تعديل على اللقطات/الهوية؛ لا تعديل من C4.2 |

**هـ. التزامن وإعادة الترحيل (المرحلة 2–3):**

| # | الحالة | النتيجة المقبولة |
|---|---|---|
| T1 | تعديلان/إلغاءان متزامنان على الفاتورة نفسها | فائز واحد؛ الثاني لا يكتب مستنداً/قيداً/حركة؛ حصوله على تعارض/رفض متسق؛ لا Deadlock |
| T2 | دفع + تعديل/إلغاء بترتيبي وصول | لا ضياع دفعة ولا خصم مزدوج؛ النتيجة وفق الترتيب؛ تعارض/رفض بلا تطبيق جزئي عند التعارض |
| T3 | مرتجع + إلغاء بترتيبي وصول | أحدهما ينجح؛ الآخر يرفض `INVOICE_HAS_RETURN`/تعارض `INVOICE`؛ لا عكس مخزون مزدوج ولا قيد مكرر |
| T4 | حل تعارض + حل تعارض آخر لنفس الهدف | واحد `PENDING` فقط يفوز؛ الثاني يُرفض/يُعيد النتيجة؛ `QUEUED` يُفتح مرة واحدة |
| T5 | C4 مع `apply_outbox_operation`/`soft_delete_record`/`resolve_sync_conflict` | لا Deadlock؛ انتظار العدّاد ثم الإكمال؛ لا كتابة جزئية ولا صف بلا change-log |
| R1 | قاعدة فارغة + chain كامل ثم إعادة التطبيق | كل migration idempotent حيث صُممت؛ لا بيانات/قيود مكررة أو مفقودة؛ الاختبارات تبقى خضراء |
| R2 | اختبارات C3/C2/المحاسبة/المرتجعات/التزامن القائمة | تمرّ على الرأس الجديد دون تعديل متوقع في سلوكها؛ أي فشل يوقف المرحلة |

### 6.3 أوامر التشغيل (تُنفَّذ في مرحلة التنفيذ فقط)

```bash
# بعد تطبيق chain على قاعدة اختبار معزولة
psql -X -v ON_ERROR_STOP=1 -f tests/phase-a-c4-2-lifecycle-regression.sql
psql -X -v ON_ERROR_STOP=1 -f tests/phase-a-c4-2-integration-regression.sql
psql -X -v ON_ERROR_STOP=1 -f tests/phase-a-c4-2-accounting-regression.sql
psql -X -v ON_ERROR_STOP=1 -f tests/phase-a-c4-2-conflict-queue-regression.sql
psql -X -v ON_ERROR_STOP=1 -f tests/phase-a-c4-2-terminal-outbox-regression.sql
bash tests/phase-a-c4-2-two-session-concurrency.sh
bash tests/phase-a-c4-2-migration-replay.sh
# ثم اختبارات C4.1 وC3/C2 والمحاسبة القائمة على نفس الرأس
```

لا يُشغَّل أي أمر على قاعدة المشروع أو Staging/Production. الاختبارات محلية فقط.

---

## 7. معايير الخروج لكل مرحلة

**المرحلة 1:**
- preflight لا يغيّر صفاً ويرفض الحالة غير الآمنة قبل DDL؛ كل صف تاريخي مصنّف بسبب واضح؛ صفر backfill أو تعديل تاريخي.
- كل حالات L1–L15 وI1–I4 تمر على PostgreSQL 16.
- لا مسار كتابة يدخل صفاً تجارياً دون قفل العدّاد أولاً.
- اختبارات C4.1 وC3/C2/المحاسبة/المرتجع القائمة تمر.
- لا تعديل على سلوك `2110` أو `process_customer_return_settlement` أو `process_purchase_return`.

**المرحلة 2:**
- A1–A9 تمر؛ `2120` أُنشئ فقط عند نقصه وفُحص عند الدفع، ولا قيد عليه بلا مصدر، ورصيده = مجموع الالتزامات المفتوحة.
- `VOID`/`AMENDMENT` على `4000` فقط و`4010` للمرتجعات الفعلية فقط؛ لا احتساب مزدوج بين المسارات.
- كل قيود التصحيح متوازنة ومربوطة ومصدرها مستند من نفس المتجر.
- لا التزام `OPEN/PAID` بلا مستند/قيد، ولا فرق بين الالتزامات المفتوحة ورصيد `2120`.
- T1–T3 تمر.

**المرحلة 3:**
- C1–C12 وT4–T5 تمر.
- لا تعارض يُفقد، ولا `PENDING` مزدوج، وفتح `QUEUED` ذرّي وبالترتيب.
- `RESOLVED`/`CANCELLED` نهائية على الخادم وفي طبقة المزامنة المحلية؛ لا إعادة إرسال حتى بعد إعادة التشغيل/المزامنة.
- `resolve_sync_conflict` العامة وسلوك C3 محفوظان دون تغيير.
- R1–R2 تمر؛ `flutter analyze` و`flutter test` (للجزء المحلي من المرحلة 3) لا تتأثر سلباً.

**بوابة ما بعد المراحل الثلاث (تبقى مفتوحة ولا تُغلق بهذه الخطة):**
- Production Acceptance لـC4.1 يبقى مفتوحاً.
- لا دمج إلى `main`، ولا نشر، ولا تطبيق على Staging/Production، ولا Flutter UI.
- preflight على نسخة Backup/Staging معتمدة للقراءة فقط، ومراجعة `BLOCKED`.
- اختبار Supabase Auth الحقيقي على Staging ورفض البائع.
- تقرير C4.2 النهائي ومراجعة مستقلة.

---

## 8. قرارات مطلوبة ضمن الموافقة الواحدة

الخطة مكتملة، وهذه النقاط مثبتة فيها وللتأكيد عند الاعتماد:

1. **الاعتماد الواحد** يعني بدء المرحلة 1 ثم 2 ثم 3 ضمن الحدود أعلاه، بلا تطبيق على قاعدة المشروع، وبلا دمج/نشر.
2. **حساب عكس الإيراد:** `VOID`/`AMENDMENT` يعكسان/يصححان الإيراد على `4000` مع ربط `reverses_journal_entry_id` بقيد `SALE`؛ و`4010 Sales Returns` يبقى حصراً للمرتجعات الفعلية القائمة (`process_sale_return`). الفصل ملزم لمنع خلط الفواتير الملغاة بتقرير المرتجعات ولمنع الاحتساب المزدوج، وهو تصحيح لمسودة سابقة اقترحت `4010`.
3. **`2120`:** التزام متداول للاسترداد النقدي فقط (`settlement_target='REFUND'`)؛ ينشأ التزام واحد لكل مستند تصحيح، ويُسوّى كاملاً مرة واحدة عبر `process_invoice_refund_payout`؛ لا يُنشأ حساب مكرر ولا قيد بلا مصدر؛ `OPEN` عبر حسابات أخرى أو `2110` ممنوع؛ preflight/الدفع يفشلان fail-closed.
4. **ربط البنود التاريخية بحركات المخزون:** التحقق حصراً بالشروط القابلة للإثبات في §3 (المرحلة 1)؛ `UNPROVABLE` يُعزل بسببه ولا يُعدَّل؛ لا backfill تلقائي لأي صف تاريخي، وربط `PROVABLE` لاحقاً خطوة منفصلة صريحة خارج المراحل.
5. **الجزء المحلي من المرحلة 3:** تعديل حالات Outbox في SQLite/OfflineStore/SyncEngine ضروري لإثبات الشرط 5، دون أي UI جديد. إن رُفض، يبقى الشرط 5 غير مكتمل على مستوى التطبيق.
6. **قاعدة المخزن الواحد:** تبقى قاعدة تشغيلية (فحص `WRONG_REFERENCE` ومنع ربط غير الرئيسي) بلا قيد جديد على التحويلات/المواقع الإضافية.
7. **المرتجعات:** تُربط فقط بـ`v_invoice_effective_lines` و`settlement_version`؛ لا يُعاد تنفيذها ولا يتغير سلوك `2110`.

عند الموافقة على هذه الوثيقة تبدأ المرحلة 1، ولا تُنفَّذ أي كتابة قبل ذلك.
