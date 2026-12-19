# خطة C4 الموحّدة — Revision 4 (التدقيق والتصميم فقط)

**الحالة:** Revision 4 هو أساس التدقيق والتصميم (2026-12-15). **C4.1 مغلقة إدارياً (نطاق منفذ ومختبر محلياً)؛ C4.1 Production Acceptance مفتوح** (قرار المالك 2026-12-18، §20). **C4.2 Phase 1 منفذة محلياً وتصحيحات مراجعتها منفذة؛ القبول المستقل مفتوح، والمرحلة 2 لم تبدأ** (§21). لم يُجرَ دمج إلى `main`، ولا نشر، ولا تطبيق migrations على قاعدة المشروع. **Flutter UI: لم يبدأ. Production: غير مصرح به.**
**الفرع:** `work/phase-a-foundation` (C4.2 Phase 1 عند `589e7ff` مع التزام التصحيحات فوقه؛ C3 عند `c8d6682`؛ C4.1 عند `0bd7be1`).
**التاريخ:** 2026-12-15 (التصميم)؛ 2026-12-17 (تحديث حالة C4.1)؛ 2026-12-18 (checkpoint: Commit وPush)؛ 2026-12-19 (تنفيذ C4.2 Phase 1 وتصحيحات المراجعة).
**المرجع:** C1 المعتمد (`docs/PHASE_A_CONFLICT_CONTRACT.md`)، C2 وC3 المنفّذان، ومراجعات C4 من 1 إلى 3، وتوضيحات المالك في مراجعة 4.

> **قاعدة النطاق:** كل ما في هذه الوثيقة تصميـم مقترح حتى موافقة المالك الصريحة. البنود المعلّمة «مُتحقَّق منه» تلخّص الكود الفعلي، وليست إذناً بالتنفيذ. الاستثناء المسجّل هو تنفيذ C4.1 المحلي المحدود في §17 (تقوية ترتيب الأقفال وPreflight واختباراته)، وهو ملتزم ومرفوع عند `0bd7be1` وغير مقبول بعد.

---

## 0. ملخص القرارات المعمارية في Revision 4

| # | القرار | النتيجة |
|---|---|---|
| D4-01 | **مخزن واحد تشغيلياً** | تُحسب تصحيحات الفواتير على مخزن المتجر الرئيسي/الافتراضي الواحد. لا يُضاف منطق تعدد مخازن. يُحذف رمز `MULTI_LOCATION` من C4. فحص الموقع يبقى فحص سلامة: أي حركة أصلية في موقع مختلف تُصنّف `WRONG_REFERENCE` وتوقف الربط الآلي. |
| D4-02 | **ربط حركة المخزون ببند الفاتورة** | تعديل مسار البيع ليُسجّل `invoice_item_id` لكل حركة `OUT` جديدة. لا ربط تخميني للبيانات القديمة. |
| D4-03 | **فهارس الحركات** | فهرس فريد للحركة الأصلية لكل بند، وفهرس فريد لجزء التصحيح داخل المستند، وفهرس فريد `reversal_of_movement_id` يمنع عكس الحركة نفسها مرتين. |
| D4-04 | **إصدارات الفاتورة** | تبدأ الإصدارات من `1`، وليست من `0`. `billing_version` لتغييرات البنود والإلغاء، و`settlement_version` للمدفوعات والتسويات والمرتجعات والأثر المالي للتصحيح. الفواتير القديمة تُرحّل إلى `1`. |
| D4-05 | **نموذج مستندات التصحيح** | جدول رأس واحد `invoice_correction_documents` لكل أنواع `VOID` و`AMENDMENT` و`SETTLEMENT_REVERSAL`، مع جداول بنود تابعة. لا يوجد جدول رأس مستقل لتسويات الإلغاء والاسترداد. |
| D4-06 | **الالتزام بالاسترداد** | لا يوجد حساب عام للاسترداد في الدليل الحالي. يُقترح إضافة `2120 Customer Refund Payables` في C4.1. لا يُستخدم `2110` لأنه مخصص لمرتجعات العملاء المجهولين فقط. |
| D4-07 | **سياسة بنود الفاتورة** | السماح بإضافة بند وحذفه وتغيير الكمية والسعر. **لا يُسمح بتغيير المنتج في بند قائم**. تُرفض التعديلات إذا وُجد مرتجع على الفاتورة. |
| D4-08 | **الصلاحيات** | C4 للمالك فقط مع صلاحية المجال. فحص صلاحية المجال وحده غير كافٍ لأن دور `cashier` يملك `sales.write` و`sales.void` فعلياً. |
| D4-09 | **ترتيب الأقفال** | كل مسار يكتب بيانات مالية أو مخزون يجب أن يأخذ قفل `store_sync_counters` أولاً. توجد مسارات قديمة لا تفعل ذلك ويجب تقويتها في C4.1 قبل اعتماد التزامن. |
| D4-10 | **نهائية Outbox** | `RESOLVED` و`CANCELLED` حالتان نهائيتان. تُحفظ الحمولة ولا تُعاد العملية للإرسال. `CONFLICT` حالة انتظار فقط. |

---

## 1. ما تم التحقق منه في الكود الفعلي

### 1.1 إنشاء البيع وحركات المخزون

- `process_sale_invoice_pre_accounting` في `20261214130000_phase_a_c3_conflict_production.sql` يُدرج حركة مخزون لكل بند بالحقول:
  `product_id, location_id, type='OUT', quantity, unit_id, cost_per_unit, total_value, reference_id=v_invoice_id, reference_type='invoice', batch_number, expiry_date, reason, user_id, operation_id, device_id, shortage_quantity, negative_stock_authorized`.
- **الحقل `invoice_item_id` غير موجود** في `stock_movements` أصلاً، ولا يُكتب عند البيع.
- لذلك الحركة الحالية مرتبطة بالفاتورة كاملة (`reference_type='invoice'`, `reference_id=invoice_id`) وليس ببند الفاتورة. إذا تكرر المنتج في بندين داخل الفاتورة نفسها، لا يمكن إثبات أي حركة تخص أي بند من البيانات وحدها.
- `stock_movements` الحالي يحتوي أيضاً على `operation_id`, `device_id`, `shortage_quantity`, `negative_stock_authorized`, `ledger_sequence`. `reference_type` يسمح حالياً بـ `invoice`, `purchase`, `adjustment`, `return`, `transfer`.
- `stock_movements` لا يحتوي `correction_id` ولا `reversal_of_movement_id`.

### 1.2 بنية المخازن

- المخطط الفعلي **يدعم عدة مواقع** لكل متجر: `locations` في `20261202160800_store_scoped_warehouses.sql`، ويُنشئ trigger المتجر ثلاثة مواقع افتراضية (`main`, `warehouse`, `storage`). توجد RPCs للتحويل بين المخازن، وجرد مخزون بموقع محدد.
- `process_sale_invoice_pre_accounting` يقبل `location_id` ويحوّله عبر `resolve_store_location_id`؛ القيمة الافتراضية `main`.
- إذن «المخزن الواحد» في مراجعة 4 هو **قرار عمل وتشغيل**، وليس قيداً مفروضاً في المخطط. C4 يتعامل معه كقاعدة: المخزن التشغيلي هو الموقع الافتراضي/الرئيسي، ولا يضيف منطق توزيع. يجب الإبقاء على فحص سلامة يمنع ربط/تصحيح حركة تنتمي لموقع آخر.

### 1.3 الصلاحيات والأدوار

- الأدوار الفعلية: `owner` و`cashier` (البائع). الأدوار القديمة `admin`, `accountant`, `stock_keeper` معطّلة في `20261202162600_owner_seller_role_consolidation.sql`.
- الصلاحيات المطلوبة موجودة فعلاً:
  - `sales.write`: للمالك والبائع.
  - `sales.void`: **للمالك والبائع** (من `20261202160000_initial_schema.sql`).
  - `sales.return.settle`: للمالك فقط (من `20261202160300_business_returns_repair.sql`).
  - `sync.manage`: للمالك فقط (الصلاحيات الأساسية تمنحها للمالك، والبائع لا يحصل عليها).
- `has_store_permission` يرفض الأدوار غير النشطة ويتحقق من `auth.uid()` و`store_id`.
- **تعارض مؤكد:** الاعتماد على `sales.void` أو `sales.write` وحدهما يسمح للبائع بتنفيذ C4. السياسة المقترحة تتطلب فحص دور المالك (`user_roles.role_id='owner'`) إضافة إلى الصلاحية.
- لا حاجة لابتكار صلاحيات جديدة. لا تُمنح صلاحيات إضافية للبائع.

### 1.4 دليل الحسابات وقيود اليومية

- الدليل الفعلي في `20261202161500_phase3_accounting_hardening.sql` يحتوي:
  `1000`, `1100`, `1110`, `1120`, `1200`, `1210`, `1300`, `2000`, `2100`, `2110`, `2200`, `4000`, `4010`, `4100`, `4200`, `5000`, `5100`, `5200`.
- `2100` = Customer Credit Balances.
- `2110` = Unsettled Anonymous Customer Returns. ويُستخدم فعلاً في `process_sale_return` للمرتجعات المجهولة وفي `process_customer_return_settlement` لدفعها للمالك.
- **لا يوجد حساب عام باسم Refund Payable.** استخدام `2110` لاسترداد فاتورة عميل معروف أو لتعديل فاتورة سيخلط معنى المرتجع المجهول مع التزام آخر.
- `_post_journal_entry` يسمح حالياً بأنواع المصدر:
  `SALE`, `PURCHASE`, `RETURN`, `RETURN_SETTLEMENT`, `PAYMENT`, `EXPENSE`, `REVENUE`, `ADJUSTMENT`, `TRANSFER`.
- لا يوجد `INVOICE_VOID` ولا `INVOICE_AMENDMENT` ولا `SETTLEMENT_REVERSAL`. ولا يعكس `_post_journal_entry` أي قيد تلقائياً.
- `journal_entries` عليه قيد فريد `(store_id, source_type, source_id)` عبر `uq_journal_entries_store_source`. و`validate_journal_entry_balance` يتحقق من توازن الرأس والتفاصيل.
- `validate_journal_source_same_store` في `20261202161100` و`20261202163700` يتحقق من نفس المتجر حسب نوع المصدر. إضافة أنواع جديدة تتطلب تحديثه وإلا رُفض القيد.
- `journal_entries` لا يحتوي رابطاً للقيد الأصلي الذي يُعكس.

### 1.5 الفاتورة والدفعات والمرتجعات

- `invoices` لا يحتوي `billing_version` ولا `settlement_version`.
- `invoice_items` لا يحتوي `updated_at`، ولا يوجد جدول إصدارات/تصحيحات للبنود.
- `payment_allocations` عليه `UNIQUE(payment_id, invoice_id)`. و`validate_payment_allocations` يقفل الفاتورة ثم الدفعة.
- `process_customer_payment_pre_accounting` يقفل `customers` ثم الفواتير الصريحة (بترتيب `invoice_id`) ثم الفواتير التلقائية بترتيب `(invoice_date, id)`. الدفعة الواحدة يمكن أن توزّع على عدة فواتير.
- `process_sale_invoice_pre_accounting` يقفل مخزون المنتجات، ثم يُدرج الفاتورة والبنود وحركات المخزون، ثم يقفل العميل.
- `process_sale_return` يقفل الفاتورة، ثم البنود، ثم المنتج، ثم صفوف المخزون بترتيب `location_id`، ثم العميل.
- `sales_returns` تحتوي `applied_to_debt`, `customer_credit_created`, `cash_refunded`, `settled_amount`. لا يوجد جدول يربط عكس تخصيص دفعة بفاتورة.
- `customers.credit_balance` موجود (أُضيف في `20261202160300`). لا توجد حالياً RPC لاستخدام رصيد العميل الدائن لسداد فاتورة جديدة.

### 1.6 التعارضات وOutbox

