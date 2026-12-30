/** A phone's passkey maker, in software: one key, answering as an app of `origin` would. */
const enc = new TextEncoder();
const b64 = (bytes: Uint8Array): string => btoa(String.fromCharCode(...bytes)).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
const cat = (...parts: (Uint8Array | number[])[]): Uint8Array => new Uint8Array(parts.flatMap((p) => [...p]));
const sha256 = async (bytes: Uint8Array): Promise<Uint8Array> => new Uint8Array(await crypto.subtle.digest("SHA-256", bytes));
const unb64 = (text: string): Uint8Array => Uint8Array.from(atob(text.replaceAll("-", "+").replaceAll("_", "/")), (ch) => ch.charCodeAt(0));

/** WebAuthn's signatures are DER; WebCrypto's are the two numbers. */
function der(raw: Uint8Array): Uint8Array {
  const int = (n: Uint8Array): number[] => {
    let bytes = [...n];
    while (bytes.length > 1 && bytes[0] === 0) bytes = bytes.slice(1);
    if ((bytes[0] ?? 0) > 127) bytes = [0, ...bytes];
    return [2, bytes.length, ...bytes];
  };
  const both = [...int(raw.slice(0, 32)), ...int(raw.slice(32))];
  return new Uint8Array([0x30, both.length, ...both]);
}

export async function device(origin: string, rpId: string) {
  const keys = (await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"])) as CryptoKeyPair;
  const jwk = (await crypto.subtle.exportKey("jwk", keys.publicKey)) as JsonWebKey;
  const id = crypto.getRandomValues(new Uint8Array(16));
  const clientData = (type: string, challenge: string) => enc.encode(JSON.stringify({ type, challenge, origin, androidPackageName: "com.example" }));
  const rpHash = await sha256(enc.encode(rpId));
  return {
    id: b64(id),
    register(challenge: string) {
      // The public key as COSE: EC2, ES256, P-256.
      const cose = cat([0xa5, 1, 2, 3, 0x26, 0x20, 1, 0x21, 0x58, 32], unb64(jwk.x ?? ""), [0x22, 0x58, 32], unb64(jwk.y ?? ""));
      const authData = cat(rpHash, [0x45, 0, 0, 0, 0], new Uint8Array(16), [0, id.length], id, cose);
      const text = (t: string): Uint8Array => cat([0x60 + t.length], enc.encode(t));
      const attestation = cat([0xa3], text("fmt"), text("none"), text("attStmt"), [0xa0], text("authData"), [0x58, authData.length], authData);
      return {
        id: b64(id),
        rawId: b64(id),
        type: "public-key",
        response: { clientDataJSON: b64(clientData("webauthn.create", challenge)), attestationObject: b64(attestation), transports: ["internal"] },
        clientExtensionResults: {},
      };
    },
    async signIn(challenge: string) {
      const data = clientData("webauthn.get", challenge);
      const authData = cat(rpHash, [0x05, 0, 0, 0, 0]);
      const signed = cat(authData, await sha256(data));
      const signature = new Uint8Array(await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, keys.privateKey, signed));
      return {
        id: b64(id),
        rawId: b64(id),
        type: "public-key",
        response: { clientDataJSON: b64(data), authenticatorData: b64(authData), signature: b64(der(signature)) },
        clientExtensionResults: {},
      };
    },
  };
}
