#!/usr/bin/env python3
# AF-04 (.891) · Reviewer fixture · เทียบ inventory ของฐานที่ติดตั้งใหม่ครบชุด (ตามลำดับใน README) กับ snapshot ระบบจริง
# ใช้: python3 compare_inventory.py <fresh.json> <live_snapshot.json>
# ผ่าน = "ALL AF-04 INVENTORY CATEGORIES MATCH" · ไม่ตรง = "AF04_FAIL <หมวด> ..." แล้ว exit 1
# ยกเว้นที่อนุญาต 1 รายการ: login_email(text) — ซอร์สใช้ placeholder __REF7__ แทนโดเมนอีเมลจริงของระบบ (นิยามต่าง · สิทธิ์ต้องตรง)
import json, sys
ALLOW_FN_BODY = {'login_email(p_username text)'}
fresh = json.load(open(sys.argv[1], encoding='utf-8')); live = json.load(open(sys.argv[2], encoding='utf-8'))
cats = ['tables', 'columns', 'constraints', 'indexes', 'policies', 'triggers', 'functions', 'execute', 'grants']
bad = 0
for c in cats:
    f, l = fresh.get(c, []), live.get(c, [])
    if c == 'functions':
        f = [r[:3] + (['*'] if r[0] in ALLOW_FN_BODY else r[3:]) for r in f]
        l = [r[:3] + (['*'] if r[0] in ALLOW_FN_BODY else r[3:]) for r in l]
    fs, ls = {json.dumps(r, ensure_ascii=False) for r in f}, {json.dumps(r, ensure_ascii=False) for r in l}
    only_f, only_l = sorted(fs - ls), sorted(ls - fs)
    print(f'{c}: fresh={len(f)} live={len(l)} only_fresh={len(only_f)} only_live={len(only_l)}')
    for x in only_f[:20]: print(f'  + fresh {x}')
    for x in only_l[:20]: print(f'  - live  {x}')
    if only_f or only_l: bad += 1; print(f'AF04_FAIL {c}')
miss = [r[0] for r in fresh.get('functions', []) if r[0] in ALLOW_FN_BODY]
if len(miss) != len(ALLOW_FN_BODY): bad += 1; print('AF04_FAIL allowlist function missing in fresh build')
if bad: print(f'AF-04 INVENTORY FAILED: {bad} categor(ies)'); sys.exit(1)
print('ALL AF-04 INVENTORY CATEGORIES MATCH')