- C2 أضاف إلى `sync_conflicts`: `operation_id`, `outbox_id`, `device_id`, `detected_by_user_id`, `conflict_fingerprint`, `resolution_request_hash`, `resolution_operation_id`, `cancellation_reason_code`، ووسّع `resolution_status` ليشمل `QUEUED` و`CANCELLED`، وأضاف `sync_conflict_events`.
- C3 يسجّل التعارضات من مسارات البيع والدفع وتحديث السعر. `_record_sync_conflict` يُدرج صفاً واحداً لكل عملية/بصمة. جميع مسارات C3 تمرّر `outbox_id = NULL` ولا تُنشئ صف `sync_outbox` خادمياً؛ التعارض مرتبط بـ`operation_id` في `processed_operations`.
- C3 ينتج `INVOICE` فقط عند دفع مخصص لفاتورة أصبحت `CANCELLED` بعد قراءة الجهاز. لا يوجد كشف تعارض تعديل بنود بعد القراءة بعد.
- `resolve_sync_conflict` العامة ترفض الجداول المالية/المخزنية ولا تُلمس في C4.
- `sync_outbox` الخادمي: حالته المقيدة حالياً `PENDING, IN_PROGRESS, SYNCED, FAILED, CONFLICT`. لا يوجد `RESOLVED` ولا `CANCELLED`.
- SQLite المحلي في `atack_database.dart`: `sync_outbox.status` أقل حالاته `PENDING, SYNCED, CONFLICT, FAILED`. `offline_store.dart` يرسل فقط `PENDING`، و`markOperationConflict` يضع `CONFLICT`، ولا توجد حالة نهائية بعد.
- `SyncOperationType` لا يحتوي عمليات C4 الجديدة. `SyncEngine` يرسل `expected_available_quantity` في البيع و`expected_customer_debt` في الدفع، ولا يرسل إصدارات فاتورة.

### 1.7 مسارات الكتابة والأقفال

**مسارات تستخدم `_claim_business_operation` وتملك قفل عدّاد المتجر أولاً (مُتحقَّق منه):**
البيع، دفع العميل، دفع المورد، مرتجع البيع، مرتجع الشراء، استلام/إغلاق/تعديل المشتريات، تسوية مرتجع العميل المجهول، تسوية المخزون، تحويلات المخازن، الجرد، المصروفات، الإيرادات، تحديث سعر المنتج، تحديث وحدة المنتج.

**مسارات لا تستخدم `_claim_business_operation` وتصل إلى صفوف أعمال قد تتداخل مع C4 (مُتحقَّق منه):**
- `apply_outbox_operation` (Push العام): يقفل صف `sync_outbox`، ثم `processed_operations`، ثم يكتب `products/customers/suppliers/...`، وقفل عدّاد المتجر يأتي متأخراً عبر trigger `log_change`.
- `soft_delete_record`: يقفل صف الهدف، ثم `tombstones`، ثم يحدّث الصف؛ عدّاد المتجر يأتي متأخراً عبر `log_change`.
- `resolve_sync_conflict`: يقفل صف التعارض ثم صف الهدف؛ عدّاد المتجر يأتي متأخراً.
- `create_store_location` / `deactivate_store_location`: تكتب `locations` (لها change-log) دون أخذ عدّاد المتجر أولاً.
- إعداد المتجر والمستخدمين والأجهزة لا يكتب صفوفاً مالية/مخزنية متداخلة مع C4، ولا يحتاج قفل العدّاد لأغراض C4.

**الخلاصة:** وجود قفل عدّاد المتجر لا يحمي العمليات التي لا تأخذه. هذه المسارات قابلة لـDeadlock مع مسار C4 يمسك العدّاد ثم ينتظر صف منتج/عميل يمسكه Push عام. لذلك C4.1 يجب أن يصلح ترتيب هذه المسارات قبل اختبارات التزامن.

---

## 2. P0 — ربط حركات المخزون ببنود الفاتورة

### 2.1 مسار البيع الجديد

في `process_sale_invoice_pre_accounting` (C4.1):

1. يبقى توليد `v_item_id` قبل إدراج بند الفاتورة كما هو.
2. عند إدراج `stock_movements` للبيع، تُضاف القيمة:
   - `invoice_item_id = v_item_id`
   - `correction_id = NULL`
   - `reversal_of_movement_id = NULL`
3. يبقى `reference_type='invoice'` و`reference_id=v_invoice_id` كما هما، ليبقى الربط بالفاتورة متوافقاً مع التقارير والمرتجعات.
4. لا يُسمح بأكثر من حركة أصلية واحدة للبند الواحد. الفهرس الفريد الجزئي يفرض ذلك.

### 2.2 تغييرات مخطط `stock_movements`

إضافة الأعمدة:

| العمود | النوع والقيود |
|---|---|
| `invoice_item_id` | `UUID NULL REFERENCES invoice_items(id) ON DELETE RESTRICT` |
| `correction_id` | `UUID NULL REFERENCES invoice_correction_documents(id) ON DELETE RESTRICT` |
| `reversal_of_movement_id` | `UUID NULL REFERENCES stock_movements(id) ON DELETE RESTRICT` |

قيود السلامة:
- `CHECK (reversal_of_movement_id IS NULL OR type IN ('RETURN_IN','RETURN_OUT'))` — عكس حركة بيع `OUT` يكون `RETURN_IN`، وعكس حركة مرتجع `RETURN_IN` يكون `RETURN_OUT`. لا تُضاف أنواع حركة جديدة تتطلب إعادة كتابة `reconcile_stock_ledger`.
- `CHECK (reversal_of_movement_id IS NULL OR reversal_of_movement_id <> id)`.
- `CHECK (correction_id IS NOT NULL OR (reversal_of_movement_id IS NULL AND correction_id IS NULL))` غير كافٍ وحده؛ يُنفَّذ الشرط الكامل عبر trigger تحقق:
  - الحركة الأصلية للبيع: `invoice_item_id IS NOT NULL`, `correction_id IS NULL`, `reversal_of_movement_id IS NULL`.
  - حركة التصحيح: `correction_id IS NOT NULL`, `invoice_item_id IS NOT NULL`, وترتبط بمستند تصحيح من نفس المتجر ونفس الفاتورة.
  - حركة العكس: `correction_id IS NOT NULL`, `reversal_of_movement_id IS NOT NULL`, `invoice_item_id` يساوي بند الحركة الأصلية.
- trigger تحقق من نفس المتجر: البند والفاتورة والمستند والحركة الأصلية كلها في `store_id` واحد، و`product_id` للحركة يساوي `product_id` للبند، والموقع هو الموقع التشغيلي الواحد.
- لا يتم عكس حركة أصلية إلا إذا كانت `type='OUT'`, `reference_type='invoice'`, `correction_id IS NULL`, `reversal_of_movement_id IS NULL`.

### 2.3 الفهارس والقيود النهائية

| الفهرس/القيد | الغرض |
|---|---|
| `CREATE UNIQUE INDEX uq_stock_movements_original_invoice_item ON stock_movements(invoice_item_id) WHERE invoice_item_id IS NOT NULL AND correction_id IS NULL AND reversal_of_movement_id IS NULL` | حركة أصلية واحدة فقط لكل بند فاتورة. |
| `CREATE UNIQUE INDEX uq_stock_movements_correction_item ON stock_movements(correction_id, invoice_item_id) WHERE correction_id IS NOT NULL` | حركة واحدة لكل بند داخل مستند التصحيح الواحد. يسمح بتعدد التصحيحات المشروعة للبند عبر مستندات مختلفة. |
| `CREATE UNIQUE INDEX uq_stock_movements_reversal_of ON stock_movements(reversal_of_movement_id) WHERE reversal_of_movement_id IS NOT NULL` | منع عكس الحركة الأصلية أكثر من مرة واحدة، ولو عبر مستندين مختلفين. |
| `CREATE INDEX idx_stock_movements_invoice_item ON stock_movements(invoice_item_id, created_at) WHERE invoice_item_id IS NOT NULL` | الاستعلام والتدقيق. |
| `CREATE INDEX idx_stock_movements_correction ON stock_movements(correction_id) WHERE correction_id IS NOT NULL` | ربط التصحيح بحركاته. |

بهذا يبقى الفهرس `(correction_id, invoice_item_id)` صالحاً لنموذج المخزن الواحد مع تعدد التصحيحات. ولا نضع `UNIQUE(invoice_item_id)` مطلقاً، لأن ذلك سيمنع الحركات التصحيحية المشروعة للبند نفسه.

### 2.4 الحركات القديمة — التصنيف وPreflight

تُنفَّذ دالة قراءة فقط:

```sql
public.preflight_invoice_stock_links(p_store_id UUID)
RETURNS TABLE (
  invoice_id UUID,
  invoice_item_id UUID,
  product_id UUID,
  movement_id UUID,
  location_id TEXT,
  classification TEXT,     -- PROVABLE | BLOCKED
  reason_code TEXT,
  detail TEXT
)
```

قواعد التصنيف (لا تعديل بيانات):
- `NO_MOVEMENT`: الفاتورة `SALE` لا تملك أي حركة `OUT` مرتبطة بها.
- `NO_OUT_MOVEMENT_FOR_ITEM`: بند الفاتورة لا توجد حركة `OUT` بنفس المنتج والفاتورة.
- `WRONG_REFERENCE`: الحركة مرتبطة بفاتورة/منتج/مرجع غير متوافق، أو موقعها ليس الموقع التشغيلي الواحد للفاتورة. **لا يوجد رمز `MULTI_LOCATION`**؛ أي اختلاف موقع يُبلغ هنا مع تفصيل `location_id`.
- `QUANTITY_MISMATCH`: كمية الحركة الأساسية لا تساوي كمية البند بعد تحويل الوحدة.
- `UNIT_MISMATCH`: وحدة/معامل تحويل الحركة لا يطابق البند.
- `MULTIPLE_CANDIDATES`: أكثر من حركة أو أكثر من بند لنفس المنتج في الفاتورة، فلا يمكن إثبات التقابل.
- `MOVEMENT_ALREADY_LINKED`: الحركة مرتبطة ببند آخر أو مستند تصحيح.

`PROVABLE` فقط عندما يتحقق كل ما يلي:
1. بند واحد فقط للمنتج في الفاتورة.
2. حركة `OUT` واحدة فقط مؤكدة للمنتج داخل الفاتورة.
3. الكمية الأساسية متساوية، والوحدة/المعامل متساويان.
4. الموقع واحد ومطابق للموقع التشغيلي.
5. الحركة غير مرتبطة سابقاً ولا توجد حركة عكس لها.

المعالجة:
- **لا تُعدّل Preflight أي بيانات.**
- **لا تُربط الحركات القديمة تلقائياً في migration C4.1.** بعد مراجعة تقرير Preflight، يُشغَّل إجراء ربط منفصل ومُعتمد `link_provable_legacy_invoice_movements(p_store_id)` داخل معاملة واحدة، يربط صفوف `PROVABLE` فقط، ويكتب صف `audit_logs` لكل ربط، ويفشل بالكامل إذا تغيّر عدد أو حالة الصفوف بين القراءة والكتابة.
- كل صف `BLOCKED` يبقى بلا ربط، ويُمنع تصحيحه الآلي. يعرض النظام رمز السبب والتفصيل للمالك، ولا يُسمح بإخفاء الحالة بتحويلها إلى «غير مهم».
- إذا أمكن إثبات الربط لاحقاً بمستند خارجي، يتم بمسار ربط يدوي مُدَقّق منفصل، وليس بتخمين داخل C4.

---

## 3. إصدارات الفاتورة

### 3.1 الأعمدة

على `invoices`:
- `billing_version INTEGER NOT NULL DEFAULT 1 CHECK (billing_version >= 1)`
- `settlement_version INTEGER NOT NULL DEFAULT 1 CHECK (settlement_version >= 1)`

قرار حاسم: **البداية من `1` وليس `0`**. الفاتورة الجديدة تُنشأ بـ`1/1`. الفواتير القديمة تُحدَّث إلى `1/1` عند الترحيل، ثم يُثبَّت `NOT NULL` و`DEFAULT 1`. لا توجد حالة «إصدار صفر» ولا تُقبل القيمة `0` من الجهاز.

### 3.2 متى تزيد كل نسخة

| العملية | `billing_version` | `settlement_version` |
|---|---|---|
| إنشاء البيع | يبدأ `1` | يبدأ `1` |
| دفع/تخصيص دفعة للفاتورة | لا يتغير | `+1` |
| مرتجع بيع مرتبط بالفاتورة | لا يتغير | `+1` |
| عكس تسوية مستقل | لا يتغير | `+1` |
| تعديل فاتورة (`AMENDMENT`) | `+1` | `+1` |
| إلغاء فاتورة (`VOID`) | `+1` | `+1` |
| كشف/إلغاء/حل تعارض فقط | لا يتغير | لا يتغير |

