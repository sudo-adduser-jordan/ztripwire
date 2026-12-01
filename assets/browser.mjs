import { existsSync, readdirSync } from "node:fs";
import os from "node:os";
import path from "node:path";
import { chromium } from "playwright";

export function chromiumExecutable() {
  const expected = chromium.executablePath();

  if (existsSync(expected)) {
    return expected;
  }

  const cache =
    process.env.PLAYWRIGHT_BROWSERS_PATH &&
    process.env.PLAYWRIGHT_BROWSERS_PATH !== "0"
      ? process.env.PLAYWRIGHT_BROWSERS_PATH
      : path.join(os.homedir(), ".cache", "ms-playwright");

  if (!existsSync(cache)) {
    return expected;
  }

  const candidates = readdirSync(cache)
    .filter((entry) => entry.startsWith("chromium-"))
    .sort()
    .reverse()
    .flatMap((entry) => [
      path.join(cache, entry, "chrome-linux64", "chrome"),
      path.join(cache, entry, "chrome-linux", "chrome")
    ]);

  return candidates.find((candidate) => existsSync(candidate)) ?? expected;
}
