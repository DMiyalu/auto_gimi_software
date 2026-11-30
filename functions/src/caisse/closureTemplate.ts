/** Données d'une clôture de caisse, telles que synchronisées par l'app. */
export interface CaisseClosure {
  establishmentName: string;
  numero: number;
  openedAt: Date | null;
  closedAt: Date | null;
  montantTheorique: number;
  montantDeclare: number;
  ecart: number;
  nombreCommandes: number;
  detailParMode: Record<string, number>;
  closedByName: string | null;
  note: string | null;
}

const PAYMENT_LABELS: Record<string, string> = {
  cash: "Cash",
  m_pesa: "M-pesa",
  orange_money: "Orange Money",
  airtel_money: "Airtel Money",
  afrimoney: "Afrimoney",
  equity_bcdc: "EquityBCDC",
};

export function formatFc(amount: number): string {
  return `${Math.round(amount).toLocaleString("fr-FR")} FC`;
}

export function formatDateTime(value: Date | null): string {
  if (!value) return "—";
  return value.toLocaleString("fr-FR", {
    timeZone: "Africa/Kinshasa",
    day: "2-digit",
    month: "2-digit",
    year: "numeric",
    hour: "2-digit",
    minute: "2-digit",
  });
}

export function differenceLabel(ecart: number): string {
  if (Math.abs(ecart) < 0.5) return "Caisse juste";
  return `${ecart > 0 ? "+" : "−"}${formatFc(Math.abs(ecart))}`;
}

function escapeHtml(value: string): string {
  return value
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

export function buildClosureEmail(closure: CaisseClosure): {
  subject: string;
  text: string;
  html: string;
} {
  const diff = differenceLabel(closure.ecart);
  const subject =
    `${closure.establishmentName} — Clôture de caisse n°${closure.numero} ` +
    `(${diff})`;

  const modes = Object.entries(closure.detailParMode)
    .sort((a, b) => b[1] - a[1])
    .map(([key, amount]) => ({
      label: PAYMENT_LABELS[key] ?? key,
      amount: formatFc(amount),
    }));

  const rows: Array<[string, string]> = [
    ["Ouverture", formatDateTime(closure.openedAt)],
    ["Clôture", formatDateTime(closure.closedAt)],
    ["Commandes encaissées", String(closure.nombreCommandes)],
    ["Montant application", formatFc(closure.montantTheorique)],
    ["Montant réel déclaré", formatFc(closure.montantDeclare)],
    ["Écart", diff],
  ];
  if (closure.closedByName) rows.push(["Clôturée par", closure.closedByName]);

  const textLines = [
    subject,
    "",
    ...rows.map(([label, value]) => `${label} : ${value}`),
    ...(modes.length > 0
      ? ["", "Par mode de paiement :", ...modes.map((m) => `- ${m.label} : ${m.amount}`)]
      : []),
    ...(closure.note ? ["", `Note : ${closure.note}`] : []),
    "",
    "Message envoyé automatiquement par Zuri Business.",
  ];

  const ecartColor =
    Math.abs(closure.ecart) < 0.5
      ? "#2E7D32"
      : closure.ecart < 0
        ? "#C62828"
        : "#FB8C00";

  const rowHtml = rows
    .map(
      ([label, value]) =>
        `<tr><td style="padding:6px 0;color:#7B819B">${escapeHtml(label)}</td>` +
        `<td style="padding:6px 0;text-align:right;font-weight:700;color:${
          label === "Écart" ? ecartColor : "#101529"
        }">${escapeHtml(value)}</td></tr>`,
    )
    .join("");
  const modesHtml =
    modes.length === 0
      ? ""
      : `<h3 style="font-size:14px;margin:18px 0 6px">Par mode de paiement</h3>` +
        `<table style="width:100%;border-collapse:collapse">${modes
          .map(
            (m) =>
              `<tr><td style="padding:4px 0">${escapeHtml(m.label)}</td>` +
              `<td style="padding:4px 0;text-align:right">${escapeHtml(m.amount)}</td></tr>`,
          )
          .join("")}</table>`;
  const noteHtml = closure.note
    ? `<p style="margin-top:16px;font-style:italic">${escapeHtml(closure.note)}</p>`
    : "";

  const html =
    `<div style="font-family:Arial,sans-serif;background:#F5F6FA;padding:24px">` +
    `<div style="max-width:520px;margin:auto;background:#fff;border:1px solid #E8EAF0;border-radius:12px;padding:24px">` +
    `<h2 style="margin:0 0 4px;color:#101529">Clôture de caisse n°${closure.numero}</h2>` +
    `<p style="margin:0 0 16px;color:#7B819B">${escapeHtml(closure.establishmentName)}</p>` +
    `<table style="width:100%;border-collapse:collapse">${rowHtml}</table>` +
    modesHtml +
    noteHtml +
    `<p style="margin-top:24px;font-size:12px;color:#7B819B">Message envoyé automatiquement par Zuri Business.</p>` +
    `</div></div>`;

  return { subject, text: textLines.join("\n"), html };
}