- `billing_version` لا يتغير عند الدفع أو المرتجع أو عكس التسوية. لذلك لا تتعارض دفعة صحيحة مع تعديل لم يغيّر البنود.
- `settlement_version` يتغير مع كل ما يغيّر `paid_amount/remaining_amount/status` أو يضيف رصيداً/استرداداً على الفاتورة.
- تعديل البنود يغيّر الإجمالي، ولذلك يزيد النسختين معاً لأن المتبقي والتسوية يتغيران أيضاً.
- تُحدَّث النسختان داخل نفس معاملة العملية فقط، بعد نجاح كل التحققات. لا توجد trigger عامة تزيد النسخة مرتين.

### 3.3 استخدام الإصدارات في التعارض

- كل عملية C4 جديدة ترسل الحالة المتوقعة:
  - الإلغاء والتعديل: `expected_billing_version` و`expected_settlement_version` **إلزاميان**.
  - عكس التسوية: `expected_settlement_version` إلزامي.
  - الدفع: يرسل `expected_settlement_version` و`expected_remaining_amount`.
  - المرتجع: يرسل `expected_settlement_version` و`expected_billing_version` وبيانات البند/الكمية.
- لا يُستخدم timestamp وحده أبداً.
- **الدفع الصحيح** لا يُرفض لمجرد اختلاف `settlement_version` إذا بقي المبلغ صالحاً وفق `remaining/debt` الحاليين؛ لأن دفعتين صحيحتين مستقلتين يجب أن تُطبّقا وفق C1. وإذا أصبح المبلغ غير صالح بسبب عملية مقيّدة سابقة، يُسجَّل التعارض وفق قواعد C1/C3.
- **المرتجع** يُرفض/يُسجّل `INVOICE` إذا تغيّر `billing_version` (تعديل بنود) أو أصبحت الكمية غير كافية بسبب عملية مقيّدة. اختلاف `settlement_version` وحده لا يمنع مرتجعاً صحيحاً إذا بقي داخل الكمية والبنود الحالية.
- **التعديل/الإلغاء** يتطلبان تطابق الإصدارين؛ أي اختلاف يُنتج تعارض `INVOICE` قبل أي كتابة.

---

## 4. نموذج مستندات التصحيح الموحّد

### 4.1 قرار النموذج

نموذج واحد: **رأس مستند تصحيح + بنود تابعة**. لا يوجد جدول رأس مستقل لتسوية الإلغاء والاسترداد.

```
invoice_correction_documents (رأس ثابت لكل عملية تصحيح)
├── invoice_line_revisions (تغييرات بنود الفاتورة)
├── invoice_settlement_reversal_lines (عكس تخصيصات الدفع)
└── invoice_refund_obligations (التزامات الاسترداد الناتجة)
```

`SETTLEMENT_REVERSAL` نوع من `correction_type`. إذا نتج عن `AMENDMENT` أو `VOID` مبلغ زائد، تُسجَّل بنود العكس داخل المستند نفسه (رأس `AMENDMENT`/`VOID` مع `invoice_settlement_reversal_lines`)، ولا يُنشأ مستند ثانٍ ولا معاملة ثانية. وإذا طلب المالك عكس تسوية فقط دون تغيير البنود، يُنشأ مستند برأس `SETTLEMENT_REVERSAL`.

### 4.2 جدول الرأس `invoice_correction_documents`

| العمود | النوع/القيد |
|---|---|
| `id` | `UUID PRIMARY KEY` (معرف المستند، ويُستخدم `source_id` للقيد) |
| `store_id` | `UUID NOT NULL REFERENCES stores(id)` |
| `invoice_id` | `UUID NOT NULL REFERENCES invoices(id) ON DELETE RESTRICT` |
| `correction_type` | `TEXT NOT NULL CHECK IN ('VOID','AMENDMENT','SETTLEMENT_REVERSAL')` |
| `operation_id` | `UUID NOT NULL`، `UNIQUE(store_id, operation_id)` |
| `request_hash` | `TEXT NOT NULL`، يمنع إعادة استخدام `operation_id` بحمولة مختلفة |
| `base_billing_version` | `INTEGER` |
| `base_settlement_version` | `INTEGER` |
| `result_billing_version` | `INTEGER` |
| `result_settlement_version` | `INTEGER` |
| `settlement_target` | `TEXT NULL CHECK IN ('CREDIT','REFUND')` عند وجود مبلغ زائد |
| `reason` | `TEXT NOT NULL`، 5–500 حرفاً بعد trim |
| `device_id` | `UUID NULL`، مربوط بجهاز مسجل من نفس المتجر |
| `created_by` | `UUID NOT NULL REFERENCES users(id)` |
| `created_at` | `TIMESTAMPTZ NOT NULL DEFAULT NOW()` |
| `before_invoice_json` | `JSONB NOT NULL` لقطة الفاتورة قبل التصحيح بحقول مسموحة |
| `after_invoice_json` | `JSONB NOT NULL` لقطة الفاتورة بعد التصحيح |

قيود:
- `UNIQUE(id, store_id)` لربط مركب.
- المستند غير قابل للتعديل أو الحذف (trigger append-only).
- لا تُقبل إعادة العملية بحمولة مختلفة: `claim` يرفض اختلاف hash، والمستند الفريد يمنع مستنداً ثانياً لنفس العملية.

### 4.3 جدول `invoice_line_revisions`

لأن الفاتورة المؤكدة وسجل بنودها الأصلي لا يُحذفان:

| العمود | المعنى |
|---|---|
| `id` | `UUID PRIMARY KEY` |
| `store_id`, `correction_id`, `invoice_id`, `invoice_item_id` | مفاتيح الربط، مع `FOREIGN KEY` مركبة لنفس المتجر |
| `action` | `ADD`, `REMOVE`, `CHANGE_QTY`, `CHANGE_PRICE`, `CHANGE_DISCOUNT` |
| `old_quantity`, `new_quantity` | للكمية |
| `old_unit_price`, `new_unit_price` | للسعر |
| `old_discount_amount`, `new_discount_amount` | للخصم |
| `old_line_total`, `new_line_total` | الإجمالي |
| `cost_per_unit` | الكلفة المستخدمة للمخزون/COGS |
| `created_at` | وقت |

- `invoice_items` الأصلي **لا يُحدَّث ولا يُحذف**.
- عند إضافة بند جديد: يُدرج صف `invoice_items` جديد مع عمود جديد `created_by_correction_id UUID NULL REFERENCES invoice_correction_documents(id)`، ثم صف `REVISION ADD`.
- عند الحذف: لا يُحذف `invoice_items`؛ يُسجَّل `REMOVE` وتُستبعد الطبقة الحالية ذلك البند.
- عند تغيير الكمية/السعر/الخصم: تُسجَّل مراجعة جديدة؛ الحالة الحالية تُحسب من آخر مراجعة لكل `invoice_item_id`.
- العرض `v_invoice_effective_lines` يحسب البنود السارية (الأصلية + المضافة − المحذوفة + آخر مراجعة).
- `UNIQUE(correction_id, invoice_item_id)` يمنع تكرار تعديل البند نفسه داخل المستند الواحد.
- تُحدَّث `process_sale_return` لتقرأ الكمية/البنود السارية من العرض، وتحفظ ربط المرتجع بـ`invoice_items.id` كما هو.

### 4.4 جدول `invoice_settlement_reversal_lines`

| العمود | النوع/القيد |
|---|---|
| `id` | `UUID PRIMARY KEY` |
| `store_id`, `correction_id`, `invoice_id` | مفاتيح الربط |
| `allocation_id` | `UUID NOT NULL UNIQUE REFERENCES payment_allocations(id) ON DELETE RESTRICT` |
| `payment_id` | `UUID NOT NULL REFERENCES customer_payments(id) ON DELETE RESTRICT` |
| `amount` | `NUMERIC(18,4) NOT NULL CHECK (amount > 0)` |
| `created_at` | `TIMESTAMPTZ NOT NULL DEFAULT NOW()` |

- العكس يكون **لكل تخصيص بالكامل**، بمقدار `payment_allocations.allocated_amount`. لا عكس جزئي للتخصيص في C4.
- `UNIQUE(allocation_id)` يمنع عكس التخصيص مرتين ولو ضمن مستندين.
- `payment_allocations` و`customer_payments` لا تُحدَّث ولا تُحذف. الدفعة الأصلية تحتفظ بتاريخها ومبلغها، وتخصيصات الفواتير الأخرى تبقى كما هي.
- إذا كانت الدفعة موزعة على فاتورتين أو أكثر، تُعكس فقط صفوف التخصيص الخاصة بالفاتورة المستهدفة.

### 4.5 جدول `invoice_refund_obligations`

| العمود | النوع/القيد |
|---|---|
| `id` | `UUID PRIMARY KEY` |
| `store_id`, `invoice_id`, `correction_id` | الربط؛ `UNIQUE(correction_id)` إن كان الالتزام واحداً لكل مستند |
| `customer_id` | `UUID NULL REFERENCES customers(id)` |
| `amount` | `NUMERIC(18,4) CHECK (amount > 0)` |
| `status` | `TEXT CHECK IN ('OPEN','PAID')` |
| `payout_operation_id` | `UUID NULL`، `UNIQUE(store_id, payout_operation_id)` |
| `payout_method` | `TEXT NULL CHECK IN ('CASH','CARD','BANK_TRANSFER','MOBILE')` |
| `paid_by`, `paid_at` | `UUID NULL`, `TIMESTAMPTZ NULL` |
| `created_by`, `created_at` | منشئ الالتزام ووقته |

- الالتزام ينشأ بمبلغ المبلغ الزائد عند اختيار `REFUND`.
- عند اختيار `CREDIT` لعميل معروف: لا يُنشأ التزام استرداد؛ يُزيد `customers.credit_balance` ويُقيَّد `2100`.
- الفاتورة المجهولة (بلا عميل) لا يمكن أن تنشئ رصيد عميل؛ لذلك يجب أن توجه الزيادة إلى `REFUND` أو تُرفض إن لم يحدد المالك المسار.

---

## 5. REFUND_PAYABLE والمسار المحاسبي

### 5.1 الحقيقة المحاسبية

- لا يوجد في `chart_of_accounts` الحالي حساب عام للاسترداد.
- `2110` اسمه ووظيفته «Unsettled Anonymous Customer Returns»، ولا يجوز إعادة استخدامه كالتزام استرداد عام.
- القرار المقترح: إضافة حساب جديد في C4.1:
  - `2120` — `Customer Refund Payables` — `CURRENT_LIABILITY`.
  - يُضاف إلى `seed_default_chart_of_accounts` وإلى المتاجر القائمة بـ`ON CONFLICT DO NOTHING`.
  - لا يُفرض على المتاجر القديمة إذا كان الحساب معطلاً؛ Preflight C4.1 يفشل إذا لم يوجد/لم يكن نشطاً قبل تشغيل RPC الاسترداد.

### 5.2 القيود

1. **إنشاء التزام استرداد بعد تعديل/إلغاء:**
   - في حالة `VOID`: مدين `4000` بإجمالي الفاتورة (عكس الإيراد)، دائن `1300` بالمتبقي غير المدفوع، دائن `2120` بالمبلغ الصافي المدفوع الذي صار مستحق الاسترداد. وعكس COGS: مدين `1200`، دائن `5000`.
   - في حالة `AMENDMENT` الناقصة: مدين `4000` بمقدار النقص في الإيراد؛ دائن `1300` بقدر ما انخفض الدين غير المدفوع؛ والجزء الزائد دائن `2100` (ائتمان) أو `2120` (استرداد). إن انخفضت الكمية: مدين `1200` / دائن `5000` بكلفة الكمية المعادة للمخزون.
   - في حالة `SETTLEMENT_REVERSAL` المستقل: مدين `1300` بمبلغ التخصيص المعكوس / دائن `2100` أو `2120` بالمبلغ نفسه، فتزداد الفاتورة استحقاقاً ويُنشأ ائتمان/التزام للعميل.
2. **دفع الالتزام لاحقاً** عبر RPC جديد `process_invoice_refund_payout`:
   - debit `2120` بالمبلغ، credit حساب وسيلة الدفع (`1000` نقد، `1100` بنك، `1110` بطاقة، `1120` محفظة) بالمبلغ.
   - يُسجَّل `payout_operation_id` و`payout_method` و`paid_by/paid_at`.
   - العملية والدفع في معاملة واحدة مع `audit_logs` و`_assert_invoice_financial_integrity`.

### 5.3 منع التكرار والفشل وإعادة المحاولة

