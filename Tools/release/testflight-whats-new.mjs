#!/usr/bin/env node
// Sets a TestFlight build's "What to Test" from its GitHub release notes (the
// semantic-release output) through the App Store Connect API. Waits for the
// build to finish processing, so it also fails if App Store Connect rejects it.
//
// usage: testflight-whats-new.mjs <release-notes.md>
// env:   ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8_BASE64  App Store Connect API key
//        BUNDLE_ID, MARKETING_VERSION, BUILD_NUMBER   the uploaded build
//        WAIT_MINUTES                                 processing timeout (default 60)
import { createPrivateKey, sign } from "node:crypto";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

// App Store Connect's limit for whatsNew.
const MAX_LENGTH = 4000;
const LOCALE = "en-US";
const API = "https://api.appstoreconnect.apple.com";

// GitHub-flavored release notes → the plain text TestFlight shows.
export function whatsNew(markdown) {
  const lines = [];
  for (const raw of markdown.split(/\r?\n/)) {
    // The "## [0.3.0](compare-url) (date)" title repeats the build's version.
    if (/^#{1,2}\s/.test(raw)) continue;
    const line = raw
      .trimEnd()
      .replace(/\s*\(\[[0-9a-f]{7,40}\]\([^)]*\)\)/g, "")
      .replace(/\[([^\]]*)\]\([^)]*\)/g, "$1")
      .replace(/\*\*([^*]+)\*\*/g, "$1")
      .replace(/^#{3,}\s+/, "")
      .replace(/^(\s*)[*-]\s+/, "$1• ");
    if (line === "" && (lines.length === 0 || lines.at(-1) === "")) continue;
    lines.push(line);
  }
  while (lines.at(-1) === "") lines.pop();
  const text = lines.join("\n");
  return text.length > MAX_LENGTH ? `${text.slice(0, MAX_LENGTH - 1).trimEnd()}…` : text;
}

function token({ keyId, issuerId, key }) {
  const now = Math.floor(Date.now() / 1000);
  const encode = (value) => Buffer.from(JSON.stringify(value)).toString("base64url");
  const unsigned = `${encode({ alg: "ES256", kid: keyId, typ: "JWT" })}.${encode({
    iss: issuerId,
    iat: now,
    exp: now + 15 * 60,
    aud: "appstoreconnect-v1",
  })}`;
  const signature = sign("sha256", Buffer.from(unsigned), { key, dsaEncoding: "ieee-p1363" });
  return `${unsigned}.${signature.toString("base64url")}`;
}

async function api(auth, method, path, body) {
  const response = await fetch(`${API}${path}`, {
    method,
    headers: {
      Authorization: `Bearer ${token(auth)}`,
      ...(body && { "Content-Type": "application/json" }),
    },
    body: body && JSON.stringify(body),
  });
  const text = await response.text();
  if (!response.ok) throw new Error(`${method} ${path} → ${response.status}: ${text}`);
  return text ? JSON.parse(text) : {};
}

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

async function waitForBuild(auth, { appId, version, buildNumber, deadline }) {
  const query = new URLSearchParams({
    "filter[app]": appId,
    "filter[version]": buildNumber,
    "filter[preReleaseVersion.version]": version,
    "fields[builds]": "version,processingState",
    limit: "1",
  });
  for (;;) {
    const [build] = (await api(auth, "GET", `/v1/builds?${query}`)).data;
    const state = build?.attributes.processingState;
    if (state === "VALID") return build;
    if (state === "FAILED" || state === "INVALID") {
      throw new Error(`Build ${version} (${buildNumber}) is ${state} in App Store Connect; check the email from Apple.`);
    }
    if (Date.now() > deadline) {
      throw new Error(`Timed out waiting for build ${version} (${buildNumber}) to process (last state: ${state ?? "not found"}).`);
    }
    console.log(`Build ${version} (${buildNumber}): ${state ?? "not in App Store Connect yet"}; checking again in 30s`);
    await sleep(30_000);
  }
}

async function main() {
  const notesPath = process.argv[2];
  const env = process.env;
  const missing = ["ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_KEY_P8_BASE64", "BUNDLE_ID", "MARKETING_VERSION", "BUILD_NUMBER"].filter((name) => !env[name]);
  if (!notesPath || missing.length) {
    throw new Error(`usage: testflight-whats-new.mjs <release-notes.md>${missing.length ? `; missing ${missing.join(", ")}` : ""}`);
  }

  const text = whatsNew(readFileSync(notesPath, "utf8"));
  const auth = {
    keyId: env.ASC_KEY_ID,
    issuerId: env.ASC_ISSUER_ID,
    key: createPrivateKey(Buffer.from(env.ASC_KEY_P8_BASE64, "base64").toString("utf8")),
  };
  const bundleId = env.BUNDLE_ID;
  const apps = await api(auth, "GET", `/v1/apps?${new URLSearchParams({ "filter[bundleId]": bundleId, "fields[apps]": "bundleId" })}`);
  const app = apps.data.find((candidate) => candidate.attributes.bundleId === bundleId);
  if (!app) throw new Error(`No App Store Connect app with bundle ID ${bundleId}.`);

  const build = await waitForBuild(auth, {
    appId: app.id,
    version: env.MARKETING_VERSION,
    buildNumber: env.BUILD_NUMBER,
    deadline: Date.now() + Number(env.WAIT_MINUTES || 60) * 60_000,
  });

  if (!text) {
    console.log("The release notes are empty; leaving What to Test unchanged.");
    return;
  }

  const localizations = await api(auth, "GET", `/v1/builds/${build.id}/betaBuildLocalizations?fields[betaBuildLocalizations]=locale`);
  const existing = localizations.data.find((localization) => localization.attributes.locale === LOCALE);
  if (existing) {
    await api(auth, "PATCH", `/v1/betaBuildLocalizations/${existing.id}`, {
      data: { type: "betaBuildLocalizations", id: existing.id, attributes: { whatsNew: text } },
    });
  } else {
    await api(auth, "POST", "/v1/betaBuildLocalizations", {
      data: {
        type: "betaBuildLocalizations",
        attributes: { locale: LOCALE, whatsNew: text },
        relationships: { build: { data: { type: "builds", id: build.id } } },
      },
    });
  }
  console.log(`Set What to Test for ${env.MARKETING_VERSION} (${env.BUILD_NUMBER}):\n${text}`);
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  main().catch((error) => {
    console.error(`::error title=TestFlight What to Test::${error.message}`);
    process.exit(1);
  });
}
