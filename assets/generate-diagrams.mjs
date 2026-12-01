import { spawnSync } from "node:child_process";
import { mkdir, readFile, readdir, writeFile } from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { chromiumExecutable } from "./browser.mjs";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const tmpDir = path.join(root, "tmp");

const layerDefs = [
  ["Presentation", ["lib/ztripwire_web/"]],
  ["Tooling", ["lib/mix/"]],
  ["Data Access", ["lib/ztripwire/data.ex"]],
  ["Demo", ["lib/ztripwire/demo.ex", "lib/ztripwire/demo/"]],
  ["Persistence", ["lib/ztripwire/repo.ex", "lib/ztripwire/ecto_types/"]],
  ["Integrations", [
    "lib/ztripwire/esi.ex",
    "lib/ztripwire/esi/",
    "lib/ztripwire/sso.ex",
    "lib/ztripwire/systems/catalog.ex",
    "lib/ztripwire/systems/gates.ex",
    "lib/ztripwire/vault.ex",
    "lib/ztripwire/zkill.ex"
  ]],
  ["Background", [
    "lib/application.ex",
    "lib/ztripwire/sync_server.ex",
    "lib/ztripwire/tracking/poller.ex",
    "lib/ztripwire/tracking/poller_supervisor.ex"
  ]],
  ["Contexts", ["lib/"]]
];

const stack = [
  "Presentation",
  "Tooling",
  "Data Access",
  "Demo",
  "Background",
  "Contexts",
  "Persistence",
  "Integrations"
];

const fills = {
  Presentation: "#e7f5ff",
  Tooling: "#f1f3f5",
  "Data Access": "#ffe3e3",
  Demo: "#f3f0ff",
  Background: "#ffe8cc",
  Contexts: "#d0ebff",
  Persistence: "#fff3bf",
  Integrations: "#d3f9d8"
};

const classes = {
  "#e7f5ff": "blue",
  "#f1f3f5": "gray",
  "#ffe3e3": "rose",
  "#f3f0ff": "violet",
  "#ffe8cc": "orange",
  "#d0ebff": "cyan",
  "#fff3bf": "yellow",
  "#d3f9d8": "green"
};

function nodeId(title) {
  return title.toLowerCase().replace(/[^a-z0-9]+/g, "_").replace(/^_|_$/g, "");
}

function node(title, lines, fill, prefix) {
  const label = [`<b>${title}</b>`, ...lines].join("<br/>");
  return `${prefix}${nodeId(title)}["${label}"]:::${classes[fill] ?? "gray"}`;
}

function classDefs(used) {
  return [...new Set(used)]
    .map((fill) => `  classDef ${classes[fill] ?? "gray"} fill:${fill},stroke:#1e1e1e,stroke-width:2px,color:#1e1e1e`)
    .join("\n");
}

function erType(type) {
  if (type.startsWith("{:array")) return "array";
  if (type.startsWith("{:map")) return "map";
  if (type === ":integer" || type === ":id") return "integer";
  if (type === ":float") return "float";
  if (type === ":boolean") return "boolean";
  if (type === ":decimal") return "decimal";
  if ([":utc_datetime", ":naive_datetime", ":date", ":time", ":utc_datetime_usec"].includes(type)) return "datetime";
  return "string";
}