- `process_invoice_refund_payout` يأخذ `_claim_business_operation` أولاً، ثم يقفل صف الالتزام `FOR UPDATE`.
- إذا كانت الحالة `PAID`: إعادة العملية نفسها تعيد النتيجة السابقة (`replayed=true`) دون قيد أو دفع جديد. عملية جديدة على التزام مدفوع تُرفض بـ`REFUND_ALREADY_PAID`.
- إذا فشل أي جزء (قيد اليومية، التدقيق، تحديث الالتزام) تُلغى المعاملة كلها ويبقى الالتزام `OPEN`؛ لا يبقى قيد بلا التزام مدفوع ولا العكس.
- لا يوجد حذف للالتزام. الإلغاء لاحقاً يحتاج مساراً مستقلاً بتصحيح محاسبي، وليس ضمن C4.
- أثر الدفع على رصيد العميل: لا يتغير `credit_balance` عند اختيار الاسترداد؛ يبقى الالتزام في `2120` حتى الدفع ثم يُصفّى. عند اختيار الائتمان يزيد `credit_balance` ويقابله `2100`. في الحالتين تُسجَّل حركة `customer_ledgers` عند إنشاء التصحيح بما يطابق تغيّر الدين/الائتمان الفعلي.

---

## 6. سياسة تعديل بنود الفاتورة

| الحالة | السياسة |
|---|---|
| إضافة بند | مسموحة للمالك ضمن `AMENDMENT`، لمنتج نشط ووحدة صحيحة. تُنشأ حركة `OUT` تصحيحية مربوطة بالمستند والبند الجديد. تُحدَّث الكمية والكلفة والإيراد. |
| حذف بند | مسموحة للمالك، والبند الأصلي يبقى في `invoice_items` مع مراجعة `REMOVE`. تُنشأ حركة `RETURN_IN` عكسية مرتبطة بالحركة الأصلية للبند. لا تُحذف الحركة الأصلية. |
| تغيير الكمية | مسموح بالزيادة أو النقصان. الزيادة تُخرج مخزوناً إضافياً؛ النقصان يعيد للمخزون بكلفة البند. لا تُسمح بكمية سالبة أو صفرية لبند قائم. |
| تغيير السعر | مسموح؛ لا حركة مخزون. يُعاد حساب الإجمالي والضريبة (الضريبة صفر وفق D-029) والخصم والإيراد. |
| تغيير الخصم | مسموح ضمن حدود `discount_amount >= 0` و`line_total >= 0`. |
| تغيير المنتج في بند قائم | **مرفوض** بـ`INVOICE_LINE_PRODUCT_IMMUTABLE`. لا توجد موافقة بديل مبيعات في الكود. D-057 يخص استبدال المشتريات بموافقة `purchases.receive_substitute`، ولا يجوز تمديده تلقائياً للمبيعات. البديل الصريح هو حذف البند وإضافة بند جديد في المستند نفسه إن كان ذلك مسموحاً ومُدقّقاً، وليس تغيير هوية البند. |
| تغيير الوحدة | خارج C4 (مرفوض/غير مدعوم) للحفاظ على تحويل الكميات والكلفة. |
| فاتورة عليها مرتجع | يُرفض أي تعديل بـ`INVOICE_HAS_RETURN`. يجب حل المرتجع أولاً بمسار معتمد خارج C4. |
| فاتورة ملغاة | يُرفض التعديل بـ`INVOICE_ALREADY_CANCELLED`. |
| إلغاء فاتورة سبق تعديلها | يُرفض بـ`INVOICE_HAS_AMENDMENT`؛ يعالج المالك الوضع بتعديل عكسي جديد وفق C14. |
| تعديل لا ينتج أي تغيير | يُرفض بـ`INVOICE_EMPTY_AMENDMENT`. |
| تعديل يجعل كل البنود محذوفة/الإجمالي صفراً | يُرفض بـ`INVOICE_EMPTY_INVOICE`؛ الإلغاء مسار منفصل. |
| فاتورة لها تخصيصات/دفعات | مسموح؛ يُحسب المبلغ الصافي المدفوع، وإذا نتج فائض يُطبَّق `settlement_target` (ائتمان أو التزام استرداد). لا تُعدَّل الدفعات السابقة. |
| زيادة الإجمالي | يُعاد حساب `remaining_amount` والمتبقي على العميل؛ لا يُنشأ ائتمان. |

قيود إضافية:
- يجب أن تبقى الكمية الحالية للبند ≥ الكمية المرتجعة منه. وبما أن أي مرتجع يمنع التعديل، يكفي فحص وجود أي `return_items` مرتبط بالفاتورة.
- التعديل المتتابع مسموح: كل مستند جديد يزيد الإصدارات ويعتمد على الحالة السارية.
- لا يسمح المستند بلمس البند نفسه مرتين؛ تغيير الكمية والسعر لنفس البند يُدمج في مراجعة واحدة بقيم قديمة/جديدة.

---

## 7. الصلاحيات والتدقيق ومنع التكرار

### 7.1 الصلاحيات الفعلية

| العملية | دور المالك | صلاحية المجال | ملاحظة |
|---|---|---|---|
| إلغاء فاتورة | إلزامي | `sales.void` + `sales.write` | البائع يملك `sales.void` و`sales.write` حالياً، لذا فحص الدور إلزامي. |
| تعديل فاتورة | إلزامي | `sales.write` | لا صلاحية جديدة. |
| عكس تسوية | إلزامي | `sales.return.settle` + `sales.write` | `sales.return.settle` للمالك فقط حالياً. |
| دفع التزام استرداد | إلزامي | `sales.return.settle` | مسار مالي جديد؛ يبقى للمالك فقط. |
| حل تعارض فاتورة | إلزامي | `sync.manage` + الصلاحية الأصلية للعملية المحجوبة | العملية الأصلية: `customer_payment` → `customers.payments`، `sale_return` → `sales.write`، `sale_invoice` → `sales.write`، إلخ. |
| إلغاء تعارض | إلزامي | `sync.manage` | سبب 20–500 حرفاً ورمز سبب معتمد من C1. |

- لا يوجد تعارض في تعريف الصلاحيات نفسها؛ التعارض في **منح البائع** `sales.void` و`sales.write`. الحل ليس سحب الصلاحيات من البائع (خارج نطاق C4)، بل فرض فحص دور المالك في كل RPC/داخلي C4.
- لا يُمنح البائع أي صلاحية إضافية بسبب C4.
- `_claim_business_operation` لا يكفي لفحص المالك؛ يُضاف فحص موحد `_require_active_store_owner(p_store_id)` بعد التحقق من الجهاز وقبل claim أو داخله.

### 7.2 التدقيق

كل عملية ناجحة تكتب `audit_logs` في المعاملة نفسها:
- `INVOICE_VOID` → action `VOID` مع `correction_id`, `operation_id`, `device_id`, السبب، الإصدارات قبل/بعد، وإجمالي العكس.
- `INVOICE_AMENDMENT` → action `UPDATE` (أو action مخصص `INVOICE_AMENDMENT` بعد توسيع القيد في C4.1) مع الفروقات.
- `SETTLEMENT_REVERSAL` → action `SETTLE` أو action مخصص، مع `allocation_ids` والمبالغ.
- `REFUND_PAYOUT` → action `SETTLE` مع `obligation_id` وطريقة الدفع.
- حل/إلغاء التعارض يستخدم أفعال C2 الحالية `CONFLICT_RESOLVED`, `CONFLICT_CANCELLED`, `CONFLICT_OPENED` مع `sync_conflict_events`.
- فشل كتابة أي صف تدقيق يُفشل العملية كاملة (اختبار 14). لا `EXCEPTION WHEN OTHERS` يبتلع الخطأ.

### 7.3 منع التكرار وإعادة الاستخدام

- `_claim_business_operation` موجود ويفحص `(store_id, operation_id)` وhash. إعادة نفس الحمولة تعيد النتيجة الأصلية. اختلاف الحمولة/النوع/الكيان يرفض.
- RPCs C4 يجب أن تفحص وجود مستند تصحيح/التزام/دفعة مرتبط بالعملية قبل أي كتابة، وتعرض `replayed=true` عند التطابق.
- إعادة استخدام `operation_id` بعد `RESOLVED` أو `CANCELLED` بحمولة مختلفة مرفوضة؛ وبنفس الحمولة لا تعيد التطبيق.
- لا حذف لأي صف من `invoice_correction_documents` أو بنوده أو `processed_operations` أو `sync_conflict_events` أو `audit_logs`.

---

## 8. المحاسبة والتكامل المالي

### 8.1 توسيع `_post_journal_entry`

ثلاثة تعديلات متزامنة إلزامية:
1. قيد `CHECK` على `journal_entries.source_type` ليشمل `INVOICE_VOID`, `INVOICE_AMENDMENT`, `SETTLEMENT_REVERSAL`.
2. `_post_journal_entry`: إضافة الأنواع الثلاثة إلى قائمة السماح، والتحقق من `reverses_journal_entry_id` عند وجوده: قيد أصلي من نفس المتجر، `source_type='SALE'`، و`source_id` هو فاتورة المستند.
3. `validate_journal_source_same_store`: إضافة فروع الأنواع الثلاثة تربط `source_id` بجدول `invoice_correction_documents` وتتحقق من المتجر ونوع المستند. يجب ألا يُقبل مصدر غير موجود أو من متجر آخر.

إضافة إلى `journal_entries`:
- `reverses_journal_entry_id UUID NULL REFERENCES journal_entries(id) ON DELETE RESTRICT`.
- `CHECK (reverses_journal_entry_id IS NULL OR id <> reverses_journal_entry_id)`.
- ربط مركب/trigger لنفس المتجر.
- `uq_journal_entries_store_source` يمنع قيدين لنفس المستند ونفس النوع.

### 8.2 معادلة حالة الفاتورة

- `net_paid = Σ payment_allocations.allocated_amount للفاتورة − Σ invoice_settlement_reversal_lines.amount للفاتورة`.
- `invoices.paid_amount` تُعرض كـ`net_paid` الحالي (وليس بإعادة كتابة/حذف تخصيصات الدفع). الدفعات الأصلية تبقى محفوظة، والفرق واضح من سطور العكس.
- `remaining_amount = CASE WHEN status='CANCELLED' THEN 0 ELSE GREATEST(total_amount - net_paid, 0) END`.
- الحالة:
  - `CANCELLED` إذا أُلغيت الفاتورة.
  - `PAID` إذا `net_paid >= total_amount` (بما في ذلك وجود مبلغ زائد/ائتمان/استرداد).
  - `PARTIAL` إذا `0 < net_paid < total_amount`.
  - `OPEN` إذا `net_paid = 0` وغير ملغاة.
- لا يُفرض `paid_amount = 0` ولا تُفرض `OPEN` بعد عكس التسوية دون إثبات؛ الحالة تُحسب من الصافي.

### 8.3 قيود كل مستند

- **الإلغاء (`VOID`):**
  - يمنع إن كانت الفاتورة ملغاة، أو عليها مرتجع، أو سبق تعديلها.
  - يعكس كل حركة `OUT` أصلية للبنود بحركة `RETURN_IN` مع `reversal_of_movement_id` و`correction_id`، ويزيد المخزون بالكمية والكلفة الأصليتين.
  - يُسجَّل عكس كل تخصيصات الفاتورة في `invoice_settlement_reversal_lines` إن وُجدت؛ لا تُلمس دفعات/تخصيصات الفواتير الأخرى.
  - عند وجود مبلغ صافٍ مدفوع: `settlement_target` يحدد ائتماناً لعميل (`2100`) أو التزام استرداد (`2120`). الفاتورة المجهولة تتطلب `REFUND`.
  - القيد يجب أن يكون متوازناً ويُربط بقيد البيع الأصلي.
- **التعديل (`AMENDMENT`):**
  - يحسب فرق الإيراد `Δrevenue = new_total - old_total` (الضريبة صفر).
  - يحسب `unpaid_reduction = LEAST(max(Δrevenue,0), old_remaining)` عند النقص، و`excess = max(-Δrevenue - unpaid_reduction, 0)`.
  - عند الزيادة: يُزاد الدين غير المدفوع/المتبقي بـ`max(Δrevenue,0)` للعميل.
  - عند النقص: يُخفض `customers.current_debt` بمقدار `unpaid_reduction` فقط؛ الجزء `excess` يذهب إلى `credit_balance` (دائن `2100`) أو التزام استرداد (دائن `2120`).
  - يُنشأ/يُزوَّد الائتمان أو الالتزام بالمبلغ الصافي، ويُسجَّل `customer_ledgers` بنوع `ADJUSTMENT` ومرجع مستند التصحيح.
  - الفروق المخزنية تُقيَّد بكلفة الحركة الأصلية؛ فرق COGS = كلفة الكمية التي دخلت/خرجت من المخزون. لا يُعاد تقييم كلفة المنتج في C4 إلا إذا نص قرار منفصل على ذلك؛ C4 يحافظ على `products.cost_price` كما هو.
  - إذا نتج عن التعديل عكس تخصيصات (فائض)، تُدرج سطورها في `invoice_settlement_reversal_lines` لنفس المستند.
