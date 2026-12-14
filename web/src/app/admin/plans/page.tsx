"use client";

/**
 * The plans shops can choose: what each costs, what it allows, and how it is
 * shown on the card a shop picks from when its trial or paid time ends.
 */

import { useCallback, useEffect, useState } from "react";

import { AdminShell } from "@/components/AdminShell";
import { Alert, Empty, Field, PageHead } from "@/components/ui";
import { adminApi, type Plan } from "@/lib/admin";
import { useAdmin, useAdminCall } from "@/lib/adminSession";
import { money } from "@/lib/format";

export default function AdminPlansPage() {
  const { admin, signOut } = useAdmin();
  const describe = useAdminCall(signOut);

  const [plans, setPlans] = useState<Plan[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [adding, setAdding] = useState(false);
  const [editing, setEditing] = useState<string | null>(null);

  const load = useCallback(async () => {
    try {
      setPlans(await adminApi.plans());
      setError(null);
    } catch (cause) {
      setError(describe(cause, "Could not load the plans"));
    }
  }, [describe]);

  useEffect(() => {
    if (admin) void load();
  }, [admin, load]);

  async function save(run: () => Promise<unknown>, done: string, failed: string) {
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      await run();
      setNotice(done);
      setAdding(false);
      setEditing(null);
      await load();
    } catch (cause) {
      setError(describe(cause, failed));
    } finally {
      setBusy(false);
    }
  }

  const offered = plans.filter((plan) => plan.is_active);

  return (
    <AdminShell>
      <PageHead
        title="Plans"
        subtitle="What a shop pays, what it is allowed, and how its card reads"
        actions={
          <button
            type="button"
            className="secondary"
            onClick={() => {
              setAdding(!adding);
              setEditing(null);
            }}
          >
            {adding ? "Cancel" : "New plan"}
          </button>
        }
      />

      <Alert>{error}</Alert>
      {notice && <Alert kind="ok">{notice}</Alert>}

      {adding && (
        <PlanForm
          busy={busy}
          onCancel={() => setAdding(false)}
          onSave={(body) =>
            void save(() => adminApi.createPlan(body), `Created ${String(body.code)}.`, "Could not create the plan")
          }
        />
      )}

      <p className="muted">
        Shops whose trial or paid time has ended choose from the plans marked offered, in
        the order shown — {offered.length === 3 ? "three cards side by side" : `${offered.length} card(s)`}.
        A blank limit means unlimited. A shop already over a limit keeps everything it has;
        only its next addition is refused. A new price applies to the next slip and the
        next invoice, never to one already raised.
      </p>

      {plans.length === 0 ? (
        <Empty title="No plans yet">
          Create one: shops need a plan to choose before they can pay.
        </Empty>
      ) : (
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th className="num">Order</th>
                <th>Plan</th>
                <th className="num">Per month</th>
                <th>Longer</th>
                <th className="num">Branches</th>
                <th className="num">Users</th>
                <th className="num">Products</th>
                <th>Offered</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {plans.map((plan) => (
                <PlanRow
                  key={plan.id}
                  plan={plan}
                  open={editing === plan.id}
                  busy={busy}
                  onEdit={() => {
                    setEditing(editing === plan.id ? null : plan.id);
                    setAdding(false);
                  }}
                  onSave={(body) =>
                    void save(
                      () => adminApi.updatePlan(plan.id, body),
                      `Saved ${plan.name}.`,
                      "Could not save the plan",
                    )
                  }
                />
              ))}
            </tbody>
          </table>
        </div>
      )}
    </AdminShell>
  );
}

function PlanRow({
  plan,
  open,
  busy,
  onEdit,
  onSave,
}: {
  plan: Plan;
  open: boolean;
  busy: boolean;
  onEdit: () => void;
  onSave: (body: Record<string, unknown>) => void;
}) {
  return (
    <>
      <tr>
        <td className="num">{plan.sort_order}</td>
        <td>
          {plan.name}{" "}
          {plan.is_featured && <span className="badge ok">most chosen</span>}
          <div className="muted">{plan.code}</div>
        </td>
        <td className="num">{money(plan.monthly_price, plan.currency)}</td>
        <td className="muted">
          {[
            plan.price_3_months && `3 mo ${money(plan.price_3_months, plan.currency)}`,
            plan.price_6_months && `6 mo ${money(plan.price_6_months, plan.currency)}`,
            plan.price_12_months && `year ${money(plan.price_12_months, plan.currency)}`,
          ]
            .filter(Boolean)
            .join(" · ") || "monthly only"}
        </td>
        <td className="num">{plan.max_branches ?? "any"}</td>
        <td className="num">{plan.max_users ?? "any"}</td>
        <td className="num">{plan.max_products ?? "any"}</td>
        <td>
          <span className={plan.is_active ? "badge ok" : "badge muted"}>
            {plan.is_active ? "yes" : "no"}
          </span>
        </td>
        <td className="num">
          <button type="button" className="link" onClick={onEdit}>
            {open ? "Close" : "Edit"}
          </button>
        </td>
      </tr>
      {open && (
        <tr>
          <td colSpan={9}>
            <PlanForm plan={plan} busy={busy} onCancel={onEdit} onSave={onSave} />
          </td>
        </tr>
      )}
    </>
  );
}

