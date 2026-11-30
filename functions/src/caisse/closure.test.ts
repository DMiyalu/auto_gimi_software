import assert from "node:assert/strict";
import { describe, it } from "node:test";

import { buildClosureEmail, differenceLabel } from "./closureTemplate";
import { shouldNotify } from "./notifyClosure";

describe("buildClosureEmail", () => {
  it("affiche montants, écart et détail par mode", () => {
    const { subject, text, html } = buildClosureEmail({
      establishmentName: "Chez Zuri",
      numero: 12,
      openedAt: new Date("2026-11-30T08:00:00Z"),
      closedAt: new Date("2026-11-30T22:00:00Z"),
      montantTheorique: 150000,
      montantDeclare: 145000,
      ecart: -5000,
      nombreCommandes: 18,
      detailParMode: { cash: 100000, m_pesa: 50000 },
      closedByName: "Jean <Gérant>",
      note: "Billet abîmé",
    });

    assert.match(subject, /Clôture de caisse n°12/);
    assert.match(subject, /−5/);
    assert.match(text, /Montant application : 150/);
    assert.match(text, /M-pesa : 50/);
    assert.match(text, /Note : Billet abîmé/);
    assert.match(html, /Jean &lt;Gérant&gt;/);
  });

  it("caisse juste quand l’écart est nul", () => {
    assert.equal(differenceLabel(0), "Caisse juste");
    assert.equal(differenceLabel(0.2), "Caisse juste");
  });
});

describe("shouldNotify", () => {
  it("notifie uniquement au passage à cloturee sans notifiedAt", () => {
    assert.equal(shouldNotify({ statut: "ouverte" }, { statut: "cloturee" }), true);
    assert.equal(shouldNotify(undefined, { statut: "cloturee" }), true);
    assert.equal(shouldNotify({ statut: "ouverte" }, { statut: "ouverte" }), false);
    assert.equal(
      shouldNotify({ statut: "cloturee" }, { statut: "cloturee", notifiedAt: 1 }),
      false,
    );
    assert.equal(
      shouldNotify({ statut: "ouverte" }, { statut: "cloturee", isDeleted: true }),
      false,
    );
    assert.equal(shouldNotify({ statut: "cloturee" }, undefined), false);
  });
});