- **العكس المستقل (`SETTLEMENT_REVERSAL`):**
  - يقفل الفاتورة، يعكس التخصيصات المحددة (أو كل التخصيصات الفعالة للفاتورة وفق طلب المالك)، يزيد `remaining_amount` ويعيد الحالة إلى `PARTIAL/OPEN` حسب الصافي.
  - ينشئ ائتماناً أو التزام استرداد بالمبلغ المعكوس؛ القيد مدين `1300` / دائن `2100` أو `2120`.
  - إن كانت الفاتورة ملغاة أو عليها مرتجع/تعديل؟ يُسمح فقط ضمن قيود C4 المحددة؛ لا يُنفَّذ عكس مستقل على فاتورة ملغاة لأن الإلغاء يعكس تخصيصاتها أصلاً.
- **التسويات المتعددة:** إذا عُكس تخصيص ثم أُعيدت دفعة جديدة لاحقاً، التخصيص الجديد صف جديد؛ `UNIQUE(allocation_id)` يمنع عكس الجديد مرتين ويسمح بذلك.

### 8.4 `_assert_invoice_financial_integrity`

تُستدعى في نهاية كل RPC تصحيحي/دفع/مرتجع داخل نفس المعاملة، وترفض بـ`INVOICE_FINANCIAL_INTEGRITY_VIOLATION` عند أي خلل:

1. `total_amount = Σ line_total` للبنود السارية في `v_invoice_effective_lines`.
2. `net_paid = Σ allocations − Σ reversal_lines`، و`paid_amount = net_paid`، و`remaining_amount` و`status` يطابقان معادلة §8.2.
3. لكل مستند تصحيح: سطور العكس لا تتجاوز التخصيص الأصلي، ولا يوجد تخصيص معكوس مرتين، ومجموع `invoice_settlement_reversal_lines` يساوي ما أُثبت في المستند والقيد.
4. حركات المخزون: لكل بند بيع حركة أصلية واحدة على الأكثر؛ لكل تصحيح حركة مطابقة للكمية/الكلفة؛ لا توجد حركة أصلية معكوسة أكثر من مرة؛ مجموع الحركات يطابق رصيد المخزون للمخزن الواحد (يمكن استخدام `reconcile_stock_ledger` كفحص إضافي في الاختبارات).
5. العميل: `customers.current_debt` و`credit_balance` يطابقان آخر أرصدة `customer_ledgers` ذات الصلة، وتغيّر التصحيح مطابق لسطر `ADJUSTMENT` الناتج.
6. المحاسبة: كل قيد تصحيح متوازن، مرتبط بقيد البيع الأصلي، ومصدره مستند موجود في نفس المتجر؛ ورصيد `1300` و`2100` و`2120` مطابق لمجموع الحركات الفرعية/الالتزامات المفتوحة.
7. لا يوجد التزام استرداد `OPEN/PAID` بلا مستند/قيد، ولا مستند بلا التزام عند اختيار `REFUND`، ولا فرق بين مجموع الالتزامات المفتوحة ورصيد `2120`.

---

## 9. ترتيب الأقفال وتغطية مسارات الكتابة

### 9.1 الترتيب القانوني المعتمد لـ C4

بعد `auth` والجهاز وفحص المالك والصلاحية:

```
store_sync_counters (FOR UPDATE)
  → processed_operations
  → sync_conflicts (لحل/إلغاء التعارض فقط)
  → invoices (FOR UPDATE)
  → invoice_items (ترتيب id)
  → payment_allocations (ترتيب id، عند العكس)
  → customer_payments (للقراءة/القفل عند الحاجة)
  → invoice_correction_documents (إدراج المستند الجديد)
  → products (ترتيب id)
  → stock (ترتيب product_id؛ مخزن واحد)
  → customers (FOR UPDATE)
  → customer_ledgers / general_ledger / journal_entries
  → invoice_refund_obligations
  → audit_logs / sync_conflict_events / sync_operation_outcomes
```

- `processed_operations` يُدرج/يقفل داخل `_claim_business_operation` بعد عدّاد المتجر مباشرة.
- إدراج المستند الجديد لا ينتظر صفاً قديماً؛ لكن قفل الفاتورة والبنود يسبقه لتثبيت الحالة.
- `validation` قيد اليومية يقفل/يقرأ `FOR SHARE` الفاتورة والمستند والحركة الأصلية؛ يجب أن تكون كلها مقفلة أو مقروءة بعد الترتيب أعلاه.
- لا يأخذ C4 أي قفل على دفعات/تخصيصات فاتورة أخرى.

### 9.2 إصلاح المسارات القديمة

قبل C4.1 تُضاف دالة داخلية `_lock_store_sync_counter(p_store_id)` وتُستخدم في:
- `_claim_business_operation` بدل تكرار الكود (نفس السلوك).
- `apply_outbox_operation`: يأخذ عدّاد المتجر أولاً، ثم `sync_outbox FOR UPDATE`، ثم `processed_operations`، ثم الصف الهدف. كذلك يرفض الحالات النهائية `RESOLVED/CANCELLED` صراحة.
- `soft_delete_record`: يأخذ العدّاد أولاً ثم صف الهدف ثم `tombstones`.
- `resolve_sync_conflict`: يأخذ العدّاد أولاً ثم صف التعارض ثم صف الهدف. يبقى محصوراً في الجداول غير المالية.
- `create_store_location` و`deactivate_store_location`: يأخذان العدّاد أولاً قبل `locations`/`stock` (إلغاء التنشيط يفحص `stock`).
- `create_outbox_entry` لا يحتاج العدّاد لأنه لا يكتب صفاً تجارياً؛ لكن `apply_outbox_operation` هو الذي يملك العدّاد.

هذا يزيل الانعكاس المؤكد: المسار القديم كان يقفل صف المنتج/العميل ثم ينتظر عدّاد المتجر داخل trigger، بينما C4 يقفل العدّاد ثم ينتظر الصف.

### 9.3 لماذا لا يوجد Deadlock بعد الإصلاح؟

- كل مسار يكتب صفاً تجارياً/مخزنياً/مالياً للمتجر يبدأ حصراً بقفل `store_sync_counters(store_id) FOR UPDATE`.
- هذا القفل يُحتجز حتى Commit، فيتحول كل كتّاب المتجر إلى تسلسل واحد على مستوى المتجر.
- لا يمكن أن تحدث دورة انتظار بين كاتبين يمسكان نفس العدّاد؛ الكاتب الثاني ينتظر العدّاد قبل أي قفل صف.
- الاختلافات الداخلية الحالية (مثل `customers→invoices` في الدفع مقابل `invoices→customers` في المرتجع) لا تسبب Deadlock بعد أخذ العدّاد أولاً؛ لكن C4 يتبع الترتيب القانوني أعلاه للاتساق والتوثيق.
- يجب أن يثبت اختبار C4.2 عملياً بجلستين أن أي مسار قديم لم يُصلح بعد يظهر كـDeadlock أو نتيجة غير متوقعة، فلا تُغلق C4.1 قبل إصلاحه.

---

## 10. التعارضات والمزامنة

### 10.1 كشف تعارض `INVOICE` الإضافي

يُضاف في C4.2 إلى مسارات C4 والدفع والمرتجع:
- تعديل/إلغاء بانتظار إصدارين لا يطابقان الحالي → `_record_sync_conflict` بنوع `INVOICE` على `invoices`، مع لقطة `expected` في `local_record_json` والحالة الحالية في `remote_record_json` بعد تنقية C2.
- مرتجع مع `expected_billing_version` مختلف → `INVOICE` إذا تغيّرت البنود؛ وإذا كان مجرد اختلاف تسوية مع بقاء الكمية صحيحة فلا تعارض.
- دفع مع `expected_settlement_version` مختلف: لا يُسجَّل تعارض لمجرد اختلاف النسخة إذا بقي المبلغ صالحاً؛ يسري كشف C3 القائم على `expected_remaining_amount`/`expected_customer_debt`.
- أكواد سبب جديدة مقترحة: `INVOICE_BILLING_VERSION_CHANGED`, `INVOICE_SETTLEMENT_VERSION_CHANGED`, `INVOICE_AMENDED_AFTER_BASE_STATE`. يبقى `INVOICE_VOIDED_AFTER_BASE_STATE` كما هو.
- لا كشف بالـtimestamp. لا حل تلقائي. لا Last Write Wins.

### 10.2 حالات التعارض وOutbox

| الحالة | المعنى | هل تُرسل العملية؟ |
|---|---|---|
| `PENDING` للتعارض | تعارض مفتوح للمالك | لا، العملية محجوبة وOutbox المحلي `CONFLICT` |
| `QUEUED` للتعارض | تعارض لاحق لنفس الهدف ينتظر closure السابق | لا، العملية محجوبة وOutbox محلي `CONFLICT` |
| `RESOLVED` | المالك أغلق التعارض بمستند تصحيح مستقل نُفّذ ذرياً | **لا، نهائية**؛ الحمولة محفوظة، لا إعادة إرسال |
| `CANCELLED` | المالك ألغى العملية صراحة بسبب معتمد | **لا، نهائية**؛ الحمولة محفوظة، لا إعادة إرسال |

- `CONFLICT` على `sync_outbox` المحلي والخادمي تعني انتظاراً، وليست نهائية.
- تُضاف `RESOLVED` و`CANCELLED` إلى قيد حالة `sync_outbox` الخادمي وSQLite المحلي في C4.2/C4.3.
- يبقى `apply_outbox_operation` رافضاً لهذه الحالات صراحة، ولا يحذف الصف.
- إعادة إرسال العملية الأصلية بعد `RESOLVED/CANCELLED` لا تُطبّق شيئاً، وتُعاد حالة نهائية واضحة. إعادة استخدام `operation_id` بحمولة مختلفة تُرفض.

### 10.3 حل التعارض `resolve_invoice_conflict`

RPC جديد يستدعي داخلياً دالة التنفيذ المطلوبة في نفس المعاملة:
1. يتحقق من `auth.uid()` والجهاز المسجل (`p_device_id/p_device_token`).
2. يتحقق من دور المالك + `sync.manage` + الصلاحية الأصلية للعملية المحجوبة.
3. يستدعي `_claim_business_operation` بعملية الحل (`resolution_operation_id`) مرة واحدة؛ يحسب hash للطلب كاملاً لمنع إعادة الاستخدام بحمولة مختلفة.
4. يقفل صف التعارض `FOR UPDATE` ويتحقق أنه `PENDING` (لا `QUEUED` ولا مغلق).
5. ينفّذ التصحيح الداخلي (`_execute_invoice_void` أو `_execute_invoice_amendment` أو `_execute_invoice_settlement_reversal`) مع تمرير `already_claimed=true` لعدم فتح claim ثانٍ أو معاملة ثانية. إذا كان الحل بلا تصحيح قابل للتطبيق (مثل عملية دفع لفاتورة ملغاة)، فالخيار الصحيح هو `cancel_sync_conflict` وليس حلاً وهمياً.
6. يحدّث التعارض إلى `RESOLVED` مع `resolved_by`, `resolved_at`, `resolution_request_hash`, `resolution_operation_id`.
7. يكتب `sync_conflict_events` (`CONFLICT_RESOLVED`) و`audit_logs` (`CONFLICT_RESOLVED`) و`sync_operation_outcomes`.
8. يفتح التالي `QUEUED` لنفس الهدف بترتيب `created_at, id`: يقفله، يحوّله إلى `PENDING`، يضيف `CONFLICT_OPENED` و`audit_logs` (`CONFLICT_OPENED`).
9. لا يحذف التعارض ولا يعدّل snapshot fingerprints.

إعادة المحاولة بنفس `resolution_operation_id` ونفس الطلب تعيد النتيجة `duplicate=true` دون حدث ثانٍ. اختلاف الطلب معرّف محفوظ يرفض عبر `request_hash`.

