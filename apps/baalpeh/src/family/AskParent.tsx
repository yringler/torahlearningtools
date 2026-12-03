import { useState } from "react";

/**
 * Family app, "This device is for" one child the account doesn't have (removed, or another account signed in):
 * the child can't pick anyone else, so a grown-up has to fix it, here in By Heart's parent mode or in the app's
 * parent area. `loading`: the account's children aren't here yet.
 */
export function AskParent({ loading, onParentSignIn }: { loading: boolean; onParentSignIn: () => Promise<void> }) {
  const [busy, setBusy] = useState(false);
  const parent = () => {
    if (busy) return;
    setBusy(true);
    void onParentSignIn().finally(() => setBusy(false));
  };
  return (
    <div className="profiles" dir="ltr">
      <h1 className="app-title"><span dir="rtl">משנה בעל פה</span></h1>
      {loading ? (
        <p className="hint first-run">Loading…</p>
      ) : (
        <div className="first-run">
          <h2>Ask a parent</h2>
          <p className="hint">Abba or Ima needs to choose who learns on this device.</p>
        </div>
      )}
      <button className="link-btn parent-link" disabled={busy} onClick={parent}>{busy ? "Opening parent sign-in…" : "Parent? Sign in as parent"}</button>
    </div>
  );
}