async function schemaMermaid() {
  const dir = path.join(root, "priv/repo/migrations");
  const files = (await readdir(dir)).filter((name) => name.endsWith(".exs")).sort();
  const tables = new Map();
  const edges = new Set();

  for (const file of files) {
    const source = await readFile(path.join(dir, file), "utf8");
    const upStart = source.indexOf("def up do");

    if (upStart === -1) continue;

    const downStart = source.indexOf("def down do", upStart);
    const body = downStart === -1 ? source.slice(upStart) : source.slice(upStart, downStart);
    const tableBlocks = /\b(create|alter)\s+table\(:(\w+)(?:,[^)]*)?\)\s+do([\s\S]*?)^\s*end\b/gm;

    for (const [, action, name, block] of body.matchAll(tableBlocks)) {
      if (action === "create") {
        tables.set(name, {
          fields: new Map(),
          primaryKey: !/primary_key:\s*false/.test(block)
        });
      }

      const table = tables.get(name);

      if (!table) continue;

      if (table.primaryKey && !table.fields.has("id")) {
        table.fields.set("id", { type: "integer", keys: ["PK"] });
      }

      for (const line of block.split("\n")) {
        const added = line.match(/^\s*add\s+:(\w+),\s*([^\n,]+)/);

        if (added) {
          const [, field, rawType] = added;
          const reference = rawType.match(/references\(:(\w+)/);
          table.fields.set(field, {
            type: reference ? "integer" : erType(rawType.trim()),
            keys: reference ? ["FK"] : []
          });

          if (reference) {
            edges.add(`${reference[1]}|${name}|${field}`);
          }
          continue;
        }

        const removed = line.match(/^\s*remove\s+:(\w+)/);
        if (removed) {
          table.fields.delete(removed[1]);
        }
      }

      if (!/timestamps\(/.test(block)) continue;

      if (!/inserted_at:\s*false/.test(block) && !table.fields.has("inserted_at")) {
        table.fields.set("inserted_at", { type: "datetime", keys: [] });
      }
      if (!/updated_at:\s*false/.test(block) && !table.fields.has("updated_at")) {
        table.fields.set("updated_at", { type: "datetime", keys: [] });
      }
    }
  }

  const entities = [...tables.entries()]
    .sort(([a], [b]) => a.localeCompare(b))
    .map(([name, table]) => {
      const fields = [...table.fields.entries()].map(([field, info]) =>
        `    ${info.type} ${field}${info.keys.length ? ` ${info.keys.join(" ")}` : ""}`
      );
      return ["  " + name + " {", ...fields, "  }"].join("\n");
    });

  const relationships = [...edges]
    .sort()
    .map((edge) => {
      const [parent, child, key] = edge.split("|");
      return `  ${parent} ||--o{ ${child} : "${key}"`;
    });

  return ["erDiagram", ...entities, ...relationships, ""].join("\n");
}

async function listSources(dir) {
  const result = [];
  for (const entry of await readdir(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      result.push(...(await listSources(full)));
    } else if (/\.(ex|exs)$/.test(entry.name)) {
      result.push(full);
    }
  }
  return result;
}

async function architectureMermaid() {
  const sources = new Map(
    (await listSources(path.join(root, "lib"))).map((file) => [
      path.relative(root, file).replaceAll(path.sep, "/"),
      ""
    ])
  );

  for (const file of sources.keys()) {
    sources.set(file, await readFile(path.join(root, file), "utf8"));
  }

  const schemaPaths = new Set(
    [...sources].filter(([, text]) => /use Ecto\.Schema/.test(text)).map(([file]) => file)
  );

  const layerOf = (file) => {
    if (schemaPaths.has(file)) return "Persistence";
    return layerDefs.find(([, prefixes]) =>
      prefixes.some((prefix) => file === prefix || file.startsWith(prefix))
    )?.[0] ?? null;
  };

  const moduleLayer = new Map();
  for (const [file, text] of sources) {
    const module = text.match(/defmodule\s+([\w.]+)/)?.[1];
    if (module) {
      moduleLayer.set(module, layerOf(file));
    }
  }

  const counts = new Map();
  const files = new Map();

  for (const [file, text] of sources) {
    const from = layerOf(file);
    if (!from) continue;

    files.set(from, (files.get(from) ?? 0) + 1);

    const aliases = new Map(
      [...text.matchAll(/alias\s+(Ztripwire(?:\.[A-Z]\w*)+)/g)].map((match) => [
        match[1].split(".").at(-1),
        match[1]
      ])
    );

    for (const [module, to] of moduleLayer) {
      if (!to || to === from) continue;

      const names = [module];
      const short = module.split(".").at(-1);
      if (aliases.get(short) === module) names.push(short);

      const mentions = names.reduce((total, name) => {
        const pattern = new RegExp(`\\b${name.replaceAll(".", "\\.")}\\b`, "g");
        return total + (text.match(pattern)?.length ?? 0);
      }, 0);

      if (mentions > 0) {
        const key = `${from}|${to}`;
        counts.set(key, (counts.get(key) ?? 0) + mentions);
      }
    }
  }

  const application = sources.get("lib/application.ex") ?? "";
  const childrenBlock = application.match(/children\s*=\s*\[([\s\S]*?)\n\s*\]/)?.[1] ?? "";
  const children = [
    ...new Set(
      [...childrenBlock.matchAll(/^\s*(?:\{\s*)?([A-Z][\w.]*)/gm)].map((match) => match[1])
    )
  ];

  const supervisionFill = (module) => {
    if (module.startsWith("ZtripwireWeb") || module === "Phoenix.PubSub") return fills.Presentation;
    if (module === "Ztripwire.Repo") return fills.Persistence;
    if (module === "Ztripwire.Vault") return fills.Demo;
    if (/ESI|Systems|Catalog|Gates/.test(module)) return fills.Integrations;
    if (/Telemetry|SyncServer|Poller|Supervisor/.test(module)) return fills.Background;
    return fills.Tooling;
  };

  const treeNodes = [
    node("Ztripwire.Supervisor", ["Supervisor, :one_for_one"], "#ffe3e3", "sup_"),
    ...children.map((child) => node(child, [], supervisionFill(child), "sup_"))
  ];
  const treeEdges = children.map((child) => `  sup_ztripwire_supervisor --> sup_${nodeId(child)}`);

  const layerNodes = stack.map((name) =>
    node(name, [`${files.get(name) ?? 0} files`], fills[name], "lay_")
  );

  const index = new Map(stack.map((name, position) => [name, position]));
  const layerEdges = [...counts.entries()]
    .sort(([a], [b]) => {
      const [aFrom, aTo] = a.split("|");
      const [bFrom, bTo] = b.split("|");
      return index.get(aFrom) - index.get(bFrom) || index.get(aTo) - index.get(bTo);
    })
    .map(([key, count]) => {
      const [from, to] = key.split("|");
      const arrow = index.get(to) > index.get(from) ? "-->" : "-.->";
      return `  lay_${nodeId(from)} ${arrow}|${count}| lay_${nodeId(to)}`;
    });

  const used = [
    "#ffe3e3",
    ...children.map(supervisionFill),
    ...stack.map((name) => fills[name])
  ];

  return [
    '%%{init: {"theme": "base", "flowchart": {"curve": "basis", "nodeSpacing": 60, "rankSpacing": 100, "wrappingWidth": 200}, "themeVariables": {"fontFamily": "sans-serif", "lineColor": "#1e1e1e", "primaryTextColor": "#1e1e1e"}}}%%',
    "flowchart LR",
    '  subgraph supervision["Supervision tree"]',
    "    direction TB",
    ...treeNodes.map((line) => `    ${line}`),
    ...treeEdges.map((line) => `    ${line}`),
    "  end",
    '  subgraph layermap["Layers"]',
    "    direction TB",
    ...layerNodes.map((line) => `    ${line}`),
    ...layerEdges.map((line) => `    ${line}`),
    "  end",
    classDefs(used),
    ""
  ].join("\n");
}

async function main() {
  await mkdir(tmpDir, { recursive: true });

  const configPath = path.join(tmpDir, "diagram-puppeteer.json");
  await writeFile(
    configPath,
    JSON.stringify({
      executablePath: chromiumExecutable(),
      args: ["--no-sandbox", "--disable-setuid-sandbox"]
    })
  );

  const mmdc = path.join(root, "assets/node_modules/.bin/mmdc");
  const diagrams = [
    ["schema.svg", await schemaMermaid()],
    ["architecture.svg", await architectureMermaid()]
  ];

  for (const [output, source] of diagrams) {
    const result = spawnSync(
      mmdc,
      ["-i", "-", "-o", path.join(root, "assets", output), "-p", configPath],
      {
        cwd: root,
        env: {
          ...process.env,
          PUPPETEER_EXECUTABLE_PATH: chromiumExecutable(),
          PUPPETEER_SKIP_DOWNLOAD: "1"
        },
        input: source,
        encoding: "utf8",
        stdio: ["pipe", "inherit", "inherit"]
      }
    );

    if (result.error) throw result.error;
    if (result.status !== 0) {
      throw new Error(`mmdc failed for ${output} with status ${result.status}`);
    }

    const svg = await readFile(path.join(root, "assets", output), "utf8");
    if (!svg.startsWith("<svg")) {
      throw new Error(`${output} is not an SVG`);
    }

    process.stdout.write(`assets/${output}\n`);
  }
}

main().catch((error) => {
  process.stderr.write(`${error.stack || error}\n`);
  process.exitCode = 1;
});