### 10.4 إلغاء التعارض `cancel_sync_conflict`

- للمالك + `sync.manage` فقط، مع سبب 20–500 حرفاً ورمز سبب من قائمة C1: `DUPLICATE_OPERATION`, `STALE_DEVICE_STATE`, `SUPERSEDED_BY_LATER_OPERATION`, `INVALID_BUSINESS_INTENT`, `OTHER_WITH_EXPLANATION`.
- يقفل التعارض، يتأكد أنه `PENDING` (الإلغاء لا يُطبّق العملية).
- يضبط `resolution_status='CANCELLED'`, `cancellation_reason_code`, `resolution_notes`, `resolved_by`, `resolved_at`, `resolution_operation_id`.
- يحدّث Outbox المرتبط إن وُجد إلى `CANCELLED` دون حذف الحمولة، ويكتب `sync_conflict_events` و`audit_logs` و`sync_operation_outcomes`.
- يفتح التالي `QUEUED` بنفس القاعدة.
- لا يجوز إلغاء تعارض أثره التجاري نُفّذ بالفعل؛ في هذه الحالة يُرفض ويُوجَّه المالك إلى التصحيح/الحل.

### 10.5 إيصال النتيجة النهائية إلى الجهاز

لأن C3 لا ينشئ `sync_outbox` خادمياً وتعارضات الجهاز غالباً محلية، يضاف في C4.2:
- جدول `sync_operation_outcomes(store_id, operation_id, status, conflict_id, resolution_operation_id, updated_at)` فريد `(store_id, operation_id)`.
- RPC قراءة محصور بـ`p_store_id` + `p_operation_id` + جهاز/مستخدم العملية، يعيد الحالة النهائية إن وُجدت.
- C4.3 قبل إرسال أي عملية `CONFLICT` يستعلم عن نتيجتها؛ إذا كانت `RESOLVED/CANCELLED` يثبّتها محلياً ولا يعيدها للإرسال.
- هذا لا يمنح الجهاز حق حل التعارض؛ القراءة فقط لحالة عمليته.

---

## 11. مراحل C4

### C4.1 — Invoice Lifecycle

**النطاق:**
- Preflight C4.0 للقراءة فقط: `assert_phase_a_c4_preconditions()` + `preflight_invoice_stock_links(p_store_id)`.
- هجرة البنية: أعمدة الإصدارات، `invoice_item_id/correction_id/reversal_of_movement_id`، القيود والفهارس، جداول التصحيح الأربعة، `reverses_journal_entry_id`، حساب `2120`، توسيع أنواع مصادر اليومية، `v_invoice_effective_lines`.
- تعديل `process_sale_invoice_pre_accounting` لتسجيل `invoice_item_id`.
- تقوية مسارات الكتابة القديمة (§9.2) وإضافة `_lock_store_sync_counter`.
- تنفيذ RPCs: `process_invoice_void`, `process_invoice_amendment`, `process_invoice_settlement_reversal`, `process_invoice_refund_payout` (مع أجهزة).
- تنفيذ الدوال الداخلية `_execute_invoice_*`, `_assert_invoice_financial_integrity`.
- تحديث `process_customer_payment` و`process_sale_return` لتحديث `settlement_version` وقراءة البنود السارية، دون كسر C3.
- اختبارات SQL لـC4.1 (الإلغاء، التعديل، الإصدارات، المخزون، الدفعات، الالتزامات، الصلاحيات، rollback).

**شروط الإغلاق:**
- Preflight يعمل على قاعدة CI الجديدة ولا يغيّر صفاً.
- أي فاتورة قديمة `PROVABLE` لا تزال بلا ربط حتى تشغيل مسار الربط المعتمد؛ لا ربط تلقائي.
- كل اختبارات C4.1 واختبارات C3/C2/المحاسبة السابقة تمر على PostgreSQL 16.
- لا مسار كتابة يدخل صفاً تجارياً دون قفل العدّاد أولاً (مُثبت باختبار جلستين).
- `flutter analyze` و`flutter test` لا تتأثران (C4.3 لم تبدأ بعد).

### C4.2 — Conflict Resolution

**الاعتماد:** C4.1 مغلقة.

**النطاق:**
- كشف `INVOICE` لإصدارات البنود/التسوية في مسارات C4 والدفع/المرتجع.
- `resolve_invoice_conflict` و`cancel_sync_conflict` مع الذرية وإعادة المحاولة.
- فتح التالي `QUEUED` بالترتيب.
- `sync_operation_outcomes` وتوسيع `sync_outbox` الخادمي بـ`RESOLVED/CANCELLED`.
- اختبارات جلستين/جهازين لكل ترتيب وصول، واختبارات rollback عند فشل التدقيق/المخزون/اليومية.
- عدم لمس `resolve_sync_conflict` العامة.

**شروط الإغلاق:**
- لا يمكن حل/إلغاء تعارض `INVOICE` من البائع أو من مستخدم متجر آخر.
- إعادة المحاولة نفسها لا تضيف حدثاً/قيداً/حركة/ائتماناً.
- اختلاف الطلب معرّف محفوظ يُرفض.
- لا تعارض يبقى معلقاً بسبب فشل جزئي، ولا `QUEUED` يُفقد.
- لا Deadlock في اختبارات التزامن الخمسة المطلوبة.

### C4.3 — Flutter / SQLite / Acceptance

**الاعتماد:** عقد C4.1 وC4.2 مغلقان.

**النطاق:**
- إضافة `SyncOperationType` الجديدة: `invoiceVoid`, `invoiceAmendment`, `invoiceSettlementReversal` (وأي عملية استرداد لاحقة عند تفعيلها).
- إرسال `expected_billing_version` و`expected_settlement_version` وفق العملية، وبيانات المستند.
- دعم حالات Outbox النهائية `RESOLVED` و`CANCELLED` في SQLite و`OfflineStore` و`SyncEngine`، ومنع الإرسال التلقائي/اليدوي.
- استعلام `sync_operation_outcomes` قبل إرسال عملية `CONFLICT`.
- إضافة الجداول/الأعمدة الجديدة إلى pull/snapshot عند الحاجة: إصدارات الفاتورة، مستندات التصحيح وبنودها، الالتزامات، `invoice_item_id` للحركة. لا تُضاف واجهة UI جديدة في C4.
- اختبارات Flutter: العملية الجديدة، رفض البائع، عدم إعادة إرسال `RESOLVED/CANCELLED`، استقبال `CONFLICT` ثم النتيجة النهائية، إعادة المحاولة بنفس `operation_id`.
- تحديث سكربت قبول/CI ليشمل القاعدة الجديدة وإعادة تشغيل migrations للتحقق من idempotency.

**شروط الإغلاق:**
- `flutter analyze` نظيف و`flutter test` كامل أخضر.
- اختبارات SQL كاملة وسكربتات التزامن، بما فيها الجديدة، خضراء على PostgreSQL 16.
- إعادة تشغيل migrations على قاعدة فارغة جديدة ثم إعادة التشغيل على قاعدة مطبقة مسبقاً تنجح دون تغيير أو تكرار.
- لا توجد عملية نهائية تُرسل في أي مسار.

---

## 12. مصفوفة القبول (24 اختباراً على الأقل)

جميع الاختبارات على PostgreSQL 16، وعلى قاعدة فارغة تُطبّق migrate chain كاملة، إلا ما ينص على خلاف ذلك. اختبارات التزامن تستخدم جلستين حقيقيتين وجهازين مسجلين وحاجزاً تزامنياً.

| # | الاختبار | الإجراء المتوقع | النتيجة المقبولة | الطبقة / المرحلة |
|---|---|---|---|---|
| 1 | إلغاء فاتورة غير مدفوعة | بيع آجل 100، إلغاء المالك بإصدارين صحيحين | `CANCELLED`، `remaining=0`، عكس كل حركة `OUT` بـ`RETURN_IN` مع `reversal_of_movement_id`، قيد متوازن، لا تغيير في مدفوعات/ائتمان | SQL / C4.1 |
| 2 | إلغاء فاتورة مدفوعة بعد تسوية موثقة | بيع 100 ودفع 60، إلغاء مع `REFUND` أو `CREDIT` | عكس تخصيص 60 بسطر تسوية، رصيد/التزام 60 مطابق، قيد `INVOICE_VOID` مربوط بالأصلي، الفاتورة `CANCELLED`، لا حذف للدفعة | SQL / C4.1 |
| 3 | رفض إلغاء فاتورة لها مرتجع | إنشاء مرتجع على الفاتورة ثم محاولة إلغاء | رفض `INVOICE_HAS_RETURN`، صفر تغيير في الفاتورة/المخزون/اليومية | SQL / C4.1 |
| 4 | تعديل كمية بند | بيع كمية 3 ثم تعديل إلى 2 | `billing_version` و`settlement_version` +1، حركة `RETURN_IN` واحدة بمرجع الأصل، الكمية السارية 2، الإجمالي الجديد، الفرق المحاسبي والمخزني صحيح | SQL / C4.1 |
| 5 | تعديل سعر بند | بيع سعر 50 ثم تعديل إلى 40 | لا حركة مخزون، فرق الإيراد 10، تحديث المتبقي/الدين، القيد متوازن، الإصداران +1 | SQL / C4.1 |
| 6 | إضافة/حذف بند وتغيير المنتج | إضافة بند جديد، حذف بند قائم، ومحاولة تغيير `product_id` لبند | الإضافة/الحذف مسموحان ومُدقّقان بحركات عكسية/أصلية؛ تغيير المنتج مرفوض `INVOICE_LINE_PRODUCT_IMMUTABLE`؛ لا حذف لصف `invoice_items` | SQL / C4.1 |
| 7 | مبلغ زائد بعد تعديل فاتورة مسددة | بيع 100 بدفعة 100 ثم تعديل إلى 80 مع `CREDIT`، ومرة مع `REFUND` | `net_paid=80`، الفاتورة `PAID`، `remaining=0`؛ الأول: `credit_balance +20` و`2100=20`؛ الثاني: التزام 20 و`2120=20`؛ لا تعديل للدفعة الأصلية | SQL / C4.1 |
| 8 | دفعة موزعة على عدة فواتير | دفعة 100 موزعة 40/60 على فاتورتين، ثم عكس تخصيص الفاتورة الأولى | يُعكس صف 40 فقط؛ تخصيص الثانية 60 وتاريخ الدفعة ومبلغها بلا تغيير؛ الفاتورة الأولى تستعيد 40 مستحقاً؛ ائتمان/التزام 40؛ لا تكرار | SQL / C4.1 |
| 9 | توازن كل قيود اليومية | بعد كل سيناريو سابق | `total_debit = total_credit` لكل قيد، وربط المصدر والمستند صحيح، ولا قيدين لنفس المصدر | SQL / C4.1 |
| 10 | صحة أرصدة العميل | مقارنة `current_debt` و`credit_balance` و`customer_ledgers` قبل/بعد | كل تغيير يطابق سطر `ADJUSTMENT`/الدفع، والرصيد مطابق للمعادلة؛ لا رصيد سالب في `credit_balance` | SQL / C4.1 |
| 11 | صحة المخزون بعد التصحيح | مقارنة `stock.quantity` بمجموع الحركات و`reconcile_stock_ledger` | المخزون يساوي الرصيد المتوقع، لا حركة يتيمة، الحركة الأصلية باقية والحركة التصحيحية مرتبطة | SQL / C4.1 |
| 12 | منع عكس حركة مخزون مرتين | محاولة عكس الحركة الأصلية عبر مستندين أو إعادة نفس المستند | الفشل عبر `uq_stock_movements_reversal_of`/التحقق، صفر حركة ثانية، صفر مخزون إضافي | SQL / C4.1 |
| 13 | حركات قديمة لا يمكن ربطها بثقة | بيانات قديمة: بند بلا حركة، بند بمنتج مكرر بحركتين، كمية/وحدة/موقع مختلف | `preflight_invoice_stock_links` يخرج `BLOCKED` مع السبب والتفصيل؛ لا تعديل؛ لا ربط آلي؛ إلغاء/تعديل الفاتورة القديمة مرفوضان | SQL / C4.1 |
| 14 | فشل التدقيق وRollback | trigger يفشل كتابة `audit_logs` أثناء إلغاء/تعديل | RPC يفشل؛ لا مستند تصحيح، لا حركة مخزون، لا قيد، لا تحديث فاتورة/عميل، لا claim جديد | SQL / C4.1 |
| 15 | فشل حركة المخزون وRollback | trigger يفشل `stock_movements` أثناء تعديل كمية | RPC يفشل؛ لا مستند/قيد/تحديث فاتورة/عميل؛ المخزون كما قبل | SQL / C4.1 |
| 16 | فشل قيد اليومية وRollback | trigger/حساب يفشل `_post_journal_entry` | RPC يفشل؛ لا مستند/حركة/تحديث/التزام؛ القيود السابقة سليمة | SQL / C4.1 |
| 17 | إعادة إرسال العملية نفسها | إعادة نفس `operation_id` ونفس الحمولة لإلغاء/تعديل/دفع | نتيجة `replayed=true`، لا مستند/حركة/قيد/تدقيق ثانٍ | SQL + Flutter / C4.1-C4.3 |
| 18 | إعادة `operation_id` بحمولة مختلفة | نفس المعرّف مع مبلغ/بند/سبب مختلف | رفض (`23505`/`ATK01` أو رفض hash)، صفر كتابة، لا تغيير على المستند الأصلي | SQL + Flutter / C4.1-C4.3 |
| 19 | عمليتان متزامنتان على الفاتورة نفسها | جلستان تعديل/إلغاء بإصدار متوقع نفسه وتوقيت متزامن | فائز واحد فقط؛ الثاني لا يكتب مستنداً/قيداً/حركة ثانية؛ يحصل على تعارض/رفض متسق | SQL جلستان / C4.2 |
| 20 | تزامن الدفع مع تعديل الفاتورة | جلستان: دفع + تعديل/إلغاء، بترتيبي وصول | لا ضياع دفعة ولا خصم مزدوج؛ إذا سبق الدفع ثم قلّ التعديل ينتج ائتمان/استرداد صحيح؛ إذا أصبح الدفع غير صالح يُسجَّل تعارض/رفض بلا تطبيق جزئي | SQL جلستان / C4.2 |
| 21 | تزامن المرتجع مع الإلغاء | جلستان: مرتجع + إلغاء بترتيبي وصول | أحدهما ينجح؛ الآخر يفشل `INVOICE_HAS_RETURN`/تعارض `INVOICE`؛ لا عكس مخزون مزدوج ولا قيد مكرر | SQL جلستان / C4.2 |
| 22 | تزامن C4 مع مسار كتابة قديم | C4 مع `apply_outbox_operation`/`soft_delete_record`/`resolve_sync_conflict` على منتج/عميل مشترك، بترتيبي وصول | لا Deadlock؛ أحدهما ينتظر العدّاد ثم يكمل؛ لا كتابة جزئية ولا صف بلا change-log | SQL جلستان / C4.1-C4.2 |
| 23 | قاعدة جديدة ثم إعادة migrations | تطبيق chain كامل على قاعدة فارغة، تشغيل الاختبارات، ثم إعادة تطبيق migrations على قاعدة مطبقة | كل migration idempotent حيث صُممت، لا تغيير في البيانات/القيود، الاختبارات تبقى خضراء | CI / C4.3 |
| 24 | صلاحيات المالك والبائع | بائع يملك `sales.void`/`sales.write` يحاول إلغاء/تعديل/عكس/حل تعارض؛ مالك ينفذ | البائع يُرفض `42501` في كل مسار C4 رغم امتلاكه الصلاحية؛ المالك ينجح وفق صلاحية المجال؛ لا منح صلاحيات جديدة | SQL + Flutter / C4.1-C4.2 |

