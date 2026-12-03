import { useCallback, useEffect, useState, useSyncExternalStore } from "react";
import type { FromShell } from "./contract";
import {
  byHeartFamily, initialSignInGate, SIGN_IN_NEEDED, signInGateAfter, signInGateOnAttach, type ByHeartFamily, type SignInGate,
} from "./family";

/** The family app's state for this page: OUTSIDE_APP in a normal browser. Re-renders if the app attaches late. */
export function useFamily(): ByHeartFamily {
  return useSyncExternalStore(byHeartFamily.subscribe, byHeartFamily.get, byHeartFamily.get);
}

/**
 * The sign-in gate of one form (family.ts SignInGate). Inside the app it posts parentNeeded{signIn} and waits for
 * parentResult; `ask` asks again (after the parent cancelled). Outside the app it stays "open".
 */
export function useSignInGate(): { gate: SignInGate; ask: () => void } {
  const family = useFamily();
  const [gate, setGate] = useState<SignInGate>(() => initialSignInGate(family));
  const [tries, setTries] = useState(0);

  useEffect(() => { setGate((g) => signInGateOnAttach(g, family)); }, [family]);

  useEffect(() => {
    if (gate !== "waiting") return;
    const onMessage = (e: CustomEvent<FromShell>) => setGate((g) => signInGateAfter(g, e.detail));
    window.addEventListener("tltfamily", onMessage);
    family.post(SIGN_IN_NEEDED);
    return () => window.removeEventListener("tltfamily", onMessage);
  }, [gate, family, tries]);

  const ask = useCallback(() => setTries((n) => n + 1), []);
  return { gate, ask };
}
