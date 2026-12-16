import { readFileSync } from "node:fs";
import { withMcpClient } from "/Users/mohammedahmed/Desktop/PurePets/PurePetsProjects/.codex/plugins/axiom/scripts/lib/mcp-client.mjs";
const portfolio = JSON.parse(readFileSync("/Users/mohammedahmed/Desktop/PurePets/PurePetsProjects/Pure Pets Pro IOS/.axiom-evidence/pro-product-editor-20261215/portfolio.json", "utf8"));
const out = await withMcpClient(async ({ request }) => {
  const result = await request("tools/call", { name: "evaluate_invention_portfolio", arguments: { portfolio } });
  return result.result?.structuredContent ?? result;
});
process.stdout.write(JSON.stringify(out.value, null, 2) + "\n");