اختبارات إضافية مطلوبة صراحةً:
- **مخزن واحد فعلي:** فاتورة بأكثر من بند على `main` فقط؛ لا توجد مواقع أخرى في التصحيح؛ إلغاء/تعديل يستخدمان الموقع نفسه، ومحاولة ربط حركة بموقع آخر تُصنّف `WRONG_REFERENCE`.
- **دفعات جزئية متعددة ثم عكس التسوية بالكامل:** دفعتان 30 و20 على فاتورة 100، ثم عكس التسوية الكاملة 50؛ `net_paid=0`، الحالة `OPEN`، `remaining=100`، ائتمان/التزام 50، لا حذف للدفعتين ولا تعديل لتاريخهما.
- **تعديل متتابع على الفاتورة نفسها:** تعديل كمية ثم تعديل سعر ثم إلغاء مرفوض `INVOICE_HAS_AMENDMENT`، مع بقاء المخزون/القيود/الأرصدة/سجل التصحيحات متطابقة بعد كل خطوة.
- **عكس تخصيص فاتورة واحدة من دفعة موزعة على ثلاث فواتير:** لا تتغير تخصيصات الفاتورتين الأخريين، والدفعة الأصلية كما هي.
- **فشل `payout`:** فشل قيد/تدقيق أثناء دفع التزام استرداد لا يترك `PAID` ولا قيداً ناقصاً؛ إعادة المحاولة بنفس العملية بعد الإصلاح تنجح مرة واحدة.

---

## 13. التبعيات بين المراحل

- C4.1 لا يعتمد على C4.2، لكن C4.2 يعتمد على جداول التصحيح والإصدارات و`outcomes` ويجب ألا يبدأ قبل إغلاقها.
- C4.3 يعتمد على عقود C4.1 وC4.2 النهائية؛ لا يمكن إرسال حقول إصدارات من Flutter قبل تثبيت أسمائها وسلوكياتها.
- تقوية مسارات الكتابة القديمة شرط داخل C4.1، لأن اختبارات C4.2 لا يمكن أن تثبت غياب Deadlock قبل ذلك.
- Preflight وربط الحركات القديمة شرط قبل أي تصحيح فاتورة قديمة؛ لا يمنعان تصحيح الفواتير الجديدة التي تحمل `invoice_item_id`.
- تحديث `process_sale_return` لقراءة البنود السارية شرط في C4.1 لئلا يتعارض تعديل البنود مع المرتجعات لاحقاً.

---

## 14. المخاطر والأسئلة الفنية المتبقية

1. **المخزن الواحد غير مفروض في المخطط:** توجد مواقع متعددة وRPCs تحويل مخزون. C4 سيعاملها كقيد تشغيلي ويرفض أي حركة قديمة على موقع غير رئيسي كـ`WRONG_REFERENCE`، لكن التحويلات قد تظل تنشئ مخزوناً في مواقع أخرى. **سؤال:** هل يُمنع استخدام التحويلات/المواقع الإضافية في الإنتاج قبل C4، أم يُترك ذلك لقرار لاحق؟ لا ينفّذ C4 قيداً جديداً على تعدد المخازن دون قرار مستقل.
2. **حساب `2120` جديد:** غير موجود حالياً. إضافته وتفعيل مسار payout جزء من تصميم C4.1 ويحتاج اعتمادك قبل التنفيذ.
3. **`2110` لا يُعاد استخدامه:** أي طلب لاستخدامه لاسترداد فاتورة يجب أن يُرفض؛ معناه مرتبط بالمرتجعات المجهولة.
4. **فصل تاريخ البنود:** نموذج `invoice_line_revisions` مع إبقاء `invoice_items` بلا تعديل/حذف يزيد تعقيد الاستعلامات وpull. البديل الأبسط هو تعديل `invoice_items` مباشرة، لكنه يخالف مبدأ عدم تعديل سجل الفاتورة المؤكدة. **التوصية:** الإبقاء على النموذج الإلحاقي أعلاه.
5. **تغيير المنتج:** مرفوض في C4. إذا احتاج العمل استبدال منتج مبيعات، يحتاج قراراً وصلاحية منفصلة (لا توجد حالياً صلاحية بديل مبيعات؛ `purchases.receive_substitute` للمشتريات فقط).
6. **Outbox الخادمي غير مرتبط بـC3:** `sync_conflicts.outbox_id` يبقى NULL في مسارات C3. لذلك يلزم `sync_operation_outcomes` وواجهة قراءة للجهاز؛ بدونها لن يعرف جهاز البائع أن عمليته أصبحت `RESOLVED/CANCELLED`.
7. **قيود قديمة لا تستخدم العدّاد:** تم رصدها بدقة؛ يجب تقويتها في C4.1 واختبارها. إذا ظهر مسار قديم آخر في الاختبارات، يُوقف إغلاق C4.1 حتى يُصلح.
8. **المرتجع يمنع التعديل:** هذا قرار متحفظ يمنع تفاعل معقد بين return_items والبنود المعدلة. إذا احتاج العمل تعديلاً بعد مرتجع، يحتاج تصميم مرحلة لاحقة.
9. **`process_customer_payment` يقوي الإصدارات:** يجب عدم كسر C3 (دفعتان صحيحتان)؛ الاختبار 7/C3 يجب أن يبقى أخضر.
10. **اختبار Supabase Auth الحقيقي على Staging** ما زال خارج التنفيذ المحلي وغير متاح في هذه البيئة.

---

## 15. ما يمنع الوصول إلى الإنتاج بعد C4

حتى لو نُفّذت C4.1–C4.3 ونجحت الاختبارات المحلية، يبقى ما يلي مانعاً للإنتاج:
1. اعتماد المالك الصريح لـRevision 4 وحدود التنفيذ قبل أي Migration.
2. حسم سؤال المخزن الواحد (منع التحويلات/المواقع الإضافية أو قبول فحص `WRONG_REFERENCE` فقط).
3. اعتماد إضافة حساب `2120` ومسار `payout` وسياسة `CREDIT` مقابل `REFUND`.
4. تشغيل Preflight على نسخة/Staging حقيقية ومراجعة قائمة الحركات القديمة `BLOCKED`؛ لا ربط آلي.
5. نجاح `tests/supabase-auth-smoke.sh` الحقيقي على Staging بصلاحيات owner/seller، بما في ذلك رفض البائع لعمليات C4.
6. نجاح CI الكامل على PostgreSQL 16 (SQL + التزامن) و`flutter analyze`/`flutter test` على رأس واحد.
7. اختبار الترحيل وإعادة التشغيل على قاعدة جديدة ثم على قاعدة مطبقة، مع توثيق النتائج وأرقام التشغيل.
8. تقرير C4 النهائي وتصحيح رأس C3 إن لزم، ثم مراجعة مستقلة قبل النشر.
9. عدم وجود أي `BLOCKED` قديم يُراد تصحيحه دون مسار ربط/معالجة يدوي معتمد.
10. عدم نشر Flutter UI جديد ضمن C4؛ أي واجهة للمالك لاحقاً تحتاج مراجعة مستقلة.

---

## 16. خارج النطاق صراحةً

- لا تنفيذ الآن: لا Migration، لا SQL، لا Dart، لا Commit، لا Push، لا دمج، لا نشر. (يستثني §17: تنفيذ C4.1 المحلي المحدود، غير الملتزم.)
- لا تعدد مخازن، ولا منطق توزيع، ولا رمز `MULTI_LOCATION`.
- لا تعديل على `resolve_sync_conflict` العامة ولا على نطاق C3 خارج ما يلزم لتوافق الإصدارات.
- لا حذف/تعديل لصفوف الدفعات أو التخصيصات السابقة.
- لا حل تلقائي للتعارضات، ولا Last Write Wins، ولا حذف Outbox.
- لا استرداد نقدي تلقائي غير موثق؛ payout عملية مستقلة موثقة.
- لا تغيير في D-029 (الضريبة صفر) ولا في D-057 (استبدال المشتريات).
- لا واجهة Flutter جديدة، ولا تغيير في إعدادات Supabase أو Staging/Production.

---

## 17. حالة تنفيذ C4.1 المحلية (تحديث 2026-12-17؛ checkpoint 2026-12-18)

**الحالة الرسمية:** C4.1 — Implemented locally, pending acceptance.

**Checkpoint 2026-12-18:** C4.1 Acceptance: مفتوح. C4.2: لم يبدأ. Flutter: لم يبدأ. Production: غير مصرح به. لا انتقال إلى C4.2 قبل إغلاق بوابة قبول C4.1.

### 17.1 ما نُفّذ محلياً

