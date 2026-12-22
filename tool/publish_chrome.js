const fs = require("fs");
const crypto = require("crypto");

async function request(url, options = {}) {
  const response = await fetch(url, options);
  const text = await response.text();
  if (!response.ok) {
    throw new Error(
      `${new URL(url).pathname} failed (${response.status}): ${text}`,
    );
  }
  return text ? JSON.parse(text) : {};
}

async function accessToken(account) {
  const encode = (value) =>
    Buffer.from(JSON.stringify(value)).toString("base64url");
  const now = Math.floor(Date.now() / 1000);
  const unsigned = `${encode({ alg: "RS256", typ: "JWT" })}.${encode({
    iss: account.client_email,
    scope: "https://www.googleapis.com/auth/chromewebstore",
    aud: account.token_uri,
    iat: now,
    exp: now + 3600,
  })}`;
  const signature = crypto
    .sign("RSA-SHA256", Buffer.from(unsigned), account.private_key)
    .toString("base64url");
  const token = await request(account.token_uri, {
    method: "POST",
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${unsigned}.${signature}`,
    }),
  });
  return token.access_token;
}

async function main() {
  const [, , zipPath, version] = process.argv;
  const {
    GOOGLE_PLAY_SERVICE_ACCOUNT_JSON: account,
    CHROME_WEBSTORE_PUBLISHER_ID: publisher,
    CHROME_WEBSTORE_EXTENSION_ID: extension,
  } = process.env;
  if (!zipPath || !version || !account || !publisher || !extension) {
    throw new Error(
      "The extension file, its version or the Chrome Web Store credentials are missing.",
    );
  }

  const item = `publishers/${publisher}/items/${extension}`;
  const token = await accessToken(JSON.parse(account));
  const call = (action, options = {}, prefix = "") =>
    request(
      `https://chromewebstore.googleapis.com/${prefix}v2/${item}:${action}`,
      {
        ...options,
        headers: { Authorization: `Bearer ${token}` },
      },
    );
  const versions = (revision) =>
    (revision?.distributionChannels ?? []).map((channel) => channel.crxVersion);

  const status = await call("fetchStatus");
  const submitted = status.submittedItemRevisionStatus;
  const pending = submitted?.state === "PENDING_REVIEW";
  if (
    versions(status.publishedItemRevisionStatus).includes(version) ||
    (pending && versions(submitted).includes(version))
  ) {
    console.log(`Version ${version} is already in the Chrome Web Store.`);
    return;
  }
  if (pending) {
    console.log("Canceling the older version that is waiting for review.");
    await call("cancelSubmission", { method: "POST" });
  }

  console.log(`Uploading version ${version}...`);
  let state = (
    await call(
      "upload",
      { method: "POST", body: fs.readFileSync(zipPath) },
      "upload/",
    )
  ).uploadState;
  for (let i = 0; state === "IN_PROGRESS" && i < 60; i++) {
    await new Promise((resolve) => setTimeout(resolve, 5000));
    state = (await call("fetchStatus")).lastAsyncUploadState;
  }
  if (state !== "SUCCEEDED") {
    throw new Error(
      `The Chrome Web Store did not accept the upload (${state}).`,
    );
  }

  const published = await call("publish", { method: "POST" });
  if (!["PENDING_REVIEW", "PUBLISHED"].includes(published.state)) {
    throw new Error(
      `The Chrome Web Store did not publish it: ${JSON.stringify(published)}`,
    );
  }
  console.log(`Version ${version} is submitted (${published.state}).`);
  for (const warning of published.warningInfo?.warnings ?? []) {
    console.log(`Warning: ${warning.reason} ${warning.description}`);
  }
}

main().catch((error) => {
  console.error(error.message);
  process.exit(1);
});
