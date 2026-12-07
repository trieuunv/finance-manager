CREATE INDEX "admin_audit_logs_action_createdAt_id_idx"
ON "admin_audit_logs" ("action", "createdAt" DESC, "id");
CREATE INDEX "admin_audit_logs_targetType_targetId_createdAt_id_idx"
ON "admin_audit_logs" ("targetType", "targetId", "createdAt" DESC, "id");

-- Application writes can append events, never rewrite or remove prior history.
CREATE FUNCTION protect_admin_audit_history() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'Administrative audit history is append-only'
    USING ERRCODE = '42501';
END;
$$;

CREATE TRIGGER admin_audit_history_append_only
BEFORE UPDATE OR DELETE OR TRUNCATE ON "admin_audit_logs"
FOR EACH STATEMENT EXECUTE FUNCTION protect_admin_audit_history();
