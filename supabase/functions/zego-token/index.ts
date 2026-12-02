import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function toBase64(bytes: Uint8Array): string {
  let binary = "";
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary);
}

function randomIv(): Uint8Array {
  const alphabet = "0123456789abcdefghijklmnopqrstuvwxyz";
  const randomBytes = crypto.getRandomValues(new Uint8Array(16));
  const iv = new Uint8Array(16);

  for (let i = 0; i < 16; i++) {
    iv[i] = alphabet.charCodeAt(randomBytes[i] % alphabet.length);
  }

  return iv;
}

async function generateToken04(
  appId: number,
  userId: string,
  secret: string,
  expiresInSeconds: number,
): Promise<string> {
  if (!Number.isSafeInteger(appId) || appId <= 0) {
    throw new Error("Invalid ZEGOCLOUD AppID");
  }

  if (!userId || userId.length > 64) {
    throw new Error("Invalid user ID");
  }

  // ZEGOCLOUD ServerSecret must be 32 bytes for AES-256.
  const encoder = new TextEncoder();
  const secretBytes = encoder.encode(secret);

  if (secretBytes.length !== 32) {
    throw new Error("Invalid ZEGOCLOUD ServerSecret length");
  }

  const createdAt = Math.floor(Date.now() / 1000);
  const expiresAt = createdAt + expiresInSeconds;

  // Keep the nonce within the signed 32-bit integer range.
  const nonceArray = crypto.getRandomValues(new Uint32Array(1));
  const nonce = nonceArray[0] % 4294967296 - 2147483648;

  const tokenInfo = {
    app_id: appId,
    user_id: userId,
    nonce,
    ctime: createdAt,
    expire: expiresAt,
    payload: "",
  };

  const iv = randomIv();

  const cryptoKey = await crypto.subtle.importKey(
    "raw",
    secretBytes,
    { name: "AES-CBC" },
    false,
    ["encrypt"],
  );

  // Web Crypto AES-CBC uses PKCS#7 padding, compatible with
  // the PKCS#5-style padding used by the official Token04 implementation.
  const encryptedBuffer = await crypto.subtle.encrypt(
    { name: "AES-CBC", iv },
    cryptoKey,
    encoder.encode(JSON.stringify(tokenInfo)),
  );

  const encrypted = new Uint8Array(encryptedBuffer);

  // Token04 binary layout:
  // 8-byte expiry + 2-byte IV length + 16-byte IV
  // + 2-byte ciphertext length + ciphertext.
  const output = new Uint8Array(28 + encrypted.length);
  const view = new DataView(output.buffer);

  view.setBigInt64(0, BigInt(expiresAt), false);
  view.setUint16(8, iv.length, false);
  output.set(iv, 10);
  view.setUint16(26, encrypted.length, false);
  output.set(encrypted, 28);

  return "04" + toBase64(output);
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return Response.json(
      { error: "Method not allowed" },
      { status: 405, headers: corsHeaders },
    );
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const supabaseKey =
      Deno.env.get("SUPABASE_ANON_KEY") ??
      Deno.env.get("SUPABASE_PUBLISHABLE_KEY");

    const appIdValue = Deno.env.get("ZEGO_APP_ID");
    const serverSecret = Deno.env.get("ZEGO_SERVER_SECRET");

    if (!supabaseUrl || !supabaseKey || !appIdValue || !serverSecret) {
      throw new Error("Required server configuration is missing");
    }

    const appId = Number(appIdValue);

    const authHeader = req.headers.get("Authorization");

    if (!authHeader?.startsWith("Bearer ")) {
      return Response.json(
        { error: "Authentication required" },
        { status: 401, headers: corsHeaders },
      );
    }

    const supabase = createClient(supabaseUrl, supabaseKey, {
      global: {
        headers: { Authorization: authHeader },
      },
      auth: {
        persistSession: false,
        autoRefreshToken: false,
      },
    });

    const {
      data: { user },
      error: authError,
    } = await supabase.auth.getUser();

    if (authError || !user) {
      return Response.json(
        { error: "Invalid or expired Supabase session" },
        { status: 401, headers: corsHeaders },
      );
    }

    const expiresInSeconds = 3600;

    const token = await generateToken04(
      appId,
      user.id,
      serverSecret,
      expiresInSeconds,
    );

    return Response.json(
      {
        token,
        appId,
        userId: user.id,
        expiresIn: expiresInSeconds,
      },
      {
        status: 200,
        headers: corsHeaders,
      },
    );
  } catch (error) {
    console.error(
      "ZEGOCLOUD token generation failed:",
      error instanceof Error ? error.message : "Unknown error",
    );

    return Response.json(
      { error: "Unable to generate call token" },
      { status: 500, headers: corsHeaders },
    );
  }
});