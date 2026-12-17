-- WO-3 negative mutant (Reviewer): remove service_role INSERT on audit_log (state before N-2)
-- test_bo_a09.sql MUST fail with "BO09_FAIL T7"
revoke insert on table public.audit_log from service_role;
revoke insert (actor, action, target, target_id, detail) on table public.audit_log from service_role;