/** One form for a new plan and for changing one; the code never changes. */
function PlanForm({
  plan,
  busy,
  onSave,
  onCancel,
}: {
  plan?: Plan;
  busy: boolean;
  onSave: (body: Record<string, unknown>) => void;
  onCancel: () => void;
}) {
  const [form, setForm] = useState({
    code: plan?.code ?? "",
    name: plan?.name ?? "",
    description: plan?.description ?? "",
    features: plan?.features ?? "",
    monthly_price: plan ? String(Number(plan.monthly_price)) : "0",
    currency: plan?.currency ?? "ETB",
    max_branches: plan?.max_branches?.toString() ?? "",
    max_users: plan?.max_users?.toString() ?? "",
    max_products: plan?.max_products?.toString() ?? "",
    sort_order: String(plan?.sort_order ?? 0),
    is_featured: plan?.is_featured ?? false,
    price_3_months: plan?.price_3_months ? String(Number(plan.price_3_months)) : "",
    price_6_months: plan?.price_6_months ? String(Number(plan.price_6_months)) : "",
    price_12_months: plan?.price_12_months ? String(Number(plan.price_12_months)) : "",
    is_active: plan?.is_active ?? true,
  });

  const set =
    (key: keyof typeof form) =>
    (event: React.ChangeEvent<HTMLInputElement | HTMLTextAreaElement>) =>
      setForm({ ...form, [key]: event.target.value });
  const tick = (key: "is_featured" | "is_active") => (event: React.ChangeEvent<HTMLInputElement>) =>
    setForm({ ...form, [key]: event.target.checked });

  const limit = (value: string) => (value.trim() === "" ? null : Number(value));
  const price = (value: string) => (value.trim() === "" ? null : Number(value));
  // What a length would cost at the monthly price, to set a discount against.
  const monthly = Number(form.monthly_price) || 0;
  const atMonthly = (months: number) =>
    monthly > 0 ? `${money(monthly * months, form.currency || "ETB")} at the monthly price` : "blank: not offered";

  return (
    <form
      className="card"
      onSubmit={(event) => {
        event.preventDefault();
        const body: Record<string, unknown> = {
          name: form.name.trim(),
          description: form.description.trim() || null,
          features: form.features.trim() || null,
          monthly_price: Number(form.monthly_price),
          currency: form.currency.trim().toUpperCase() || "ETB",
          max_branches: limit(form.max_branches),
          max_users: limit(form.max_users),
          max_products: limit(form.max_products),
          sort_order: Number(form.sort_order) || 0,
          // Blank: not offered for that long.
          price_3_months: price(form.price_3_months),
          price_6_months: price(form.price_6_months),
          price_12_months: price(form.price_12_months),
          is_featured: form.is_featured,
        };
        if (plan) body.is_active = form.is_active;
        else body.code = form.code.trim();
        onSave(body);
      }}
    >
      <div className="card-title">{plan ? `Change ${plan.name}` : "New plan"}</div>
      <div className="grid">
        <Field label="Name" hint="what shops read on the card">
          <input value={form.name} onChange={set("name")} required minLength={2} />
        </Field>
        <Field label="Code" hint={plan ? "never changes" : "short, lowercase, never changes"}>
          <input value={form.code} onChange={set("code")} required minLength={2} disabled={!!plan} />
        </Field>
        <Field label="Price per month">
          <input value={form.monthly_price} onChange={set("monthly_price")} inputMode="decimal" required />
        </Field>
        <Field label="Currency">
          <input value={form.currency} onChange={set("currency")} maxLength={3} />
        </Field>
      </div>
      <div className="grid">
        <Field label="Price for 3 months" hint={atMonthly(3)}>
          <input value={form.price_3_months} onChange={set("price_3_months")} inputMode="decimal" placeholder="not offered" />
        </Field>
        <Field label="Price for 6 months" hint={atMonthly(6)}>
          <input value={form.price_6_months} onChange={set("price_6_months")} inputMode="decimal" placeholder="not offered" />
        </Field>
        <Field label="Price for a year" hint={atMonthly(12)}>
          <input value={form.price_12_months} onChange={set("price_12_months")} inputMode="decimal" placeholder="not offered" />
        </Field>
      </div>
      <p className="muted" style={{ marginTop: 0 }}>
        Leave a length blank to sell this plan by the month only. A year runs to the same date next year.
      </p>
      <Field label="One line under the name" hint="optional">
        <input value={form.description} onChange={set("description")} placeholder="For a shop with one counter" />
      </Field>
      <Field label="What it includes" hint="one point per line, shown as a list on the card">
        <textarea
          value={form.features}
          onChange={set("features")}
          rows={4}
          placeholder={"Sales, stock and credit\nOnline shop\nPhone support"}
        />
      </Field>
      <div className="grid">
        <Field label="Max branches" hint="blank for unlimited">
          <input value={form.max_branches} onChange={set("max_branches")} inputMode="numeric" />
        </Field>
        <Field label="Max users" hint="blank for unlimited">
          <input value={form.max_users} onChange={set("max_users")} inputMode="numeric" />
        </Field>
        <Field label="Max products" hint="blank for unlimited">
          <input value={form.max_products} onChange={set("max_products")} inputMode="numeric" />
        </Field>
        <Field label="Order" hint="lowest shows first">
          <input value={form.sort_order} onChange={set("sort_order")} inputMode="numeric" />
        </Field>
      </div>
      <label className="toggle">
        <input type="checkbox" checked={form.is_featured} onChange={tick("is_featured")} />
        <span>Mark as the one most shops choose</span>
      </label>
      {plan && (
        <label className="toggle">
          <input type="checkbox" checked={form.is_active} onChange={tick("is_active")} />
          <span>
            Offered to shops <span className="hint">— untick to retire it; shops already on it keep it</span>
          </span>
        </label>
      )}
      <div className="row" style={{ marginTop: 10 }}>
        <button type="submit" disabled={busy}>
          {busy ? "Saving…" : plan ? "Save changes" : "Create plan"}
        </button>
        <button type="button" className="secondary" onClick={onCancel}>
          Cancel
        </button>
      </div>
    </form>
  );
}