- **تقوية ترتيب الأقفال:** إضافة `_lock_store_sync_counter`، وإعادة ترتيب مسارات الكتابة القديمة (`apply_outbox_operation`, `resolve_sync_conflict`, `soft_delete_record`, `create_store_location`, `deactivate_store_location`) بحيث تُفحص الهوية والصلاحية أولاً، ثم يُقفل `store_sync_counters`، ثم صف Outbox/التعارض `FOR UPDATE`، ثم الصف الهدف.
- **إعادة التحقق بعد الانتظار:** `resolve_sync_conflict` و`apply_outbox_operation` يعيدان قراءة الحقول المؤثرة في القرار بعد الحصول على القفل.
- **Preflight:** تعريف `preflight_invoice_stock_links(p_store_id)` للقراءة فقط مع تصنيف `PROVABLE/BLOCKED` وسبب الرفض.
- **تصحيحات لاحقة:** تصنيف أخطاء Outbox العابرة و`ATK01`، وعدم استهلاك ميزانية الإعادة، وتنظيف صف العدّاد الكسول عند rollback.
- **الملفات:** 3 migrations في `supabase/migrations/` (`20261216100000`, `20261216120000`, `20261217120000`) و5 اختبارات في `tests/`.

### 17.2 ما نُفّذ اختبارياً وما لم يُختبر

- نجحت محلياً على PostgreSQL 16.16 مع pgcrypto 1.3: regression SQL الثلاثة، وسيناريوهات التزامن المبلّغ عنها في `phase-a-c4-1-final-concurrency.sh` و`phase-a-c4-1-lock-order-prevention.sh` (بما فيها الضابط السلبي الذي ينتج `40P01` حقيقياً).
- نجاح اختبارات التزامن محصور في المسارات والسيناريوهات المذكورة؛ لا يُعمَّم على كل مسارات الكتابة.
- `preflight_invoice_stock_links` مختبر على fixtures محلية فقط. **لم يُشغَّل على نسخة مستعادة ومعتمدة من بيانات المشروع الفعلية.**

### 17.3 Git

- **Commit:** `0bd7be1b7c6c7963a1133ea61e63092ebdd1305e` — `Complete C4.1 local implementation and evidence`. يجمع 11 ملفاً: `docs/PHASE_A_C3_REPORT.md` (تعديل 3 أسطر)، وثيقتا C4، migrations الثلاثة، والاختبارات الخمسة.
- **الفرع:** `work/phase-a-foundation` المحلي والبعيد كلاهما عند `0bd7be1`. شجرة العمل نظيفة.
- **`main`:** على `66ea0d9` دون تغيير. لم يحدث دمج إلى `main`.
- **النشر:** لم يحدث نشر إلى Production أو Staging. لم تُطبَّق أي migrations على قاعدة المشروع.
- **ملاحظة:** هذا الحفظ لا يعني قبول C4.1 أو إغلاقها.

### 17.4 الإغلاق

- C4.1 **غير مغلقة**، و**C4.1 Acceptance مفتوح**. شروط القبول والإغلاق في §11 لم تكتمل: `preflight_invoice_stock_links(p_store_id)` على نسخة Backup معتمدة من بيانات المشروع الفعلية (قراءة فقط)، ومراجعة نتائج تصنيف الروابط القديمة `PROVABLE/BLOCKED`، ومراجعة صفوف `BLOCKED`، وباقي نطاق C4.1 التصميمي (الإصدارات، مستندات التصحيح، الحساب 2120، الـRPCs).
- C4.2 **لم يبدأ**. Flutter **لم يبدأ**. لا بدء لأي منهما قبل إغلاق بوابة قبول C4.1.
- لا تطبيق على قاعدة المشروع، ولا على Production/Staging. Production غير مصرح به.

### 17.5 أوامر تشغيل الاختبارات محلياً

**المتطلبات:** PostgreSQL 16 مع `pgcrypto`، وأدوار `anon` و`authenticated` و`service_role`، وschema `auth` مع `auth.uid()` و`auth.users`، وقاعدة اختبار معزولة مطبَّق عليها migrate chain. المتغيرات: `PGHOST` (افتراضي `localhost`)، `PGPORT` (`5432`)، `PGUSER` (`postgres`)، `PGDATABASE` (`atack_plus_test`)، `PGPASSWORD` (إلزامي للسكربتات). تحتاج السكربتات أيضاً `bash` و`psql` و`jq`.

```bash
export PGHOST=localhost PGPORT=5432 PGUSER=postgres PGDATABASE=atack_plus_test PGPASSWORD=<password>

# SQL regressions: كل ملف ينشئ بياناته داخل معاملة وينفذ ROLLBACK
psql -X -v ON_ERROR_STOP=1 -f tests/phase-a-c4-1-preflight-lock-ordering-regression.sql
psql -X -v ON_ERROR_STOP=1 -f tests/phase-a-c4-1-corrective-regression.sql
psql -X -v ON_ERROR_STOP=1 -f tests/phase-a-c4-1-final-corrective-regression.sql

# Two-session concurrency scripts: تنشئ fixtures خاصة بها
bash tests/phase-a-c4-1-final-concurrency.sh
bash tests/phase-a-c4-1-lock-order-prevention.sh
```

**ملاحظة:** `tests/phase2-outbox-real-deadlock.sh` القديم لم يُعدّل، وهو غير متوافق مع تصميم ترتيب الأقفال الجديد.


---

## 18. قرار إغلاق C4.1 والانتقال إلى C4.2 — 2026-12-18

**قرار المالك:** إغلاق C4.1 والانتقال إلى المرحلة التالية لتجنب تعطيل تقدم المشروع في مرحلة واحدة.

**حالة C4.1: مغلقة إدارياً ضمن نطاق التنفيذ الذي أُنجز فعلياً، مع استثناءات معلنة.** يشمل الإغلاق:
- تقوية ترتيب الأقفال في المسارات الخمسة المذكورة في §17.1، مع إعادة التحقق بعد الانتظار في المسارين المحددين.
- تصحيح تصنيف أخطاء Outbox وسلوك إعادة المحاولة.
- تنفيذ Preflight للقراءة فقط واختباره محلياً.
- اختبارات الانحدار والتزامن المحلية الموثقة في §17.2.
- إغلاق فحص الروابط التاريخية على STAGING باعتباره **N/A حالياً**: فحص قراءة فقط بتاريخ 2026-12-18 أظهر صفراً في `invoices` و`invoice_items` و`stock_movements` و`purchases` و`stock`. لم تُطبّق migrations على STAGING.

**حدود الإغلاق — لا تعني اكتمال دورة حياة الفاتورة:** العناصر التالية مؤجلة صراحةً، وليست وظائف مكتملة:
- إلغاء الفاتورة وتعديلها ومستندات التصحيح وإصدارات البنود والتسويات.
- حساب `2120` ومسار دفع الاسترداد.
- تحديث مسارات الدفع والمرتجعات للعمل مع الإصدارات والبنود الفعالة.
- اختبارات القبول التجارية والمحاسبية الكاملة لهذه الوظائف.
- التحقق من جميع مسارات الكتابة المتزامنة غير المشمولة بالاختبارات الحالية.
- تطبيق migrations والتحقق منها على STAGING.

**المرحلة التالية: C4.2 — بدأت كمرحلة تدقيق وإعادة مواءمة للنطاق، وليس كتنفيذ برمجي بعد.** قبل التنفيذ، يجب أن يعالج تدقيق C4.2 التبعيات المؤجلة أعلاه؛ لا يجوز افتراض وجود invoice versions أو correction documents أو `v_invoice_effective_lines` قبل إنشائها والتحقق منها. تُدمج المتطلبات السابقة التي لا يمكن فصلها عن حل تعارضات الفواتير في خطة C4.2 الموحدة، ثم تُعرض للموافقة الواحدة قبل التنفيذ.

**القيود المستمرة:** لا دمج إلى `main`، لا نشر، لا تطبيق migrations على STAGING أو Production، ولا بدء Flutter UI. لا تُعتبر المنظومة جاهزة للإنتاج. تبقى بوابات التحقق البيئي والأمن والقبول النهائي قائمة.

**المرجع:** قرار المالك في محادثة 2026-12-18، وقراءة STAGING للقراءة فقط في التاريخ نفسه.

---

## 19. تصحيح توثيقي لقرار الإغلاق — 2026-12-18

هذا القسم يصحح أي عبارة في §18 تفيد بأن دورة حياة الفاتورة أو حساب `2120` أو مسار الاسترداد غير مكتمل/مؤجل على سبيل الجزم.

لم يصدر عن المالك تصريح بأن هذه الوظائف غير مكتملة. الاستنتاج السابق بُني على وصف نطاق التنفيذ في الوثائق، وليس على تدقيق شامل حديث لجميع الشيفرات والترحيلات والاختبارات التي قد تثبت تنفيذها. لذلك **حالتها الفعلية غير محسومة في هذا السجل**، ولا يجوز تصنيفها مكتملة أو غير مكتملة قبل فحص المستودع الحالي وأدلة الاختبارات.

قرار إغلاق C4.1 والانتقال إلى C4.2 يبقى سارياً. يبدأ C4.2 بتدقيق حالة هذه المكونات من المصدر والاختبارات أولاً، ويعيد استخدام ما هو منفذ فعلاً بدلاً من افتراض غيابه أو إعادة تنفيذه. لا تُدرج أي وظيفة كعمل متبقٍ إلا بعد إثبات ذلك بفحص محدد.

---

## 20. قرار المالك النهائي — الإغلاق المزدوج ونطاق C4.2 — 2026-12-18

**حالة C4.1 (تمييز ملزم، لا يُحذف ولا ينسخ أحد شقيه الآخر):**

| الحالة | القرار |
|---|---|
| الإغلاق الإداري والانتقال إلى المرحلة التالية | **مغلق** |
| القبول التقني الكامل — Production Acceptance | **مفتوح** |

- الإغلاق الإداري قرار لوقف الدوران في المرحلة، وليس شهادة أن دورة حياة الفاتورة اجتازت القبول.
- يبقى Production Acceptance مفتوحاً بكل شروطه في §15 وبوابة الإنتاج.

**نطاق C4.2:** معتمد من حيث النطاق، وليس تنفيذياً بعد. الشروط الملزمة:
1. لا إعادة تنفيذ `process_sale_return` أو `process_customer_return_settlement` أو `process_purchase_return`؛ تُفحص وتُربط بالمسارات الجديدة عند الحاجة فقط.
2. لا افتراض بوجود `2120`؛ يُتحقق من دليل الحسابات ويُنفَّذ الناقص فقط.
3. تغطية الإلغاء والتعديل والإصدارات والتسوية والاسترداد وحل التعارضات.
4. فحص دورة `QUEUED` كاملة، لا تغيير حالة التعارض فقط.
5. إثبات عدم إعادة إرسال العمليات النهائية حتى بعد إعادة تشغيل التطبيق أو المزامنة.
6. لا تغيير في صلاحيات البائع أو المالك خارج القرارات المعتمدة.

**الفرع:** حُدِّث المحلي من `bde9a1f` إلى `1bd23ec` بـFast-forward فقط بعد التحقق من نظافة الشجرة وعدم وجود commits محلية مفقودة. لا `reset --hard` ولا إعادة كتابة تاريخ.

**التفويض:** التدقيق النهائي وإعداد الخطة التفصيلية واختباراتها — منجز في `docs/PHASE_A_C4_2_EXECUTION_PLAN.md`. التنفيذ (migrations/SQL/اختبارات/طبقة المزامنة) يبدأ بموافقة واحدة على الخطة، ثم ينفَّذ على ثلاث مراحل متتابعة. لا تطبيق على قاعدة المشروع أو Staging/Production، ولا دمج إلى `main`، ولا نشر، ولا Flutter UI.

---

## 21. حالة C4.2 Phase 1 — تنفيذ محلي وتصحيحات — 2026-12-19

**C4.2 Phase 1: implemented locally. Independent acceptance: OPEN. Phase 2: not started.**

- نُفذت migrations الأربعة واختبارات lifecycle/integration/concurrency/replay محلياً على PostgreSQL 16 معزول.
- تصحيحات المراجعة منفذة: preflight للمالك فقط؛ تسجيل تعارض `INVOICE` كنتيجة منظمة محفوظة لكل من VOID/AMENDMENT/SETTLEMENT_REVERSAL والمرتجع؛ حماية إصدار المرتجع؛ قفل الحركة الأصلية ومنع العكس المتزامن الزائد؛ اختبارات تزامن بجلستين.
- `phase3-accounting-regression` ينجح في ترتيب CI بعد `phase2-business-regression` على قاعدة الأساس وقاعدة C4.2.
- لا تطبيق على قاعدة المشروع أو Staging/Production، ولا دمج إلى `main`، ولا نشر، ولا Flutter UI.
- الأدلة والنتائج في `docs/phase-a-c4-2-review/README.md`.
