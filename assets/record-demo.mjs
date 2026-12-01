import { spawn, spawnSync } from "node:child_process";
import { mkdir, rm, writeFile } from "node:fs/promises";
import { createServer } from "node:net";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright";
import { chromiumExecutable } from "./browser.mjs";

const assetsDir = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(assetsDir, "..");
const tmpDir = path.join(root, "tmp", "demo-recording");
const viewport = { width: 1280, height: 800 };

function freePort() {
  return new Promise((resolve, reject) => {
    const server = createServer();
    server.once("error", reject);
    server.listen(0, "127.0.0.1", () => {
      const { port } = server.address();
      server.close(() => resolve(port));
    });
  });
}

async function waitForHealth(url, child, logs) {
  const deadline = Date.now() + 180_000;

  while (Date.now() < deadline) {
    if (child.exitCode !== null) {
      throw new Error(`server exited with ${child.exitCode}\n${logs()}`);
    }

    try {
      const response = await fetch(url, { signal: AbortSignal.timeout(2000) });
      if (response.ok) {
        return;
      }
    } catch {
      continue;
    }

    await new Promise((resolve) => setTimeout(resolve, 250));
  }

  throw new Error(`server did not answer ${url}\n${logs()}`);
}

async function stopServer(child) {
  if (child.exitCode !== null) {
    return;
  }

  try {
    process.kill(-child.pid, "SIGTERM");
  } catch {
    child.kill("SIGTERM");
  }
  await new Promise((resolve) => child.once("exit", resolve));
}

function buildAssets() {
  const result = spawnSync("mix", ["assets.build"], {
    cwd: root,
    env: { ...process.env, MIX_ENV: "dev" },
    stdio: "inherit"
  });

  if (result.error) {
    throw result.error;
  }
  if (result.status !== 0) {
    throw new Error(`mix assets.build failed with status ${result.status}`);
  }
}

async function capture(page, frames, duration) {
  await page.waitForTimeout(duration * 1000);
  const file = path.join(tmpDir, `${String(frames.length).padStart(3, "0")}.png`);
  await page.screenshot({ path: file, animations: "disabled" });
  frames.push({ file, duration });
}

async function jumpTo(page, selector) {
  await page.locator(selector).evaluate((element) =>
    element.scrollIntoView({ behavior: "smooth", block: "center" })
  );
  await page.waitForTimeout(900);
}

async function driveDemo(page, port, frames) {
  await page.goto(`http://localhost:${port}`, {
    waitUntil: "domcontentloaded"
  });
  await page.locator('a[href="/Jita"]').waitFor({ state: "visible" });
  await capture(page, frames, 1);

  await page.locator('a[href="/Jita"]').click();
  await page.waitForURL("**/Jita");
  await page.locator("#chain-map").waitFor({ state: "visible" });
  await page.waitForFunction(
    () => document.querySelector("#grid-stack")?.classList.contains("gs-ready") ?? false,
    null,
    { timeout: 30_000 }
  );
  await capture(page, frames, 1.5);

  await jumpTo(page, "#map");
  await page.mouse.move(720, 420);
  await page.mouse.wheel(0, -320);
  await capture(page, frames, 1);

  const nodes = page.locator("#map-nodes g[data-system-id]");
  const count = await nodes.count();

  for (let index = 0; index < count; index += 1) {
    const box = await nodes.nth(index).boundingBox();
    if (box && box.x > 120 && box.y > 120 && box.x + box.width < 1160 && box.y + box.height < 720) {
      await nodes.nth(index).click();
      break;
    }
  }

  await capture(page, frames, 1.2);

  await jumpTo(page, "#signatures");
  await capture(page, frames, 2);
}

async function encodeGif(frames) {
  const listPath = path.join(tmpDir, "frames.txt");
  const lines = frames.flatMap(({ file, duration }) => [
    `file '${file}'`,
    `duration ${duration}`
  ]);

  lines.push(`file '${frames.at(-1).file}'`);
  await writeFile(listPath, `${lines.join("\n")}\n`);

  const gifPath = path.join(assetsDir, "demo.gif");
  const result = spawnSync(
    "ffmpeg",
    [
      "-y",
      "-f",
      "concat",
      "-safe",
      "0",
      "-i",
      listPath,
      "-vf",
      "fps=10,scale=960:-1:flags=lanczos,split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse",
      "-loop",
      "0",
      gifPath
    ],
    { stdio: "inherit" }
  );

  if (result.error) {
    throw result.error;
  }
  if (result.status !== 0) {
    throw new Error(`ffmpeg failed with status ${result.status}`);
  }
}

async function main() {
  await rm(tmpDir, { recursive: true, force: true });
  await mkdir(tmpDir, { recursive: true });

  const port = await freePort();
  const baseUrl = `http://localhost:${port}/health`;
  let output = "";
  const logs = () => output;

  buildAssets();

  const server = spawn("mix", ["phx.server"], {
    cwd: root,
    detached: true,
    env: {
      ...process.env,
      MIX_ENV: "dev",
      PORT: String(port),
      ZTRIPWIRE_NO_WATCHERS: "1"
    },
    stdio: ["ignore", "pipe", "pipe"]
  });

  server.stdout.on("data", (chunk) => {
    output = (output + chunk.toString()).slice(-20_000);
  });
  server.stderr.on("data", (chunk) => {
    output = (output + chunk.toString()).slice(-20_000);
  });

  let browser;

  try {
    await waitForHealth(baseUrl, server, logs);

    browser = await chromium.launch({
      executablePath: chromiumExecutable(),
      headless: true,
      args: ["--no-sandbox"]
    });
    const context = await browser.newContext({ viewport, deviceScaleFactor: 1 });
    const page = await context.newPage();
    const frames = [];

    await driveDemo(page, port, frames);
    await encodeGif(frames);

    process.stdout.write(`assets/demo.gif (${frames.length} frames)\n`);
  } finally {
    if (browser) {
      await browser.close();
    }
    await stopServer(server);
    await rm(tmpDir, { recursive: true, force: true });
  }
}

main().catch((error) => {
  process.stderr.write(`${error.stack || error}\n`);
  process.exitCode = 1;
});
