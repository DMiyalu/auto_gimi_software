import { FieldValue, Firestore, Timestamp } from "firebase-admin/firestore";

import { getMailConfig, sendEmail } from "../reporting/mailer";
import { isValidReportEmail, normalizeEmail } from "../reporting/emailValidation";
import { buildClosureEmail, type CaisseClosure } from "./closureTemplate";

/** Canal de notification d'une clôture (email aujourd'hui, WhatsApp demain). */
export interface ClosureNotifier {
  readonly name: string;
  notify(args: {
    db: Firestore;
    ownerId: string;
    closure: CaisseClosure;
  }): Promise<"sent" | "skipped">;
}

export const emailClosureNotifier: ClosureNotifier = {
  name: "email",
  async notify({ db, ownerId, closure }) {
    const ownerSnap = await db.collection("users").doc(ownerId).get();
    const emailRaw = ownerSnap.get("email");
    if (!isValidReportEmail(emailRaw)) return "skipped";
    const email = buildClosureEmail(closure);
    await sendEmail(getMailConfig(), { to: normalizeEmail(emailRaw), ...email });
    return "sent";
  },
};

/** Pour brancher WhatsApp : ajouter un `ClosureNotifier` à cette liste. */
export const closureNotifiers: ClosureNotifier[] = [emailClosureNotifier];

function asDate(value: unknown): Date | null {
  if (value instanceof Timestamp) return value.toDate();
  if (value instanceof Date) return value;
  return null;
}

function parseBreakdown(raw: unknown): Record<string, number> {
  if (typeof raw !== "string" || raw.length === 0) return {};
  try {
    const parsed = JSON.parse(raw) as unknown;
    if (!parsed || typeof parsed !== "object") return {};
    const result: Record<string, number> = {};
    for (const [key, value] of Object.entries(parsed as Record<string, unknown>)) {
      if (typeof value === "number") result[key] = value;
    }
    return result;
  } catch {
    return {};
  }
}

/** Vrai si la mise à jour fait passer la session à `cloturee` sans notification. */
export function shouldNotify(
  before: Record<string, unknown> | undefined,
  after: Record<string, unknown> | undefined,
): boolean {
  if (!after) return false;
  if (after.statut !== "cloturee") return false;
  if (after.isDeleted === true) return false;
  if (after.notifiedAt) return false;
  return before?.statut !== "cloturee" || !before?.notifiedAt;
}

export async function notifyCaisseClosure(args: {
  db: Firestore;
  establishmentId: string;
  sessionId: string;
  data: Record<string, unknown>;
}): Promise<{ results: Record<string, string>; errors: string[] }> {
  const { db, establishmentId, sessionId, data } = args;
  const sessionRef = db
    .collection("establishments")
    .doc(establishmentId)
    .collection("caisse_sessions")
    .doc(sessionId);

  // Verrou idempotent : une seule notification même si le trigger rejoue.
  const claimed = await db.runTransaction(async (tx) => {
    const snap = await tx.get(sessionRef);
    if (!snap.exists || snap.get("notifiedAt")) return false;
    tx.update(sessionRef, { notifiedAt: FieldValue.serverTimestamp() });
    return true;
  });
  if (!claimed) return { results: {}, errors: [] };

  const estSnap = await db.collection("establishments").doc(establishmentId).get();
  const ownerId = estSnap.get("ownerId") as string | undefined;
  if (!ownerId) return { results: {}, errors: ["ownerId manquant"] };

  const closedById = data.closedByMemberId as string | undefined;
  let closedByName: string | null = null;
  if (closedById) {
    const member = await db
      .collection("establishments")
      .doc(establishmentId)
      .collection("team")
      .doc(closedById)
      .get();
    closedByName =
      (member.get("fullName") as string | undefined) ??
      (member.get("name") as string | undefined) ??
      null;
  }

  const closure: CaisseClosure = {
    establishmentName: (estSnap.get("name") as string | undefined) ?? "Établissement",
    numero: (data.numero as number | undefined) ?? 0,
    openedAt: asDate(data.openedAt),
    closedAt: asDate(data.closedAt),
    montantTheorique: (data.montantTheorique as number | undefined) ?? 0,
    montantDeclare: (data.montantDeclare as number | undefined) ?? 0,
    ecart: (data.ecart as number | undefined) ?? 0,
    nombreCommandes: (data.nombreCommandes as number | undefined) ?? 0,
    detailParMode: parseBreakdown(data.detailParModeJson),
    closedByName,
    note: (data.note as string | undefined) ?? null,
  };

  const results: Record<string, string> = {};
  const errors: string[] = [];
  for (const notifier of closureNotifiers) {
    try {
      results[notifier.name] = await notifier.notify({ db, ownerId, closure });
    } catch (error) {
      results[notifier.name] = "error";
      errors.push(`${notifier.name}: ${String(error)}`);
    }
  }
  await sessionRef.update({ notificationResults: results });
  return { results, errors };
}
