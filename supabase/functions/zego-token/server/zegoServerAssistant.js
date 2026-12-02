import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function toBase64(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) {
    binary += String.fromCharCode(byte);
  }
  return btoa(binary);
}

function randomNonce(): number {
  const bytes = crypto.getRandomValues(new Uint32Array(1));
  return bytes[0] % 4294967296;
}

async function generateToken04(
  appId: number,
  userId: string,
  secret: string,
  effectiveTimeInSeconds: number,
  payload = "",
): Promise<string> {
  if (!Number.isSafeInteger(appId) || appId <= 0) {
    throw new Error("Invalid ZEGOCLOUD AppID");
  }

  if (!userId || userId.length > 64) {
    throw new Error("Invalid user ID");
  }

  if (secret.length !== 32) {
    throw new Error("ZEGO ServerSecret must be 32 characters");
  }

  const createTime = Math.floor(Date.now() / 1000);
  const expire = createTime + effectiveTimeInSeconds;

  const tokenInfo = {
    app_id: appId,
    user_id: userId,
    nonce: randomNonce(),
    ctime: createTime,
    expire,
    payload,
  };

  const ivText = Array.from(
    crypto.getRandomValues(new Uint8Array(16)),
    (byte) => "0123456789abcdefghijklmnopqrstuvwxyz"[byte % 36],
  ).join("");

  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "AES-CBC" },
    false,
    ["encrypt"],
  );

  const encrypted = new Uint8Array(
    await crypto.subtle.encrypt(
      {
        name: "AES-CBC",
        iv: encoder.encode(ivText),
      },
      key,
      encoder.encode(JSON.stringify(tokenInfo)),
    ),
  );

  const output = new Uint8Array(
    8 + 2 + 16 + 2 + encrypted.length,
  );
  const view = new DataView(output.buffer);

  view.setBigInt64(0, BigInt(expire), false);
  view.setUint16(8, 16, false);
  output.set(encoder.encode(ivText), 10);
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
    const supabaseKey = Deno.env.get("SUPABASE_ANON_KEY");
    const appId = Number(Deno.env.get("ZEGO_APP_ID"));
    const secret = Deno.env.get("ZEGO_SERVER_SECRET");

    if (!supabaseUrl || !supabaseKey || !appId || !secret) {
      throw new Error("Required server configuration is missing");
    }

    const authorization = req.headers.get("Authorization");

    if (!authorization?.startsWith("Bearer ")) {
      return Response.json(
        { error: "Authentication required" },
        { status: 401, headers: corsHeaders },
      );
    }

    const supabase = createClient(supabaseUrl, supabaseKey, {
      global: { headers: { Authorization: authorization } },
      auth: { persistSession: false },
    });

    const { data, error } = await supabase.auth.getUser();

    if (error || !data.user) {
      return Response.json(
        { error: "Invalid or expired session" },
        { status: 401, headers: corsHeaders },
      );
    }

    const token = await generateToken04(
      appId,
      data.user.id,
      secret,
      3600,
      "",
    );

    return Response.json(
      {
        token,
        appId,
        userId: data.user.id,
        expiresIn: 3600,
      },
      { headers: corsHeaders },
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