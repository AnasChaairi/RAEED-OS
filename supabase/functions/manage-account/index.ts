// manage-account: advisors create accounts, reset passwords, change roles and delete accounts.
//
// Sign-in is phone number + password with no SMS (NFR7). Supabase's phone sign-in needs an
// SMS provider, so each account uses an internal e-mail address derived from the phone
// number instead (212612345678@phone.raeed.app). The app does the same conversion, so people
// only ever type their phone number.
//
// POST { action: "create", full_name, phone, roles: ["parent" | "instructor" | "advisor"] }
//   Returns { person_id, temporary_password } for the advisor to hand over. If the phone
//   number already has an account (a staff member who is also a parent, say), the roles
//   are added to it and the reply is { person_id, temporary_password: null, existing: true }.
// POST { action: "reset", person_id }
//   Returns { person_id, temporary_password }.
// POST { action: "set_roles", person_id, roles }
//   Replaces the person's roles. Advisors cannot remove their own advisor role.
// POST { action: "delete", person_id }
//   Deletes the account and everything that is only about this person. Someone whose name
//   is on attendance, notes or follow-ups is anonymised instead: the records stay with the
//   academy under "حساب محذوف", and the phone number, roles, devices and sign-in are gone.
//   Advisors cannot delete their own account.
// POST { action: "set_phone", person_id, phone }
//   Fixes a mistyped phone number: the person now signs in with the new number and the
//   same password. Refused with 409 phone_already_registered if another account has it.

import { createClient } from "jsr:@supabase/supabase-js@2";

const ROLES = new Set(["advisor", "instructor", "parent"]);
// No look-alike characters (0/O, 1/l/I), so a password read aloud or written down works.
const ALPHABET = "abcdefghjkmnpqrstuvwxyz23456789";

// The web version of the app (RAEED OS in a browser, added to the iPhone Home Screen) calls
// this from another origin, so the browser asks first (OPTIONS) and needs these headers.
// Access still depends on the caller's sign-in token, checked below.
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, "Content-Type": "application/json" },
  });
}

// Accepts 06…, 07…, +2126…, 2126… with spaces or dashes; returns 2126XXXXXXXX or null.
export function normalizePhone(raw: string): string | null {
  const digits = String(raw).replace(/[\s\-().]/g, "").replace(/^\+/, "");
  const local = digits.startsWith("212") ? digits.slice(3) : digits.replace(/^0/, "");
  return /^[5-7]\d{8}$/.test(local) ? `212${local}` : null;
}

export const phoneToEmail = (phone: string) => `${phone}@phone.raeed.app`;

