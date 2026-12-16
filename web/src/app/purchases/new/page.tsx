"use client";

/** A new purchase: saving it adds the stock at once and gives it a number. */

import Link from "next/link";

import { AppShell } from "@/components/AppShell";
import { PurchaseForm } from "@/components/PurchaseForm";
import { PageHead } from "@/components/ui";
import { useSession } from "@/lib/session";
import { tr } from "@/lib/i18n";

export default function NewPurchasePage() {
  return (
    <AppShell>
      <NewPurchase />
    </AppShell>
  );
}

function NewPurchase() {
  const { can, canWrite } = useSession();
  const mayBuy = canWrite && can("purchase:create") && can("stock:receive");
  return (
    <>
      <PageHead
        title={tr("New purchase")}
        subtitle={tr("Find each product you bought. The stock goes up as you save.")}
        actions={
          can("purchase:view") && can("cost:view") ? (
            <Link href="/purchases">
              <button type="button" className="secondary">
                {tr("All purchases")}
              </button>
            </Link>
          ) : null
        }
      />
      {mayBuy ? (
        <PurchaseForm />
      ) : (
        <div className="alert warn" role="status">
          {tr("You cannot record purchases. Ask the owner.")}
        </div>
      )}
    </>
  );
}