function temporaryPassword(length = 8) {
  const bytes = crypto.getRandomValues(new Uint8Array(length));
  return Array.from(bytes, (b) => ALPHABET[b % ALPHABET.length]).join("");
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  const admin = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );

  // Who is calling? The platform has already verified the JWT.
  const jwt = (req.headers.get("Authorization") ?? "").replace(/^Bearer /, "");
  const { data: caller, error: callerError } = await admin.auth.getUser(jwt);
  if (callerError || !caller.user) return json({ error: "not_signed_in" }, 401);

  const { data: isAdvisor } = await admin
    .from("person_roles")
    .select("role")
    .eq("person_id", caller.user.id)
    .eq("role", "advisor")
    .maybeSingle();
  if (!isAdvisor) return json({ error: "advisors_only" }, 403);

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json({ error: "invalid_json" }, 400);
  }

  if (body.action === "create") {
    const fullName = String(body.full_name ?? "").trim();
    const phone = normalizePhone(String(body.phone ?? ""));
    const roles = Array.isArray(body.roles) ? body.roles.map(String) : [];
    if (!fullName) return json({ error: "full_name_required" }, 400);
    if (!phone) return json({ error: "invalid_phone" }, 400);
    if (roles.length === 0 || !roles.every((r) => ROLES.has(r))) {
      return json({ error: "invalid_roles" }, 400);
    }

    // Someone already registered with this number: add the roles, keep their password.
    const { data: existing } = await admin
      .from("people")
      .select("id")
      .eq("phone", `+${phone}`)
      .maybeSingle();
    if (existing) {
      const { error } = await admin
        .from("person_roles")
        .upsert(roles.map((role) => ({ person_id: existing.id, role })), { ignoreDuplicates: true });
      if (error) return json({ error: "create_failed" }, 500);
      return json({ person_id: existing.id, temporary_password: null, existing: true });
    }

    const password = temporaryPassword();
    const { data: created, error } = await admin.auth.admin.createUser({
      email: phoneToEmail(phone),
      password,
      email_confirm: true,
      user_metadata: { phone: `+${phone}` },
    });
    if (error || !created.user) {
      const exists = /already/i.test(error?.message ?? "");
      return json({ error: exists ? "phone_already_registered" : "create_failed" }, exists ? 409 : 500);
    }

    const id = created.user.id;
    const { error: personError } = await admin
      .from("people")
      .insert({ id, full_name: fullName, phone: `+${phone}`, must_change_password: true });
    const { error: rolesError } = personError ? { error: personError } : await admin
      .from("person_roles")
      .insert(roles.map((role) => ({ person_id: id, role })));
    if (personError || rolesError) {
      await admin.auth.admin.deleteUser(id); // leave nothing half-created
      return json({ error: "create_failed" }, 500);
    }
    return json({ person_id: id, temporary_password: password });
  }

  if (body.action === "reset") {
    const personId = String(body.person_id ?? "");
    const password = temporaryPassword();
    const { error } = await admin.auth.admin.updateUserById(personId, { password });
    if (error) return json({ error: "reset_failed" }, 400);
    await admin.from("people").update({ must_change_password: true }).eq("id", personId);
    return json({ person_id: personId, temporary_password: password });
  }

  if (body.action === "set_roles") {
    const personId = String(body.person_id ?? "");
    const roles = Array.isArray(body.roles) ? body.roles.map(String) : [];
    if (roles.length === 0 || !roles.every((r) => ROLES.has(r))) {
      return json({ error: "invalid_roles" }, 400);
    }
    if (personId === caller.user.id && !roles.includes("advisor")) {
      return json({ error: "cannot_remove_own_advisor_role" }, 400);
    }
    const { data: person } = await admin.from("people").select("id").eq("id", personId).maybeSingle();
    if (!person) return json({ error: "not_found" }, 404);
    const { error: deleteError } = await admin
      .from("person_roles")
      .delete()
      .eq("person_id", personId)
      .not("role", "in", `(${roles.join(",")})`);
    const { error: insertError } = deleteError ? { error: deleteError } : await admin
      .from("person_roles")
      .upsert(roles.map((role) => ({ person_id: personId, role })), { ignoreDuplicates: true });
    if (deleteError || insertError) return json({ error: "update_failed" }, 500);
    return json({ person_id: personId, roles });
  }

  if (body.action === "set_phone") {
    const personId = String(body.person_id ?? "");
    const phone = normalizePhone(String(body.phone ?? ""));
    if (!phone) return json({ error: "invalid_phone" }, 400);
    const { data: person } = await admin.from("people").select("id").eq("id", personId).maybeSingle();
    if (!person) return json({ error: "not_found" }, 404);
    const { data: other } = await admin
      .from("people")
      .select("id")
      .eq("phone", `+${phone}`)
      .neq("id", personId)
      .maybeSingle();
    if (other) return json({ error: "phone_already_registered" }, 409);

    const { error: authError } = await admin.auth.admin.updateUserById(personId, {
      email: phoneToEmail(phone),
      email_confirm: true,
      user_metadata: { phone: `+${phone}` },
    });
    if (authError) {
      const exists = /already/i.test(authError.message ?? "");
      return json({ error: exists ? "phone_already_registered" : "update_failed" }, exists ? 409 : 500);
    }
    const { error } = await admin.from("people").update({ phone: `+${phone}` }).eq("id", personId);
    if (error) return json({ error: "update_failed" }, 500);
    return json({ person_id: personId, phone: `+${phone}` });
  }

  if (body.action === "delete") {
    const personId = String(body.person_id ?? "");
    if (personId === caller.user.id) return json({ error: "cannot_delete_self" }, 400);
    const { data: person } = await admin.from("people").select("id").eq("id", personId).maybeSingle();
    if (!person) return json({ error: "not_found" }, 404);

    const { error } = await admin.auth.admin.deleteUser(personId);
    if (!error) return json({ person_id: personId, deleted: true });

    // Their name is on records that belong to the academy: anonymise them instead.
    const steps = await Promise.all([
      admin.from("person_roles").delete().eq("person_id", personId),
      admin.from("child_parents").delete().eq("parent_id", personId),
      admin.from("group_instructors").delete().eq("person_id", personId),
      admin.from("devices").delete().eq("person_id", personId),
      admin.from("account_deletion_requests").delete().eq("person_id", personId),
    ]);
    const { error: personError } = await admin
      .from("people")
      .update({ full_name: "حساب محذوف", phone: `deleted-${personId}`, must_change_password: true })
      .eq("id", personId);
    const { error: authError } = await admin.auth.admin.updateUserById(personId, {
      email: `deleted-${personId}@phone.raeed.app`,
      email_confirm: true,
      password: temporaryPassword(32),
      ban_duration: "876000h",
      user_metadata: {},
    });
    if (personError || authError || steps.some((r) => r.error)) return json({ error: "delete_failed" }, 500);
    return json({ person_id: personId, deleted: true, anonymised: true });
  }

  return json({ error: "unknown_action" }, 400);
});
